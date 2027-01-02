import SwiftUI

/// The whole Settings window, drawn from what `SettingsView` loads, so previews can show every state.
struct SettingsScreen: View {
    struct Actions {
        /// Pass an account to reconnect it.
        var connect: (Account?) -> Void = { _ in }
        var cancelConnect: () -> Void = {}
        var remove: (Account) -> Void = { _ in }
        /// Asks for access, or opens System Settings if macOS won't ask again.
        var changeContactsAccess: () -> Void = {}
        /// Adds or removes the country.
        var toggleCountry: (Country) -> Void = { _ in }
        var retryDownloads: () -> Void = {}
        var changeHolidaySource: (PublicHolidaySource) -> Void = { _ in }
        var refreshHolidays: () -> Void = {}
        var close: () -> Void = {}
    }

    let status: AccountsStatus
    let accounts: [Account]
    var errorMessage: GoogleAuth.ErrorMessage?
    let browsers: JoinApp.Choices
    let contactsAccess: AddressBook.Access
    let chosenCountries: [Country]
    var downloadStates: [String: PublicHolidayService.DownloadState] = [:]
    let holidaySource: PublicHolidaySource
    /// Nil before the first sync.
    var lastHolidaySyncText: String?
    var isDownloadingHolidays = false
    /// Names the countries that the last click on the refresh button couldn't download.
    var refreshFailureMessage: String?
    @Binding var preferredBundleID: String?
    var actions = Actions()
    @State var confirmingRemove: Account?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                parts
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Fits four accounts. With more, the window would outgrow a small screen.
            .frame(maxHeight: 644)
            // Otherwise the parts scroll under the title.
            .clipped()
            // Outside the scroll view, so it is always in reach.
            Button("Done", action: actions.close)
                .font(.body.weight(.medium))
                .buttonStyle(.gray())
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
        }
        .font(.body)
        .foregroundStyle(.ink)
        .frame(width: 494)
        .fixedSize(horizontal: false, vertical: true)
        .containerBackground(.settingsBackground, for: .window)
        .navigationTitle("Settings")
        // The standard title is beside the window buttons, so a centered one replaces it.
        .toolbar(removing: .title)
        // Otherwise the scroll view adds a line below the title.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .overlay(alignment: .top) { title }
        .tint(.pine)
        // Like the main window, this has no dark version yet.
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .alert(
            "Remove \(removing?.email ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { confirmingRemove = nil } }),
            presenting: removing
        ) { account in
            Button("Remove", role: .destructive) { actions.remove(account) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("chrono will stop showing its events. They stay in Google Calendar.")
        }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeading("Accounts").padding(.bottom, 4)
            if let errorMessage { notice(errorMessage) }
            accountsPart
            // Always shown, because holidays need no account.
            holidaysHeading.padding(.top, 18)
            CountryRow(
                chosen: chosenCountries, downloadStates: downloadStates, toggle: actions.toggleCountry,
                retry: actions.retryDownloads)
            HolidaySourceRow(source: holidaySource, change: actions.changeHolidaySource)
            if status.showsOtherParts {
                SettingsHeading("Video calls").padding(.top, 24).padding(.bottom, 2)
                BrowserRow(browsers: browsers, preferredBundleID: $preferredBundleID)
                SettingsHeading("Guest suggestions").padding(.top, 24).padding(.bottom, 6)
                ContactsRow(access: contactsAccess, change: actions.changeContactsAccess)
            }
        }
    }

    private var holidaysHeading: some View {
        HStack {
            SettingsHeading("Public holidays")
            Spacer()
            if let lastHolidaySyncText {
                Text(lastHolidaySyncText).font(.callout).foregroundStyle(.secondaryInk).lineLimit(1)
            }
            if !chosenCountries.isEmpty {
                RefreshButton(
                    subject: "holidays", isRefreshing: isDownloadingHolidays, failureMessage: refreshFailureMessage,
                    refresh: actions.refreshHolidays)
            }
        }
        // The button's height, so that nothing moves when the first country is chosen.
        .frame(height: 28)
    }

    /// Drawn over the title bar, which is the top safe area.
    private var title: some View {
        GeometryReader { proxy in
            Text("Settings")
                .font(.headline)
                .foregroundStyle(.ink)
                .frame(width: proxy.size.width, height: proxy.safeAreaInsets.top)
                .offset(y: -proxy.safeAreaInsets.top)
        }
        // The window can still be dragged by its title, which VoiceOver already reads.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nil once the account is gone, because reading a removed account crashes.
    private var removing: Account? {
        confirmingRemove?.modelContext == nil ? nil : confirmingRemove
    }

    private func notice(_ message: GoogleAuth.ErrorMessage) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(message.text).fixedSize(horizontal: false, vertical: true)
            if let detail = message.detail { InfoButton(detail: detail, label: "More about this problem") }
        }
        .noticeBox()
        .padding(.bottom, 10)
    }

    @ViewBuilder private var accountsPart: some View {
        switch status {
        case .notSetUp:
            connectPrompt(
                title: "Google sign-in isn’t set up",
                text: "This build of chrono has no Google client ID, so it can’t connect accounts yet."
            )
            .disabled(true)
        case .signingIn(let clientID):
            WaitingForSignIn(clientID: clientID, cancel: actions.cancelConnect)
        case .noAccounts:
            connectPrompt(title: "No Google account yet", text: "Connect one to create meetings from it.")
        case .hasAccounts:
            ForEach(accounts) { account in
                AccountRow(
                    account: account, reconnect: { actions.connect(account) },
                    remove: { confirmingRemove = account })
            }
            Button("Connect another account") { actions.connect(nil) }
                .font(.body.weight(.medium))
                .buttonStyle(.tinted)
                .padding(.top, 12)
        }
    }

    private func connectPrompt(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            Text(text).fixedSize(horizontal: false, vertical: true)
            Button("Connect") { actions.connect(nil) }
                .font(.body.weight(.medium))
                .buttonStyle(.tinted)
                .padding(.top, 16)
        }
        .padding(.top, 4)
    }
}

