import Foundation
import LGKit

/// Mirrors the phone's text field into the TV's focused text field, live.
///
/// Edits are debounced lightly, diffed against what the TV is believed to contain (`TextMirror`),
/// and sent strictly in order by a single sender task. TV-side changes (`observeKeyboard()`) flow back
/// into the phone field when the user isn't mid-typing.
@MainActor
@Observable
final class KeyboardSync {
    var text = ""
    private(set) var tvFieldActive = false

    private var foregroundID: String?
    var searchesYouTube: Bool {
        !tvFieldActive && (foregroundID == "youtube" || foregroundID?.hasPrefix("youtube.leanback.") == true)
    }

    var netflixWithoutField: Bool { !tvFieldActive && foregroundID == "netflix" }

    func foregroundChanged(to id: String?) {
        guard id != foregroundID else { return }
        let switchingApps = foregroundID != nil
        let wasSearching = searchesYouTube
        foregroundID = id
        if wasSearching || searchesYouTube {
            debounce?.cancel()
            outbox.removeAll()
            mirror = TextMirror()
            // Never forward a search draft to another app or reuse a previous TV field as a query.
            if switchingApps { text = "" }
        }
    }

    @ObservationIgnored weak var session: TVSession?
    @ObservationIgnored private var mirror = TextMirror()
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var outbox: [Outgoing] = []
    @ObservationIgnored private var pump: Task<Void, Never>?

    private enum Outgoing { case edit(TextEditOp), enter, search(String, String) }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Called for every committed change of `text` by the user.
    func userEdited() {
        debounce?.cancel()
        guard !searchesYouTube else { return }
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Sends whatever hasn't been sent yet, right now.
    func flush() {
        debounce?.cancel(); debounce = nil
        guard !searchesYouTube else { return }
        let ops = mirror.localChanged(to: text, now: Self.now)
        enqueue(ops.map(Outgoing.edit))
    }

    func sendEnter() {
        if searchesYouTube, let id = foregroundID {
            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty { enqueue([.search(id, query)]) }
            return
        }
        flush()
        enqueue([.enter])
    }

    /// Follows the TV's keyboard state until cancelled. Run from `.task(id:)` keyed on the connected TV.
    func observe(_ tv: any TVControlling) async {
        for await state in tv.observeKeyboard() {
            guard !Task.isCancelled else { return }
            receive(state)
        }
    }

    func receive(_ state: KeyboardState) {
        let wasSearching = searchesYouTube
        tvFieldActive = state.visible
        if searchesYouTube != wasSearching {
            text = ""
            outbox.removeAll()
            debounce?.cancel()
            mirror = TextMirror()
        }
        if let adopt = mirror.tvReported(state, localText: text, now: Self.now) {
            text = adopt
        }
    }

    private func enqueue(_ items: [Outgoing]) {
        guard !items.isEmpty else { return }
        outbox.append(contentsOf: items)
        guard pump == nil else { return }
        pump = Task { [weak self] in
            await self?.drain()
            self?.pump = nil
        }
    }

    func waitForPendingCommands() async { await pump?.value }

    private func drain() async {
        while !outbox.isEmpty {
            let item = outbox.removeFirst()
            guard let tv = session?.tv else {
                outbox.removeAll()
                session?.lastError = LGError.notConnected.localizedDescription
                return
            }
            do {
                switch item {
                case .edit(.insert(let s)): try await tv.insertText(s, replace: false)
                case .edit(.replace(let s)): try await tv.insertText(s, replace: true)
                case .edit(.delete(let n)): try await tv.deleteCharacters(n)
                case .search(let id, let query):
                    guard searchesYouTube, foregroundID == id else { continue }
                    // YouTube's webOS in-app search target is a query string.
                    var components = URLComponents()
                    components.queryItems = [URLQueryItem(name: "q", value: query)]
                    guard let target = components.percentEncodedQuery else { continue }
                    // Stock YouTube declares contentTarget. Some webOS builds declare target.
                    let value = JSON.string(target.replacingOccurrences(of: "+", with: "%2B"))
                    try await tv.launchApp(id: id, params: ["contentTarget": value, "target": value])
                case .enter: try await tv.sendEnter()
                }
            } catch {
                session?.lastError = error.localizedDescription
                // Later edits were relative to text the TV may not have; resync with a full rewrite next time.
                outbox.removeAll { if case .edit = $0 { true } else { false } }
                mirror.markOutOfSync()
            }
        }
    }
}
