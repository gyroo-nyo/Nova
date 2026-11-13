import AppKit
import NovaKit

/// The one-time "where do you watch?" box, for Macs without Stremio. Also behind the menu's
/// "Movie site…" item.
@MainActor
enum WatchSitePrompt {
    /// What was typed, or nil if cancelled.
    static func ask() -> String? {
        let alert = NSAlert()
        alert.messageText = "Where do you watch movies and shows?"
        alert.informativeText = """
            Stremio isn't installed, so Nova opens titles on a site you choose.

            Type the site (like netflix.com) and Nova jumps to the title's page there. \
            Or paste a search link with {title} where the name goes.
            """
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.placeholderString = "netflix.com"
        field.stringValue = Watch.site ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    /// The menu item: change the site (or set it before the first "I want to watch").
    static func change() {
        guard let typed = ask() else { return }
        if typed.trimmingCharacters(in: .whitespaces).isEmpty {
            UserDefaults.standard.removeObject(forKey: Watch.key)
        } else if let link = Watch.site(from: typed) {
            UserDefaults.standard.set(link, forKey: Watch.key)
        } else {
            let alert = NSAlert()
            alert.messageText = "That doesn't look like a link."
            alert.informativeText = "Try something like netflix.com."
            alert.runModal()
        }
    }
}