private struct SettingsHeading: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(.heading).accessibilityAddTraits(.isHeader)
    }
}

/// An icon, a title with a note below, and what can be done about it.
private struct SettingsRow<Icon: View, Note: View, Trailing: View>: View {
    @ViewBuilder let icon: Icon
    let title: String
    /// Read together with the title, so the note is hidden from VoiceOver.
    let noteText: String
    @ViewBuilder let note: Note
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle).accessibilityLabel("\(title), \(noteText)")
                note.font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(minHeight: 54)
    }
}

private struct AccountRow: View {
    let account: Account
    let reconnect: () -> Void
    let remove: () -> Void

    var body: some View {
        // SwiftUI can redraw this after SwiftData removes its account, and reading it then crashes.
        if account.modelContext != nil {
            SettingsRow(
                icon: { Image(.googleG).resizable().scaledToFit().frame(width: 26, height: 26) },
                title: account.email, noteText: account.statusText,
                note: { status },
                trailing: { buttons })
        }
    }

    private var status: some View {
        HStack(spacing: 4) {
            Text(account.statusText)
                .foregroundStyle(account.state == .connected ? .secondaryInk : .problemText)
                .accessibilityHidden(true)
            if let detail = account.problemDetail {
                InfoButton(detail: detail, label: "More about \(account.email)")
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if account.state == .needsReconnect {
                Button("Reconnect", action: reconnect)
                    .font(.callout.weight(.medium))
                    .buttonStyle(.tinted)
                    .accessibilityLabel("Reconnect \(account.email)")
            }
            Button(action: remove) {
                Image(systemName: "trash")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondaryInk)
                    .frame(width: 34, height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(account.email)")
            .help("Remove \(account.email)")
        }
        .fixedSize()
    }
}

/// Shows the reason for a problem, as a tooltip or when clicked.
private struct InfoButton: View {
    let detail: String
    let label: String
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondaryInk).padding(4).contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Keeps the click area without making the line taller.
        .padding(-4)
        .accessibilityLabel(label)
        .help(detail)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            Text(detail)
                .font(.callout)
                .foregroundStyle(.ink)
                .textSelection(.enabled)
                .frame(maxWidth: 280, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
        }
    }
}

extension View {
    fileprivate func settingsMenu() -> some View {
        pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.large)
            .buttonBorderShape(.roundedRectangle(radius: 9))
    }
}

private struct BrowserRow: View {
    let browsers: JoinApp.Choices
    @Binding var preferredBundleID: String?

    var body: some View {
        HStack(spacing: 12) {
            Text("Open video calls in").accessibilityHidden(true)
            Spacer(minLength: 0)
            Picker("Open video calls in", selection: shownBundleID) {
                Text(browsers.defaultBrowserName.map { "Default browser (\($0))" } ?? "Default browser")
                    .tag(String?.none)
                Divider()
                ForEach(browsers.apps, id: \.bundleID) { Text($0.displayName).tag(Optional($0.bundleID)) }
            }
            .settingsMenu()
            .buttonSizing(.flexible)
            .frame(width: 220)
        }
        .frame(minHeight: 44)
    }

