import Foundation
import Darwin
import LGKit

enum RemoteWidget {
    static let kind = "HomeScreenRemote"
    static let appURL = URL(string: "openremoteforlg://widget-remote")!
}

/// Only the selected TV is projected into the group container. The last-connected date and pairing
/// key stay out of this file, and WidgetKit entries receive only the visible name and opaque ID.
struct WidgetTV: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let host: String
    let macAddresses: [String]
    let useSecureSocket: Bool?

    init(_ device: TVDevice) {
        id = device.id
        name = device.name
        host = device.host
        macAddresses = device.macAddresses
        useSecureSocket = device.useSecureSocket
    }

    var device: TVDevice {
        TVDevice(id: id, name: name, host: host, macAddresses: macAddresses, useSecureSocket: useSecureSocket)
    }
}

enum WidgetFeedback: String, Codable, Sendable {
    case wakeSent, waking, confirmOff, offSent, missingWakeInfo, wakeFailed, reconnect, pairAgain
}

struct WidgetNotice: Codable, Equatable, Sendable {
    let feedback: WidgetFeedback
    let expires: Date
}

/// Persisted so the next press gets the same protection even if iOS restarts the intent process.
struct RemotePowerProtection: Codable, Equatable, Sendable {
    enum OffAction: Equatable { case send, confirm, wait }

    private var wakeRequested: Date?
    private var wakeConfirmed: Date?
    private var offArmed: Date?
    private var offRequested: Date?

    func isWaking(at now: Date) -> Bool {
        wakeConfirmed == nil && recent(wakeRequested, at: now, for: 30)
    }

    func isTurningOff(at now: Date) -> Bool {
        recent(offRequested, at: now, for: 4)
    }

    mutating func startWake(at now: Date) {
        self = Self()
        wakeRequested = now
    }

    mutating func cancelWake(startedAt: Date) {
        if wakeRequested == startedAt, wakeConfirmed == nil { wakeRequested = nil }
    }

    mutating func connected(at now: Date) {
        if wakeConfirmed == nil, recent(wakeRequested, at: now, for: 45) { wakeConfirmed = now }
    }

    mutating func requestOff(at now: Date) -> OffAction {
        if isTurningOff(at: now) { return .wait }
        connected(at: now)
        if recent(wakeConfirmed, at: now, for: 15), !recent(offArmed, at: now, for: 4) {
            offArmed = now
            return .confirm
        }
        self = Self()
        offRequested = now
        return .send
    }

    private func recent(_ date: Date?, at now: Date, for duration: TimeInterval) -> Bool {
        guard let date else { return false }
        let elapsed = now.timeIntervalSince(date)
        return elapsed >= 0 && elapsed < duration
    }
}

struct WidgetSelection: Codable, Equatable, Sendable {
    let revision: UUID
    let target: WidgetTV
}

struct WidgetRemoteState: Codable, Equatable, Sendable {
    let revision: UUID
    var power = RemotePowerProtection()
    var notice: WidgetNotice?
}

struct WidgetRemoteStore: Sendable {
    private struct Credential: Codable, Equatable {
        let id: String
        let key: String
    }

    private let directory: URL
    private let keychain: any SecretBackend
    private let service = KeychainKeyStore.defaultService + ".widget"
    private let account = "selected-tv"
    private var selectionURL: URL { directory.appendingPathComponent("widget-target.json") }
    private var stateURL: URL { directory.appendingPathComponent("widget-remote.json") }

    static func live() -> Self? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "RemoteWidgetAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return Self(directory: container, keychain: SystemKeychain(accessGroup: group))
    }

    init(directory: URL, keychain: any SecretBackend) {
        self.directory = directory
        self.keychain = keychain
    }

    func selection() -> WidgetSelection? {
        read(WidgetSelection.self, from: selectionURL)
    }

    func state(for selection: WidgetSelection) -> WidgetRemoteState {
        if let existing = read(WidgetRemoteState.self, from: stateURL), existing.revision == selection.revision {
            return existing
        }
        return WidgetRemoteState(revision: selection.revision)
    }

    func clientKey(for id: String) -> String? {
        guard let credential = credential(), credential.id == id else { return nil }
        return credential.key
    }

    /// The app's existing store and private Keychain remain authoritative, including for upgrades.
    /// Store the shared key before publishing the selection and bind it to the same TV ID.
    @discardableResult
    func publish(_ device: TVDevice?, key: String?) -> Bool {
        let old = selection()
        guard let device, !device.isDemo, device.id != TVDevice.demo.id, let key, !key.isEmpty else {
            keychain.delete(service: service, account: account)
            return removeSelection()
        }
        let target = WidgetTV(device)
        let newCredential = Credential(id: target.id, key: key)
        let keyChanged = credential() != newCredential
        if keyChanged {
            guard let data = try? JSONEncoder().encode(newCredential),
                  keychain.write(String(decoding: data, as: UTF8.self), service: service, account: account) else {
                keychain.delete(service: service, account: account)
                return removeSelection()
            }
        }
        guard old?.target != target || keyChanged else { return false }
        let revision = old?.target.id == target.id && !keyChanged ? old?.revision ?? UUID() : UUID()
        return write(WidgetSelection(revision: revision, target: target), to: selectionURL)
    }

    @discardableResult
    func update<Result>(for selection: WidgetSelection, _ change: (inout WidgetRemoteState) -> Result) -> Result? {
        withStateLock {
            guard self.selection()?.revision == selection.revision else { return nil }
            var state = state(for: selection)
            let old = state
            let result = change(&state)
            guard state == old || write(state, to: stateURL) else { return nil }
            return result
        } ?? nil
    }

    /// An OS lock covers separate intent processes and is released if the process exits.
    /// Never hold the state lock during network I/O or while waiting for this lock.
    func acquireCommandLock(wait: Duration) async -> Int32? {
        let deadline = ContinuousClock.now + wait
        let descriptor = openLock("widget-command.lock")
        guard descriptor >= 0 else { return nil }
        while !Task.isCancelled {
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return descriptor }
            guard errno == EWOULDBLOCK, ContinuousClock.now < deadline else { break }
            try? await Task.sleep(for: .milliseconds(40))
        }
        close(descriptor)
        return nil
    }

    private func credential() -> Credential? {
        guard let value = keychain.read(service: service, account: account) else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: Data(value.utf8))
    }

    private func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write(_ value: some Encodable, to url: URL) -> Bool {
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func removeSelection() -> Bool {
        do {
            try FileManager.default.removeItem(at: selectionURL)
            return true
        } catch {
            return false
        }
    }

    private func openLock(_ name: String) -> Int32 {
        open(directory.appendingPathComponent(name).path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
    }

    private func withStateLock<Result>(_ body: () -> Result) -> Result? {
        let descriptor = openLock("widget-state.lock")
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        // Limit waiting in the app even if the OS suspends a process holding the lock.
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return nil }
        return body()
    }
}
