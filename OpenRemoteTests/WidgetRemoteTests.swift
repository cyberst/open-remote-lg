import Foundation
import LGKit
import Testing
@testable import OpenRemote

struct WidgetRemoteTests {
    private let livingRoom = TVDevice(id: "living", name: "Living Room", host: "192.168.1.20",
                                      macAddresses: ["A8:23:FE:00:11:22"])
    private let bedroom = TVDevice(id: "bedroom", name: "Bedroom", host: "192.168.1.21")

    @Test @MainActor func projectsExistingPairingAndTracksRenameSwitchAndForget() async throws {
        let fixture = try Fixture()
        let devices = InMemoryDeviceStore(devices: [livingRoom, bedroom])
        let keys = InMemoryKeyStore()
        devices.setLastUsedDeviceID(livingRoom.id)
        keys.setClientKey("legacy-pairing-key", for: livingRoom.id)
        keys.setClientKey("second-key", for: bedroom.id)

        let session = TVSession(store: devices, keys: keys, discovery: TVDiscovery(), widgetStore: fixture.store)
        let original = try #require(fixture.store.selection())
        #expect(original.target.id == livingRoom.id)
        #expect(fixture.store.clientKey(for: livingRoom.id) == "legacy-pairing-key")
        #expect(keys.clientKey(for: livingRoom.id) == "legacy-pairing-key")
        let selectionData = try Data(contentsOf: fixture.directory.appendingPathComponent("widget-target.json"))
        #expect(!String(decoding: selectionData, as: UTF8.self).contains("legacy-pairing-key"))

        session.rename(livingRoom, to: "Lounge")
        #expect(fixture.store.selection()?.target.name == "Lounge")
        #expect(fixture.store.selection()?.revision == original.revision)

        session.remember(bedroom)
        #expect(fixture.store.selection()?.target.id == bedroom.id)
        #expect(fixture.store.clientKey(for: livingRoom.id) == nil)
        #expect(fixture.store.clientKey(for: bedroom.id) == "second-key")

        await session.forget(bedroom)
        #expect(fixture.store.selection()?.target.id == livingRoom.id)
        #expect(fixture.store.selection()?.revision != original.revision)
        #expect(fixture.store.clientKey(for: bedroom.id) == nil)
        session.resetAll()
        #expect(fixture.store.selection() == nil)
        #expect(fixture.store.clientKey(for: livingRoom.id) == nil)
    }

    @Test func wakeProtectionExpiresAndRequiresANewTapToTurnOff() {
        let wake = Date(timeIntervalSinceReferenceDate: 100)
        var power = RemotePowerProtection()
        power.startWake(at: wake)
        #expect(power.isWaking(at: wake + 20))
        #expect(!power.isWaking(at: wake + 30))
        #expect(power.requestOff(at: wake + 25) == .confirm)
        #expect(power.requestOff(at: wake + 29) == .confirm) // the original confirmation expired
        #expect(power.requestOff(at: wake + 30) == .send)
        #expect(power.requestOff(at: wake + 31) == .wait)
        #expect(!power.isTurningOff(at: wake + 34))
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func staleWidgetCannotSendToANewTVAndQuickTapsAreSerialized() async throws {
        let fixture = try Fixture()
        let mock = MockTV(device: bedroom)
        let commands = WidgetRemoteCommands(store: fixture.store, makeClient: { _, _ in mock })
        fixture.store.publish(livingRoom, key: "first")
        let stale = try #require(fixture.store.selection())
        fixture.store.publish(bedroom, key: "second")
        let current = try #require(fixture.store.selection())

        await commands.press(.volumeUp, revision: stale.revision)
        #expect(mock.log.isEmpty)
        async let home: Void = commands.press(.home, revision: current.revision)
        async let volume: Void = commands.press(.volumeUp, revision: current.revision)
        _ = await (home, volume)
        #expect(mock.log.count == 6)
        #expect(mock.log.first == "connect")
        #expect(mock.log[2...3] == ["disconnect", "connect"])
        #expect(mock.log.contains("press HOME"))
        #expect(mock.log.contains("press VOLUMEUP"))
    }

    @Test func powerSendsWakeOnceAndConfirmsBeforeSendingOffAfterReconnect() async throws {
        let fixture = try Fixture()
        let mock = MockTV(device: livingRoom)
        let network = WakeNetwork()
        let commands = WidgetRemoteCommands(store: fixture.store, makeClient: { _, _ in mock },
                                            isReachable: { _ in await network.isReachable },
                                            wake: { _ in await network.sendWake() })
        fixture.store.publish(livingRoom, key: "paired")
        let selection = try #require(fixture.store.selection())

        await commands.press(.power, revision: selection.revision)
        #expect(fixture.store.state(for: selection).notice?.feedback == .wakeSent)
        await commands.press(.power, revision: selection.revision)
        #expect(await network.wakeCount == 1)
        #expect(mock.log.isEmpty)
        #expect(fixture.store.state(for: selection).notice?.feedback == .waking)

        await network.setReachable()
        await commands.press(.power, revision: selection.revision)
        #expect(fixture.store.state(for: selection).notice?.feedback == .confirmOff)
        #expect(!mock.log.contains("powerOff"))
        await commands.press(.power, revision: selection.revision)
        await commands.press(.power, revision: selection.revision)
        #expect(fixture.store.state(for: selection).notice?.feedback == .offSent)
        #expect(mock.log.filter { $0 == "powerOff" }.count == 1)
    }

    @Test func showsRecoveryWhenWakeInformationIsMissing() async throws {
        let fixture = try Fixture()
        let network = WakeNetwork()
        let commands = WidgetRemoteCommands(store: fixture.store, isReachable: { _ in false },
                                            wake: { _ in await network.sendWake() })
        fixture.store.publish(bedroom, key: "paired")
        let selection = try #require(fixture.store.selection())

        await commands.press(.power, revision: selection.revision)
        #expect(await network.wakeCount == 0)
        #expect(fixture.store.state(for: selection).notice?.feedback == .missingWakeInfo)
    }
    #endif

    private final class Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store: WidgetRemoteStore

        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            store = WidgetRemoteStore(directory: directory, keychain: TestKeychain())
        }

        deinit { try? FileManager.default.removeItem(at: directory) }
    }

    private final class TestKeychain: SecretBackend, @unchecked Sendable {
        private let lock = NSLock()
        private var value: String?

        func read(service: String, account: String) -> String? { lock.withLock { value } }
        func write(_ value: String, service: String, account: String) -> Bool {
            lock.withLock { self.value = value }
            return true
        }
        func delete(service: String, account: String) { lock.withLock { value = nil } }
    }

    private actor WakeNetwork {
        private(set) var isReachable = false
        private(set) var wakeCount = 0

        func setReachable() { isReachable = true }
        func sendWake() -> Bool {
            wakeCount += 1
            return true
        }
    }
}
