import AppKit
import NovaKit
import SwiftUI

/// "What can I say?": every command, grouped, with a filter. Opens from the menu, by saying
/// "what can you do?", and once on first launch.
@MainActor
enum CommandsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 700),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.title = "What can I say?"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Theme.hud)
            // Opened from the menu over a full-screen app, show it there instead of on another Space.
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.minSize = NSSize(width: 420, height: 360)
            // A cheat sheet you read while working: keep it above other apps until closed.
            window.level = .floating
            window.contentView = NSHostingView(rootView: CommandsView())
            window.center()
            self.window = window
        }
        // Opened by voice while you're in another app, a plain activate() can be refused: put
        // the window on top regardless, then make it key so the filter takes typing.
        NSApp.activate()
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Shows the list the first time Nova ever runs.
    static func showOnFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: "seenCommands") else { return }
        UserDefaults.standard.set(true, forKey: "seenCommands")
        show()
    }
}

private struct CommandsView: View {
    @State private var filter = ""
    @FocusState private var filterFocused: Bool

    private var groups: [NovaKit.Commands.Group] {
        let words = filter.lowercased().split(separator: " ")
        guard !words.isEmpty else { return NovaKit.Commands.groups }
        return NovaKit.Commands.groups.compactMap { group in
            let hits = group.commands.filter { command in
                let text = "\(group.title) \(command.say) \(command.does)".lowercased()
                return words.allSatisfy { text.contains($0) }
            }
            return hits.isEmpty ? nil : NovaKit.Commands.Group(title: group.title, symbol: group.symbol, commands: hits)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What can I say?")
                    .font(Recursive.font(size: 28, weight: 700, casual: 1, mono: 0))
                    .tracking(-0.02 * 28)
                    .foregroundStyle(Theme.onHud)
                Text("Start with “Hey Nova”, or press ⌥ Space. English and Hinglish both work.")
                    .textStyle(.speechMd)
                    .foregroundStyle(Theme.onHudMuted)
                searchField.padding(.top, 10)
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 14)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(groups) { group in
                        GroupView(group: group)
                    }
                    if groups.isEmpty { emptyState }
                    Text("Say “what can you do?” any time to open this again.")
                        .textStyle(.dataSm)
                        .foregroundStyle(Theme.onHudMuted)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .defaultScrollAnchor(.top)
        }
        .frame(minWidth: 420, minHeight: 360)
        .background(Theme.hud)
        .onAppear { filterFocused = true }
        // Esc clears the filter, or closes the window when there's nothing to clear.
        .onKeyPress(.escape) {
            if filter.isEmpty { NSApp.keyWindow?.performClose(nil) } else { filter = "" }
            return .handled
        }
        .background {
            Button("Filter") { filterFocused = true }.keyboardShortcut("f").hidden()
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing matches “\(filter)”. Anything that isn't a command is a chat with Nova.")
                .textStyle(.speechMd)
                .foregroundStyle(Theme.onHud)
            HStack(spacing: 8) {
                Text("Try").textStyle(.dataMd).foregroundStyle(Theme.onHudMuted)
                ForEach(["Music", "Search", "Watch", "Ask an AI"], id: \.self) { topic in
                    Button(topic) { filter = topic.lowercased() }
                        .buttonStyle(.plain)
                        .textStyle(.dataMd)
                        .foregroundStyle(Theme.onHud)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Theme.hudRaised, in: Capsule())
                        .contentShape(Capsule())
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.onHudMuted)
                .accessibilityHidden(true)
            TextField("", text: $filter, prompt: Text("Filter, like “music” or “screenshot”").foregroundStyle(Theme.onHudMuted))
                .textFieldStyle(.plain)
                .textStyle(.dataMd)
                .foregroundStyle(Theme.onHud)
                .focused($filterFocused)
                .accessibilityLabel("Filter commands")
            if !filter.isEmpty {
                Button { filter = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.onHudMuted)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, filter.isEmpty ? 12 : 4)
        .frame(minHeight: 38)
        .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        // DESIGN.md: focus rings are 2px on-surface, never amber (amber means the mic is open).
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.onHud.opacity(filterFocused ? 1 : 0), lineWidth: 2)
        }
    }
}

private struct GroupView: View {
    let group: NovaKit.Commands.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(group.title.uppercased()).textStyle(.labelCaps)
            } icon: {
                Image(systemName: group.symbol).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.onHudMuted)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(group.commands.enumerated()), id: \.element.id) { index, command in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(command.routed || command.say.first?.isLetter == true ? "“\(command.say)”" : command.say)
                            .textStyle(.speechMd)
                            .foregroundStyle(Theme.onHud)
                        Text(command.does)
                            .textStyle(.dataMd)
                            .foregroundStyle(Theme.onHudMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .textSelection(.enabled)
                    .accessibilityElement(children: .combine)
                    if index < group.commands.count - 1 {
                        Rectangle().fill(Theme.borderDark).frame(height: 1).padding(.leading, 14).accessibilityHidden(true)
                    }
                }
            }
            .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
