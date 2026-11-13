import NovaKit
import SwiftUI

@main
struct NovaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Nova", systemImage: "circle.grid.2x1.fill") {
            Text("Nova \(NovaInfo.version)")
            Button("What can I say?") { CommandsWindow.show() }
                .keyboardShortcut("/")
            Button("History…") { HistoryWindow.show() }
                .keyboardShortcut("y")
            Button("Settings…") { SettingsWindow.show() }
                .keyboardShortcut(",")
            Divider()
            Button("Talk now   ⌥Space") { delegate.voice.listenNow() }
            if delegate.voice.isWakeWordOn {
                Button("Stop listening for “Hey Nova”") { Task { await delegate.voice.turnOff() } }
            } else {
                Button("Listen for “Hey Nova”") { Task { await delegate.voice.turnOn() } }
            }
            if let error = delegate.voice.lastError {
                Text(error)
            }
            Text("Heard: \(delegate.voice.lastHeard.map { String($0.prefix(60)) } ?? "nothing yet")")
            if VoiceController.hinglish {
                Text("Whisper: \(delegate.voice.whisperStatus)")
            }
            Divider()
            Section("Debug: face") {
                ForEach(FaceState.allCases, id: \.self) { state in
                    Button(String(describing: state).capitalized) { delegate.demo.show(state) }
                }
                Button("Play a full request") { delegate.demo.playSequence() }
                    .keyboardShortcut("p")
            }
            Divider()
            Button("Quit Nova") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
