import Testing
import LGKit
@testable import OpenRemote

@MainActor
struct KeyboardSyncTests {
    #if DEBUG && targetEnvironment(simulator)
    @Test func youTubeSearchOnlyRunsOnSend() async {
        let session = TVSession.preview(connected: false)
        await session.connect(to: .demo)
        guard let tv = session.tv as? MockTV else {
            Issue.record("Expected simulator demo TV")
            return
        }
        let sync = KeyboardSync()
        sync.session = session
        sync.foregroundChanged(to: "youtube.leanback.v4")
        #expect(sync.searchesYouTube)
        let before = tv.log
        sync.text = "  "
        sync.sendEnter()
        sync.text = "C++ & cats"
        sync.userEdited()
        sync.flush()
        await sync.waitForPendingCommands()
        #expect(tv.log == before)
        sync.sendEnter()
        await sync.waitForPendingCommands()
        #expect(tv.log == before + ["launch youtube.leanback.v4"])
        #expect(tv.lastLaunchParams?["contentTarget"] == "q=C%2B%2B%20%26%20cats")
        #expect(tv.lastLaunchParams?["target"] == "q=C%2B%2B%20%26%20cats")
        sync.foregroundChanged(to: "netflix")
        #expect(sync.text.isEmpty)
        #expect(!sync.searchesYouTube)
    }

    #endif

    @Test func netflixUsesNativeTypingWhenAvailable() {
        let sync = KeyboardSync()
        sync.foregroundChanged(to: "netflix")
        #expect(sync.netflixWithoutField)
        #expect(!sync.searchesYouTube)
        sync.receive(KeyboardState(visible: true, currentText: "cat"))
        #expect(!sync.netflixWithoutField)
        #expect(sync.text == "cat")
    }

    @Test func activeFieldTakesPriority() {
        let sync = KeyboardSync()
        sync.foregroundChanged(to: "youtube.leanback.v4")
        sync.receive(KeyboardState(visible: true, currentText: "existing"))
        #expect(!sync.searchesYouTube)
        #expect(sync.text == "existing")
        sync.receive(KeyboardState(visible: false))
        #expect(sync.searchesYouTube)
        #expect(sync.text.isEmpty)
    }
}
