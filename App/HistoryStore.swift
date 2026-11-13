import Foundation
import NovaKit
import Observation

/// Every request he handled, saved to ~/Library/Application Support/Nova/history.json.
/// Nothing leaves this Mac. Turned off in Settings → "Keep history".
@MainActor
@Observable
final class HistoryStore {
    static let shared = HistoryStore()
    static let offKey = "historyOff"

    private(set) var history: History
    private let url = URL.applicationSupportDirectory.appending(path: "Nova/history.json")

    private init() { history = History.load(from: url) }

    static var isOn: Bool { !UserDefaults.standard.bool(forKey: offKey) }

    func add(_ entry: HistoryEntry) {
        guard Self.isOn else { return }
        history.add(entry)
        save()
    }

    func clear() {
        history.clear()
        save()
    }

    private func save() {
        do { try history.save(to: url) } catch { novaLog.error("history not saved: \(error.localizedDescription, privacy: .public)") }
    }
}
