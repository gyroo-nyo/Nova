import AppKit
import NovaKit
import SwiftUI

/// Opens a Nova-styled window (dark, like the notch), reusing it if it's already open.
@MainActor
enum NovaWindow {
    private static var windows: [String: NSWindow] = [:]

    static func show(_ title: String, size: NSSize, content: () -> some View) {
        let window = windows[title] ?? {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.title = title
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Theme.hud)
            // Opened from the menu over a full-screen app, show it there instead of on another Space.
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: content())
            window.center()
            windows[title] = window
            return window
        }()
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }
}

enum HistoryWindow {
    @MainActor static func show() {
        NovaWindow.show("History", size: NSSize(width: 560, height: 640)) { HistoryView() }
    }
}

private struct HistoryView: View {
    private let store = HistoryStore.shared
    @State private var filter = ""
    @State private var confirmClear = false

    private var entries: [HistoryEntry] {
        let words = filter.lowercased().split(separator: " ")
        guard !words.isEmpty else { return store.history.entries }
        return store.history.entries.filter { entry in
            let text = "\(entry.heard) \(entry.reply ?? "")".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("History")
                        .font(Recursive.font(size: 28, weight: 700, casual: 1, mono: 0))
                        .tracking(-0.02 * 28)
                        .foregroundStyle(Theme.onHud)
                    Spacer()
                    if !store.history.entries.isEmpty {
                        Button("Clear…") { confirmClear = true }
                            .buttonStyle(.plain)
                            .textStyle(.dataMd)
                            .foregroundStyle(Theme.onHudMuted)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(Theme.hudRaised, in: Capsule())
                    }
                }
                latencyLine
                TextField("", text: $filter, prompt: Text("Filter").foregroundStyle(Theme.onHudMuted))
                    .textFieldStyle(.plain)
                    .textStyle(.dataMd)
                    .foregroundStyle(Theme.onHud)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 38)
                    .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.top, 10)
                    .accessibilityLabel("Filter history")
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) { // not Lazy: rows inserted while open drew upside down
                    ForEach(entries) { Row(entry: $0) }
                    if entries.isEmpty {
                        Text(store.history.entries.isEmpty
                             ? (HistoryStore.isOn ? "Nothing yet. Say “Hey Nova” and it shows up here." : "History is off. Turn it on in Settings.")
                             : "Nothing matches “\(filter)”.")
                            .textStyle(.speechMd)
                            .foregroundStyle(Theme.onHudMuted)
                            .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .frame(minWidth: 420, minHeight: 360)
        .background(Theme.hud)
        .confirmationDialog("Clear all history?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { store.clear() }
        } message: {
            Text("This deletes every saved request on this Mac. It can't be undone.")
        }
    }

    @ViewBuilder private var latencyLine: some View {
        if let latency = store.history.latency() {
            Text("Usually \(Self.seconds(latency.median)) from when you stop talking · 9 in 10 under \(Self.seconds(latency.p90)) · last \(latency.count)")
                .textStyle(.dataSm)
                .foregroundStyle(Theme.onHudMuted)
        } else {
            Text("Everything you ask Nova, kept only on this Mac.")
                .textStyle(.speechMd)
                .foregroundStyle(Theme.onHudMuted)
        }
    }

    static func seconds(_ s: Double) -> String { String(format: "%.1fs", s) }
}

private struct Row: View {
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("“\(entry.heard)”").textStyle(.speechMd).foregroundStyle(Theme.onHud)
                Spacer(minLength: 12)
                Text(HistoryView.seconds(entry.total))
                    .textStyle(.dataSm)
                    .foregroundStyle(entry.outcome == "failure" ? Theme.error : Theme.onHudMuted)
                    .help(entry.hearing.map { "Hearing \(HistoryView.seconds($0)) + doing \(HistoryView.seconds(entry.doing))" } ?? "Doing \(HistoryView.seconds(entry.doing))")
            }
            if let reply = entry.reply, !reply.isEmpty {
                Text(reply).textStyle(.dataMd).foregroundStyle(Theme.onHudMuted).lineLimit(3)
            }
            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                .textStyle(.dataSm)
                .foregroundStyle(Theme.onHudMuted.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString([entry.heard, entry.reply].compactMap { $0 }.joined(separator: "\n"), forType: .string)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.borderDark).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
