import AppKit
import SwiftUI

extension Image {
    /// The icon of this Mac's Contacts app.
    static var contactsApp: Image {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.AddressBook") else {
            return Image(systemName: "person.crop.square")
        }
        return Image(nsImage: NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false)))
    }
}
