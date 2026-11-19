import AppKit
import Carbon.HIToolbox
import NovaKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = HUDModel()
    private(set) lazy var demo = DemoScript(model: model)
    private(set) lazy var voice = VoiceController(model: model)
    private var panel: NotchPanel?
    private var hotkey: Hotkey?
    /// Esc dismisses the pill while it shows something. Only held while there's something to
    /// dismiss, so Esc works as usual in other apps the rest of the time.
    private var dismissKey: Hotkey?
    private var winking = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let files = SelfTest.replayFiles {
            Task { await SelfTest.replay(files) }
            return
        }
        if let files = SelfTest.files {
            Task { await SelfTest.run(files) }
            return
        }
        Recursive.register()
        let panel = NotchPanel(model: model)
        self.panel = panel
        placePanel()
        panel.orderFrontRegardless()
        // `-playDemo YES` plays a full request on launch, to record him.
        if UserDefaults.standard.bool(forKey: "playDemo") { demo.playSequence() }
        watchLeisure()

        hotkey = Hotkey { [weak self] in self?.voice.listenNow() }
        model.onShow = { [weak self] state in
            SoundPlayer.shared.stateChanged(to: state)
            self?.updateDismissKey(state)
        }
        voice.assistant = Assistant(
            backend: AppleModel(),
            confirm: { [weak self] content in await self?.wink(content) ?? false },
            copy: { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            },
            coder: Ollama(),
            askSite: { WatchSitePrompt.ask() },
            showCommands: { CommandsWindow.show() }
        )
        CommandsWindow.showOnFirstLaunch()
        // `-showWindow history|settings|commands`: open a window on launch, for screenshots.
        switch UserDefaults.standard.string(forKey: "showWindow") {
        case "history": HistoryWindow.show()
        case "settings": SettingsWindow.show()
        case "commands": CommandsWindow.show()
        default: break
        }
        if let command = UserDefaults.standard.string(forKey: "runCommand") {
            Task { try? await Task.sleep(for: .seconds(3)); voice.run(command) }
            // `-runCommand2 "…" -runAgainAfter 4`: a second one mid-reply, to see him cut off a walk.
            if let again = UserDefaults.standard.string(forKey: "runCommand2") {
                let wait = UserDefaults.standard.double(forKey: "runAgainAfter")
                Task { try? await Task.sleep(for: .seconds(3 + (wait > 0 ? wait : 4))); voice.run(again) }
            }
        }
        Task { await voice.turnOn() }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.placePanel() }
        }
        // Lid opened / screen woke: he's caught napping, then wakes up with a hop.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.napThenWake() }
        }
    }

    /// Only from idle: muted is already asleep, and any other state is busy with you.
    private func napThenWake() {
        guard model.state == .idle else { return }
        model.show(.muted)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(BuddyPose.macWakeNap))
            guard let self, model.state == .muted, voice.isWakeWordOn else { return }
            model.show(.idle)
        }
    }

    /// Wink: shows the question and waits for ⏎ (yes) or esc (no). Those two keys are only
    /// taken while he's asking; after 30s it counts as no.
    private func updateDismissKey(_ state: FaceState) {
        let showing = ![.idle, .listening, .muted].contains(state)
        // During a real wink, the wink owns Esc (it means "no").
        guard showing, !winking else { dismissKey = nil; return }
        if dismissKey == nil {
            dismissKey = Hotkey(keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in
                guard let self else { return }
                demo.stop()
                model.show(voice.isWakeWordOn ? .idle : .muted)
            }
        }
    }

    private func wink(_ content: HUDContent) async -> Bool {
        winking = true
        defer { winking = false }
        model.show(.confirm, content)
        var keys: [Hotkey] = []
        defer { keys.removeAll() }
        return await withCheckedContinuation { continuation in
            var pending: CheckedContinuation<Bool, Never>? = continuation
            let answer: @MainActor (Bool) -> Void = { yes in
                pending?.resume(returning: yes)
                pending = nil
            }
            keys = [
                Hotkey(keyCode: UInt32(kVK_Return), modifiers: 0) { answer(true) },
                Hotkey(keyCode: UInt32(kVK_Escape), modifiers: 0) { answer(false) },
            ]
            Task { try? await Task.sleep(for: .seconds(30)); answer(false) }
        }
    }

    /// Every second: are you playing a game or watching a movie? Then he joins in while idle.
    /// `-playGame YES` / `-playMovie YES` force it, to record him.
    private func watchLeisure() {
        let defaults = UserDefaults.standard
        let forced: Leisure? = defaults.bool(forKey: "playGame") ? .gaming : defaults.bool(forKey: "playMovie") ? .watching : nil
        Task { [weak self] in
            var macGames: [String] = []
            var lastHolds: [Leisure.Hold] = []
            for tick in 0... {
                if tick % 300 == 0 { // the installed list, every 5 minutes
                    // CrossOver games count too: newer CrossOver runs the game as <Game>.app/Contents/MacOS/Menu Helper, with no C:\…\.exe line.
                    macGames = await Task.detached { Games.installed().filter(\.isGame).map(\.url.path) }.value
                }
                let ps = (try? await Shell.run("/bin/ps", ["-axo", "comm="])) ?? nil
                let holds = Leisure.currentHolds()
                // Who keeps the display awake, whenever that changes: tells what to match for a player that isn't recognized yet.
                if holds != lastHolds { novaLog.info("display held awake by: \(holds.map { "\($0.process) (\($0.type))" }.joined(separator: ", "), privacy: .public)"); lastHolds = holds }
                let now = forced ?? Leisure.detect(ps: ps ?? "", macGames: macGames, holds: holds, front: NSWorkspace.shared.frontmostApplication?.localizedName)
                if let self, self.model.leisure != now { self.model.leisure = now }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Pins the pill to the notched screen, or the main screen when there is no notch.
    private func placePanel() {
        guard let panel, let screen = NSScreen.notched ?? NSScreen.main else { return }
        model.notch = screen.notchGeometry
        panel.pin(to: screen)
    }
}
