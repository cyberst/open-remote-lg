import AppIntents
import Darwin
import Foundation
import LGKit
enum WidgetRemoteButton: String, AppEnum {
    case power, volumeUp, volumeDown, mute, up, down, left, right, ok, home, back

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Remote button"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .power: "Power", .volumeUp: "Volume up", .volumeDown: "Volume down", .mute: "Mute",
        .up: "Up", .down: "Down", .left: "Left", .right: "Right", .ok: "OK", .home: "Home", .back: "Back"
    ]

    var key: RemoteKey {
        switch self {
        case .power: .power
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .mute: .mute
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .ok: .enter
        case .home: .home
        case .back: .back
        }
    }
}

struct WidgetRemoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Press TV Remote Button"
    static let isDiscoverable = false
    static let openAppWhenRun = false

    @Parameter(title: "Button") var button: WidgetRemoteButton
    @Parameter(title: "TV selection") var revision: String

    init() {}

    init(_ button: WidgetRemoteButton, revision: UUID) {
        self.button = button
        self.revision = revision.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let revision = UUID(uuidString: revision), let store = WidgetRemoteStore.live() {
            await WidgetRemoteCommands(store: store).press(button, revision: revision)
        }
        return .result()
    }
}

struct WidgetRemoteCommands {
    let store: WidgetRemoteStore
    var makeClient: @Sendable (TVDevice, String) -> any TVControlling = {
        LGTVClient.pairedRemote(device: $0, clientKey: $1)
    }
    var isReachable: @Sendable (String) async -> Bool = {
        await TVReachability.isReachable(host: $0, timeout: 0.7)
    }
    var wake: @Sendable (TVDevice) async -> Bool = {
        await WakeOnLAN.wake(macAddresses: $0.macAddresses, lastKnownHost: $0.host)
    }

    func press(_ button: WidgetRemoteButton, revision: UUID) async {
        // iOS runs one widget action at a time and suspends this process between taps, which also
        // aborts its sockets, so every press opens a fresh connection. The lock guards against
        // overlap with an intent running in the app process at the same time.
        let wait: Duration = button == .power ? .zero : .seconds(1.5)
        guard let descriptor = await store.acquireCommandLock(wait: wait) else { return }
        defer { close(descriptor) }
        guard let selection = store.selection(), selection.revision == revision else { return }
        let target = selection.target
        guard let key = store.clientKey(for: target.id) else {
            show(.pairAgain, for: selection)
            return
        }
        if button == .power {
            if store.state(for: selection).power.isTurningOff(at: .now) { return }
            if await !isReachable(target.host) {
                guard !Task.isCancelled, isCurrent(selection, key: key) else { return }
                await requestWake(selection)
                return
            }
        }

        let client = makeClient(target.device, key)
        do {
            let feedback = try await withConnection(client) {
                guard isCurrent(selection, key: key) else { return nil }
                if button == .power {
                    switch store.update(for: selection, { $0.power.requestOff(at: .now) }) {
                    case .send:
                        try await client.powerOff()
                        return .offSent
                    case .confirm: return .confirmOff
                    case .wait, nil: return nil
                    }
                }
                store.update(for: selection) { $0.power.connected(at: .now) }
                try await client.press(button.key)
                return nil
            }
            if !Task.isCancelled { show(feedback, for: selection) }
        } catch LGError.pairingRejected {
            show(.pairAgain, for: selection)
        } catch {
            if !Task.isCancelled {
                let waking = store.state(for: selection).power.isWaking(at: .now)
                show(waking ? .waking : .reconnect, for: selection)
            }
        }
    }

    private func requestWake(_ selection: WidgetSelection) async {
        let now = Date()
        if store.state(for: selection).power.isWaking(at: now) {
            show(.waking, for: selection)
            return
        }
        let device = selection.target.device
        guard device.macAddresses.contains(where: MACAddress.isUsable) else {
            show(.missingWakeInfo, for: selection)
            return
        }
        guard store.update(for: selection, { state in
            guard !state.power.isTurningOff(at: now), !state.power.isWaking(at: now) else { return false }
            state.power.startWake(at: now)
            return true
        }) == true else { return }
        if await wake(device) {
            show(.wakeSent, for: selection)
        } else {
            store.update(for: selection) { $0.power.cancelWake(startedAt: now) }
            if !Task.isCancelled { show(.wakeFailed, for: selection) }
        }
    }

    private func isCurrent(_ selection: WidgetSelection, key: String) -> Bool {
        store.selection() == selection && store.clientKey(for: selection.target.id) == key
    }

    private func show(_ feedback: WidgetFeedback?, for selection: WidgetSelection) {
        store.update(for: selection) { state in
            state.notice = feedback.map {
                let duration: TimeInterval
                switch $0 {
                case .confirmOff, .offSent: duration = 4
                case .waking, .wakeSent: duration = 30
                case .missingWakeInfo, .wakeFailed, .reconnect, .pairAgain: duration = 90
                }
                return WidgetNotice(feedback: $0, expires: .now.addingTimeInterval(duration))
            }
        }
    }

    private func withConnection(
        _ client: any TVControlling,
        send: @escaping @Sendable () async throws -> WidgetFeedback?
    ) async throws -> WidgetFeedback? {
        try await withThrowingTaskGroup(of: WidgetFeedback?.self) { group in
            group.addTask {
                try Task.checkCancellation()
                try await client.connect()
                try Task.checkCancellation()
                return try await send()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw LGError.timeout
            }
            do {
                let feedback = try await group.next() ?? nil
                group.cancelAll()
                await client.disconnect()
                return feedback
            } catch {
                group.cancelAll()
                await client.disconnect()
                throw error
            }
        }
    }
}
