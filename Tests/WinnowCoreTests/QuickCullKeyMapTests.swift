import XCTest
@testable import WinnowCore

/// The key table is the part of the cull view a user notices first, so it is
/// asserted here rather than only by hand.
final class QuickCullKeyMapTests: XCTestCase {
    private func command(_ keyCode: UInt16, _ characters: String? = nil, command: Bool = false) -> QuickCullCommand? {
        QuickCullKeyMap.command(for: .init(keyCode: keyCode, characters: characters, hasCommand: command))
    }

    func testArrowsMoveBothWays() {
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.left), .previous)
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.right), .next)
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.up), .previous)
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.down), .next)
    }

    func testDeleteKeysMarkTheCurrentPhoto() {
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.delete), .markAndAdvance, "⌫")
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.forwardDelete), .markAndAdvance, "⌦")
        XCTAssertEqual(command(0, "d"), .markAndAdvance)
        XCTAssertEqual(command(0, "D"), .markAndAdvance, "shift+d")
    }

    func testUndoKeys() {
        XCTAssertEqual(command(0, "z"), .undo)
        XCTAssertEqual(command(0, "u"), .undo)
        XCTAssertNil(command(0, "z", command: true), "⌘Z is the menu item, not this table")
    }

    func testSpaceAdvancesAndReturnApplies() {
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.space), .next)
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.returnKey), .apply)
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.enter), .apply)
    }

    func testEscapeClosesAndQuestionMarkShowsHelp() {
        XCTAssertEqual(command(QuickCullKeyMap.KeyCode.escape), .close)
        XCTAssertEqual(command(0, "?"), .help)
        XCTAssertEqual(command(0, "/"), .help)
    }

    func testSingleMarkAndInfoToggles() {
        XCTAssertEqual(command(0, "s"), .toggleMark)
        XCTAssertEqual(command(0, "f"), .toggleFit)
        XCTAssertEqual(command(0, "i"), .toggleInfo)
        XCTAssertEqual(command(0, "r"), .restart)
        XCTAssertEqual(command(0, "n"), .next)
        XCTAssertEqual(command(0, "p"), .previous)
    }

    func testUnrelatedKeysPassThrough() {
        XCTAssertNil(command(QuickCullKeyMap.KeyCode.tab))
        XCTAssertNil(command(0, "q"))
        XCTAssertNil(command(0, nil))
        XCTAssertNil(command(0, " ", command: true), "⌘Space is Spotlight")
    }

    /// Some input sources deliver arrows and ⌫ as AppKit function-key characters
    /// with key code 0 (remote control, synthetic input). Those must not leak
    /// through to the sidebar.
    func testFunctionKeyCharactersWorkWithoutAKeyCode() {
        XCTAssertEqual(command(0, "\u{F702}"), .previous)   // ← = 0xF702
        XCTAssertEqual(command(0, "\u{F703}"), .next)       // → = 0xF703
        XCTAssertEqual(command(0, "\u{F700}"), .previous)   // ↑
        XCTAssertEqual(command(0, "\u{F701}"), .next)       // ↓
        XCTAssertEqual(command(0, "\u{7F}"), .markAndAdvance)  // ⌫
        XCTAssertEqual(command(0, "\u{F728}"), .markAndAdvance)  // ⌦
        XCTAssertEqual(command(0, "\r"), .apply)
        XCTAssertEqual(command(0, "\u{1B}"), .close)
    }

    func testEveryCommandIsReachable() {
        let reachable = Set([
            command(QuickCullKeyMap.KeyCode.left),
            command(QuickCullKeyMap.KeyCode.right),
            command(QuickCullKeyMap.KeyCode.delete),
            command(0, "s"),
            command(0, "z"),
            command(QuickCullKeyMap.KeyCode.returnKey),
            command(0, "f"),
            command(0, "i"),
            command(0, "r"),
            command(0, "?"),
            command(QuickCullKeyMap.KeyCode.escape),
        ].compactMap { $0 })
        XCTAssertEqual(reachable, Set(QuickCullCommand.allCases))
    }
}
