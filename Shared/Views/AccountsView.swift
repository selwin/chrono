import SwiftData
import SwiftUI

struct AccountsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    /// Each platform supplies its own.
    let loadJoinAppChoices: () -> JoinApp.Choices
    @Query(sort: \Account.email) private var accounts: [Account]
    @State private var removing: Account?

    var body: some View {
        VStack(spacing: 0) {
            if let errorMessage = auth.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                Divider()
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await auth.checkAccounts() }
        .confirmationDialog(
            "Remove \(removing?.email ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { account in
            Button("Remove", role: .destructive) { auth.remove(account) }
        } message: { _ in
            Text("chrono will forget this account on this device. Your meetings stay in Google Calendar.")
        }
    }

    @ViewBuilder private var content: some View {
        if let client = auth.client {
            if auth.isSigningIn {
                WaitingForBrowser(clientID: client.id, cancel: auth.cancelConnect)
            } else if accounts.isEmpty {
                ContentUnavailableView {
                    Label("No accounts", systemImage: "person.crop.circle.badge.plus")
                } description: {
                    Text("Connect one to create meetings from it.")
                } actions: {
                    Button("Connect Google Account", action: connect).buttonStyle(.borderedProminent)
                }
            } else {
                accountList
            }
        } else {
            ContentUnavailableView(
                "Google sign-in isn’t set up",
                systemImage: "key",
                description: Text("Add your client ID and secret to Config/Local.xcconfig, then build again.")
            )
        }
    }

    private func connect() {
        Task { await auth.connect() }
    }

    private func stateText(of account: Account) -> String {
        switch account.state {
        case .connected: account.provider.name
        case .needsReconnect: "Needs reconnecting. \(account.errorDescription ?? "")"
        case .checkFailed: "Couldn't check this account. \(account.errorDescription ?? "")"
        }
    }

    private var accountList: some View {
        List {
            Section {
                ForEach(accounts) { account in
                    HStack {
                        Label {
                            VStack(alignment: .leading) {
                                Text(account.email)
                                Text(stateText(of: account))
                                    .font(.callout)
                                    .foregroundStyle(account.state == .connected ? .secondary : Color.orange)
                            }
                        } icon: {
                            Image(systemName: "person.crop.circle")
                        }
                        Spacer()
                        if account.state == .needsReconnect {
                            Button("Reconnect") { Task { await auth.connect(reconnecting: account) } }
                                .accessibilityLabel("Reconnect \(account.email)")
                        }
                        Button("Remove") { removing = account }
                            .accessibilityLabel("Remove \(account.email)")
                    }
                    .padding(.vertical, 4)
                }
            } footer: {
                Button("Connect Another Google Account", action: connect).padding(.top, 8)
            }
            Section("Video calls") { JoinAppPicker(loadChoices: loadJoinAppChoices) }
            Section("Guest suggestions") { ContactsAccess(addressBook: addressBook) }
        }
    }
}

private struct JoinAppPicker: View {
    let loadChoices: () -> JoinApp.Choices
    /// Nil means the default browser.
    @AppStorage(JoinApp.preferredBundleIDKey) private var preferredBundleID: String?
    @State private var choices = JoinApp.Choices()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading) {
            Picker("Open video calls in", selection: $preferredBundleID) {
                Text(choices.defaultBrowserName.map { "Default Browser (\($0))" } ?? "Default Browser")
                    .tag(String?.none)
                Divider()
                ForEach(choices.apps, id: \.bundleID) { Text($0.displayName).tag(Optional($0.bundleID)) }
                // Kept as a row, so choosing the default browser instead clears it.
                if let unavailableBundleID { Text("Unavailable App").tag(Optional(unavailableBundleID)) }
            }
            if unavailableBundleID != nil {
                Text("Join uses the default browser until this app is available.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        // Apps may have been installed or removed meanwhile, and a closed Settings window keeps its state.
        .onAppear { choices = loadChoices() }
        .onChange(of: scenePhase) { if scenePhase == .active { choices = loadChoices() } }
    }

    private var unavailableBundleID: String? {
        choices.apps.contains { $0.bundleID == preferredBundleID } ? nil : preferredBundleID
    }
}

private struct ContactsAccess: View {
    let addressBook: AddressBook
    @State private var access: AddressBook.Access
    @Environment(\.scenePhase) private var scenePhase

    init(addressBook: AddressBook) {
        self.addressBook = addressBook
        _access = State(initialValue: addressBook.access)
    }

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading) {
                    Text("Apple Contacts")
                    Text(accessText).font(.callout).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "person.2")
            }
            Spacer()
            if access == .notAsked {
                Button("Allow Access") {
                    Task {
                        await addressBook.requestAccess()
                        access = addressBook.access
                    }
                }
                .accessibilityLabel("Allow access to Apple Contacts")
            }
        }
        .padding(.vertical, 4)
        // It may have been changed in System Settings meanwhile, and a closed Settings window keeps its state.
        .onAppear { access = addressBook.access }
        .onChange(of: scenePhase) { access = addressBook.access }
    }

    private var accessText: String {
        switch access {
        case .notAsked: "Also suggest people you haven't invited yet."
        case .allowed: "Suggested after your past guests."
        case .refused: "To suggest them too, allow chrono in System Settings > Privacy & Security > Contacts."
        }
    }
}

private struct WaitingForBrowser: View {
    let clientID: String
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Finish signing in with your browser").font(.headline)
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            // Google shows this block only in the browser, so chrono can't detect it.
            DisclosureGroup("Blocked by your organization?") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ask your Google Workspace admin to allow this client ID:")
                    Text(clientID).font(.callout.monospaced()).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            .frame(maxWidth: 360)
        }
        .padding()
    }
}
