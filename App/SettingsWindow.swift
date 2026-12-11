import AppKit
import NovaKit
import ServiceManagement
import SwiftUI

enum SettingsWindow {
    @MainActor static func show() {
        NovaWindow.show("Settings", size: NSSize(width: 460, height: 680)) { SettingsView() }
    }
}

private struct SettingsView: View {
    @AppStorage("soundsOff") private var soundsOff = false
    @AppStorage(HistoryStore.offKey) private var historyOff = false
    @State private var site = Watch.site

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Settings")
                    .font(Recursive.font(size: 28, weight: 700, casual: 1, mono: 0))
                    .tracking(-0.02 * 28)
                    .foregroundStyle(Theme.onHud)

                Group_("General") {
                    Item("Open at Login", "Starts Nova when you log in, so he's always on the notch.") { LoginItemToggle() }
                    Item("Sound effects", "His three little chirps.") {
                        Toggle("", isOn: Binding(get: { !soundsOff }, set: { soundsOff = !$0 }))
                    }
                }

                Group_("Listening") {
                    Item("Hinglish mode", "Adds a Hindi recognizer and Whisper (about 600 MB of memory). Nova restarts to switch.") {
                        Toggle("", isOn: Binding(get: { VoiceController.hinglish }, set: { _ in Self.switchLanguage() }))
                    }
                }

                Group_("Claude Code") {
                    Item("Watch Claude Code", "Says when Claude is done or needs you. Adds hooks to ~/.claude/settings.json (backup kept next to it). Restart running sessions to pick it up.") {
                        ClaudeToggle()
                    }
                }

                Group_("Watching") {
                    Item("Movie site", site.map { "Titles open on \(Watch.host(of: $0)). Say \"…on Stremio\" for Stremio." } ?? "Set one to watch there instead of Stremio.") {
                        Button("Change…") { WatchSitePrompt.change(); site = Watch.site }
                    }
                }

                Group_("Privacy") {
                    Item("Keep history", "Saves what you asked and how long it took, only on this Mac.") {
                        Toggle("", isOn: Binding(get: { !historyOff }, set: { historyOff = !$0 }))
                    }
                    Item("History", "See past requests and response times.") {
                        Button("Open…") { HistoryWindow.show() }
                    }
                }

                Text("Nova \(NovaInfo.version)")
                    .textStyle(.dataSm)
                    .foregroundStyle(Theme.onHudMuted)
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 400, minHeight: 360)
        .background(Theme.hud)
        .toggleStyle(.switch)
        .tint(Theme.success)
    }

    /// The recognizers start once, so switching language relaunches Nova.
    static func switchLanguage() {
        UserDefaults.standard.set(!VoiceController.hinglish, forKey: "hinglish")
        let app = Bundle.main.bundleURL.path
        Process.launchedProcess(launchPath: "/bin/sh", arguments: ["-c", "sleep 1; open \"\(app)\""])
        NSApp.terminate(nil)
    }
}

private struct Group_<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).textStyle(.labelCaps).foregroundStyle(Theme.onHudMuted).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct Item<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let control: Control
    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).textStyle(.speechMd).foregroundStyle(Theme.onHud)
                Text(detail).textStyle(.dataMd).foregroundStyle(Theme.onHudMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control.labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct ClaudeToggle: View {
    @State private var isOn = ClaudeWatcher.isOn
    @State private var error: String?

    var body: some View {
        VStack(alignment: .trailing) {
            Toggle("Watch Claude Code", isOn: Binding(get: { isOn }, set: { want in
                do { try ClaudeWatcher.set(want); error = nil } catch { self.error = "Couldn't read ~/.claude/settings.json" }
                isOn = ClaudeWatcher.isOn
            }))
            if let error { Text(error).textStyle(.dataSm).foregroundStyle(Theme.error) }
        }
    }
}

/// "Open at Login": macOS's own login items (System Settings → General → Login Items).
private struct LoginItemToggle: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        VStack(alignment: .trailing) {
            Toggle("Open at Login", isOn: Binding(
                get: { isOn },
                set: { want in
                    do {
                        if want { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                    }
                    isOn = SMAppService.mainApp.status == .enabled
                }
            ))
            if let error { Text(error).textStyle(.dataSm).foregroundStyle(Theme.error) }
        }
    }
}
