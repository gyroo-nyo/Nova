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
    private var rightCommand: RightCommand?
    /// Esc dismisses the pill while it shows something. Only held while there's something to
    /// dismiss, so Esc works as usual in other apps the rest of the time.
    private var dismissKey: Hotkey?
    private var winking = false
    /// Why nobody can see or hear him right now (see `screenChanged`).
    private var displayAsleep = false, locked = false, sessionInactive = false, covered = false
    /// Counts display sleeps, so a wake's delayed handling is dropped if it slept again meanwhile.
    private var sleeps = 0
    /// The installed games list needs reading again: at launch, and when a drive comes or goes.
    private var gamesStale = true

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
        Ollama.stopOrphan() // left running if Nova crashed or was killed last time
        let panel = NotchPanel(model: model)
        self.panel = panel
        placePanel()
        panel.orderFrontRegardless()
        // `-playDemo YES` plays a full request on launch, to record him.
        if UserDefaults.standard.bool(forKey: "playDemo") { demo.playSequence() }
        watchLeisure()

        hotkey = Hotkey { [weak self] in self?.voice.listenNow() }
        rightCommand = RightCommand(
            hold: { [weak self] in self?.voice.holdToTalk() },
            release: { [weak self] in self?.voice.letGo() },
            cancel: { [weak self] in self?.voice.cancelHold() }
        )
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
        ClaudeWatcher.shared.start(model: model)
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
            // Wait for the display to finish reconfiguring: redrawing mid-wake crashed in PillView (2 Dec, twice).
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self?.placePanel() } }
        }
        // Lid opened / screen woke: he's caught napping, then wakes up with a hop.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let sleeps = MainActor.assumeIsolated { self?.sleeps }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated {
                    guard let self, self.sleeps == sleeps else { return }
                    self.displayAsleep = false
                    self.screenChanged()
                    self.model.buddyEpoch += 1
                    self.napThenWake()
                }
            }
        }
        // Display asleep, screen locked, another user's session, or the panel covered: he stops
        // moving, and (all but covered) the mic stops until you're back.
        let workspace = NSWorkspace.shared.notificationCenter
        watch(workspace, NSWorkspace.screensDidSleepNotification, nil) { $0.displayAsleep = true; $0.sleeps += 1 }
        watch(workspace, NSWorkspace.sessionDidResignActiveNotification, nil) { $0.sessionInactive = true }
        watch(workspace, NSWorkspace.sessionDidBecomeActiveNotification, nil) { $0.sessionInactive = false }
        // Delivered at once: by default AppKit holds these while Nova isn't the active app (it never is).
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenLocked), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screenUnlocked), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        watch(NotificationCenter.default, NSWindow.didChangeOcclusionStateNotification, panel) { $0.covered = !panel.occlusionState.contains(.visible) }
        watch(workspace, NSWorkspace.didMountNotification, nil) { $0.gamesStale = true }
        watch(workspace, NSWorkspace.didUnmountNotification, nil) { $0.gamesStale = true }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any?, _ change: @escaping @MainActor (AppDelegate) -> Void) {
        center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                self.screenChanged()
            }
        }
    }

    // Selector callbacks carry no actor: hop to the main actor in order, wherever they arrive.
    @objc nonisolated private func screenLocked() { DispatchQueue.main.async { MainActor.assumeIsolated { self.locked = true; self.screenChanged() } } }
    @objc nonisolated private func screenUnlocked() { DispatchQueue.main.async { MainActor.assumeIsolated { self.locked = false; self.screenChanged() } } }

    func applicationWillTerminate(_ notification: Notification) {
        Ollama.stopServer() // only the one Nova started
    }

    private func screenChanged() {
        let away = displayAsleep || locked || sessionInactive
        voice.setScreenAway(away)
        let visible = !away && !covered
        if model.visible != visible {
            novaLog.info("robot \(visible ? "visible" : "hidden", privacy: .public) (asleep \(self.displayAsleep), locked \(self.locked), inactive \(self.sessionInactive), covered \(self.covered))")
            model.visible = visible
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

    /// Every 3 s while he's visible and idle: are you playing a game or watching a movie? Then he joins in.
    /// `-playGame YES` / `-playMovie YES` / `-playStudy YES` force it, to record him.
    private func watchLeisure() {
        let defaults = UserDefaults.standard
        let forced: Leisure? = defaults.bool(forKey: "playGame") ? .gaming : defaults.bool(forKey: "playMovie") ? .watching : defaults.bool(forKey: "playStudy") ? .studying : nil
        Task { [weak self] in
            var macGames: [String] = []
            var lastHolds: [Leisure.Hold] = []
            var polls = 0
            while true {
                if let self, forced != nil || Power.pollsLeisure(visible: model.visible, state: model.state) {
                    if gamesStale { // the installed list: at launch and when a drive comes or goes
                        gamesStale = false
                        // CrossOver games count too: newer CrossOver runs the game as <Game>.app/Contents/MacOS/Menu Helper, with no C:\…\.exe line.
                        macGames = await Task.detached { Games.installed().filter(\.isGame).map(\.url.path) }.value
                    }
                    let ps = (try? await Shell.run("/bin/ps", ["-axo", "comm="])) ?? nil
                    let holds = Leisure.currentHolds()
                    // Who keeps the display awake, whenever that changes: tells what to match for a player that isn't recognized yet.
                    if holds != lastHolds { novaLog.info("display held awake by: \(holds.map { "\($0.process) (\($0.type))" }.joined(separator: ", "), privacy: .public)"); lastHolds = holds }
                    let now = forced ?? Leisure.detect(ps: ps ?? "", macGames: macGames, holds: holds, front: NSWorkspace.shared.frontmostApplication?.localizedName)
                    if model.leisure != now { model.leisure = now }
                    if polls % 10 == 0 { Questline.writeSignal(now) }   // every 30 s: Rook stays quiet while you game
                    polls += 1
                }
                try? await Task.sleep(for: .seconds(Power.leisurePollEvery))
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