    /// The choice stays saved while its browser is missing, so it returns if that is installed again.
    private var shownBundleID: Binding<String?> {
        Binding(
            get: { browsers.availableApp(for: preferredBundleID)?.bundleID }, set: { preferredBundleID = $0 })
    }
}

private struct CountryRow: View {
    let chosen: [Country]
    let downloadStates: [String: PublicHolidayService.DownloadState]
    let toggle: (Country) -> Void
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("Show holidays in").accessibilityHidden(true)
            Spacer(minLength: 0)
            CountryPicker(chosen: chosen, downloadStates: downloadStates, toggle: toggle)
        }
        .frame(minHeight: 44)
        if let failureText = CountryList.failureText(for: countriesWithDownloadErrors) {
            HStack(spacing: 12) {
                Text(failureText).font(.callout).foregroundStyle(.problemText).lineLimit(1)
                Spacer(minLength: 0)
                if downloadStates.values.contains(.retryingSlowly) {
                    DownloadingLabel()
                } else {
                    Button("Try again", action: retry)
                        .font(.callout.weight(.medium))
                        // Not dimmed, because that would flicker during a quick attempt.
                        .buttonStyle(TintedButtonStyle(isDimmedWhenDisabled: false))
                        .fixedSize()
                        .disabled(downloadStates.values.contains(.retrying))
                }
            }
            .frame(minHeight: 38)
        }
    }

    /// Includes the ones being tried again.
    private var countriesWithDownloadErrors: [Country] {
        chosen.filter { country in downloadStates[country.code].map { $0 != .downloading } ?? false }
    }
}

private struct HolidaySourceRow: View {
    let source: PublicHolidaySource
    let change: (PublicHolidaySource) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("Get holidays from").accessibilityHidden(true)
            Spacer(minLength: 0)
            Picker("Get holidays from", selection: Binding(get: { source }, set: { change($0) })) {
                Text("Google").tag(PublicHolidaySource.google)
                Text("Vacanza").tag(PublicHolidaySource.vacanza)
            }
            .settingsMenu()
            .fixedSize()
        }
        .frame(minHeight: 44)
    }
}

private struct ContactsRow: View {
    let access: AddressBook.Access
    let change: () -> Void

    var body: some View {
        SettingsRow(
            // Larger, because the icon has a clear margin.
            icon: { Image.contactsApp.resizable().scaledToFit().frame(width: 32, height: 32) },
            title: "Apple Contacts", noteText: access.note,
            note: {
                Text(access.note)
                    .foregroundStyle(.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            },
            trailing: {
                if let title = access.buttonTitle {
                    Button(title, action: change)
                        .font(.callout.weight(.medium))
                        .buttonStyle(.tinted)
                        .fixedSize()
                        .accessibilityLabel(
                            access == .notAsked
                                ? "Allow access to Apple Contacts" : "Open Contacts access in System Settings")
                } else {
                    Text("Allowed").font(.callout).foregroundStyle(.secondaryInk)
                }
            })
    }
}

private struct WaitingForSignIn: View {
    let clientID: String
    let cancel: () -> Void
    @State private var showsHelp = false
    @State private var isCopied = false
    /// Restarts the wait when the ID is copied again.
    @State private var copyCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("Finish signing in with your browser")
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button("Cancel", action: cancel)
                    .font(.callout.weight(.medium))
                    .buttonStyle(.gray())
            }
            .frame(minHeight: 44)
            // Google shows this block only in the browser, so chrono can't detect it.
            Button {
                showsHelp.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: showsHelp ? "chevron.down" : "chevron.right")
                        .imageScale(.small)
                        .frame(width: 14)
                    Text("Blocked by your organization?")
                }
                .font(.body.weight(.medium))
                .frame(height: 36)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsHelp ? "Expanded" : "Collapsed")
            .padding(.top, 8)
            if showsHelp { help }
        }
        .task(id: copyCount) {
            guard copyCount > 0, (try? await Task.sleep(for: .seconds(1.6))) != nil else { return }
            isCopied = false
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Send this ID to your Google Workspace admin and ask them to allow chrono.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(clientID)
                    .font(.subheadline)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(isCopied ? "Copied" : "Copy ID", action: copy)
                    .font(.callout.weight(.medium))
                    .buttonStyle(.tinted)
                    .fixedSize()
            }
            .padding(6)
            .padding(.leading, 6)
            .background(.grayFill, in: .rect(cornerRadius: 11, style: .continuous))
        }
        .padding(.top, 2)
    }

    private func copy() {
        Clipboard.copy(clientID)
        isCopied = true
        copyCount += 1
        AccessibilityNotification.Announcement("Copied").post()
    }
}
