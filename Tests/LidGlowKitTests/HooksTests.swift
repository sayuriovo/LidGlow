import XCTest
@testable import LidGlowKit

final class HooksTests: XCTestCase {
    let path = "/Applications/Lid Glow.app/Contents/MacOS/logoctl"

    func testTriggerParsing() {
        XCTAssertEqual(TriggerAction("pulse 3"), .pulse(3))
        XCTAssertEqual(TriggerAction("pulse"), .pulse(2))
        XCTAssertEqual(TriggerAction("working"), .working)
        XCTAssertNil(TriggerAction("pulse 0"))
        XCTAssertNil(TriggerAction("explode"))
        XCTAssertEqual(TriggerAction(TriggerAction.done.wireString), .done)
    }

    func testAddKeepsUserHooksAndOtherSettings() {
        let userHook: [String: Any] = ["hooks": [["type": "command", "command": "say hello"]]]
        let settings: [String: Any] = ["model": "opus", "hooks": ["Stop": [userHook]]]
        let added = AgentHooks.claude.adding(to: settings, logoctlPath: path)
        XCTAssertEqual(added["model"] as? String, "opus")
        XCTAssertTrue(AgentHooks.isInstalled(in: added))
        let stop = (added["hooks"] as! [String: Any])["Stop"] as! [[String: Any]]
        XCTAssertEqual(stop.count, 2)   // 用户自己的 + 我们的
        // 路径里有空格，要被引号包住
        let cmd = ((stop[1]["hooks"] as! [[String: Any]])[0]["command"] as! String)
        XCTAssertTrue(cmd.hasPrefix("'/Applications/Lid Glow.app/"))
        XCTAssertTrue(cmd.contains("trigger done"))
    }

    func testAddTwiceDoesNotDuplicate() {
        let once = AgentHooks.claude.adding(to: [:], logoctlPath: path)
        let twice = AgentHooks.claude.adding(to: once, logoctlPath: path)
        let stop = (twice["hooks"] as! [String: Any])["Stop"] as! [Any]
        XCTAssertEqual(stop.count, 1)
    }

    func testRemoveRestoresOriginal() {
        let userHook: [String: Any] = ["hooks": [["type": "command", "command": "say hello"]]]
        let settings: [String: Any] = ["model": "opus", "hooks": ["Stop": [userHook]]]
        let removed = AgentHooks.removing(from: AgentHooks.claude.adding(to: settings, logoctlPath: path))
        XCTAssertFalse(AgentHooks.isInstalled(in: removed))
        XCTAssertTrue(NSDictionary(dictionary: removed).isEqual(to: settings))
    }

    func testCodexEventsAndTimeout() {
        let added = AgentHooks.codex.adding(to: [:], logoctlPath: path)
        let hooks = added["hooks"] as! [String: Any]
        XCTAssertEqual(Set(hooks.keys), ["UserPromptSubmit", "PostToolUse", "PermissionRequest", "Stop"])
        let handler = ((hooks["PermissionRequest"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]
        XCTAssertEqual(handler["timeout"] as? Int, 5)
        XCTAssertTrue((handler["command"] as! String).contains("trigger attention"))
    }

    func testRemoveFromEmptyDropsHooksKey() {
        let removed = AgentHooks.removing(from: AgentHooks.claude.adding(to: ["a": 1], logoctlPath: path))
        XCTAssertNil(removed["hooks"])
        XCTAssertEqual(removed["a"] as? Int, 1)
    }
}
