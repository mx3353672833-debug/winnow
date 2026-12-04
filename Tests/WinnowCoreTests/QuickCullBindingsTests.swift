import XCTest
@testable import WinnowCore

final class QuickCullBindingsTests: XCTestCase {
    private func command(_ keyCode: UInt16, _ characters: String? = nil, command: Bool = false,
                         _ bindings: QuickCullBindings = .default) -> QuickCullCommand? {
        QuickCullKeyMap.command(for: .init(keyCode: keyCode, characters: characters, hasCommand: command),
                                using: bindings)
    }

    func testDefaultsMatchTheDocumentedKeys() {
        let b = QuickCullBindings.default
        XCTAssertEqual(b.primary(for: .previous)?.label, "←")
        XCTAssertEqual(b.primary(for: .next)?.label, "→")
        XCTAssertEqual(b.primary(for: .markAndAdvance)?.label, "⌫")
        XCTAssertEqual(b.primary(for: .undo)?.label, "Z")
        XCTAssertEqual(b.primary(for: .apply)?.label, "↩")
        XCTAssertEqual(b.primary(for: .close)?.label, "Esc")
        XCTAssertTrue(b.ambiguities.isEmpty, "shipped bindings must not collide")
    }

    func testRebindingAddsANewPrimaryAndKeepsTheOldKeyAsAlias() {
        var b = QuickCullBindings.default
        b.bind(.character("b"), to: .undo)
        XCTAssertEqual(b.primary(for: .undo)?.label, "B")
        XCTAssertEqual(command(0, "b", b), .undo)
        XCTAssertEqual(command(0, "z", b), .undo, "the previous key keeps working as an alias")
        XCTAssertEqual(b.keys(for: .undo).first, .character("b"), "the new key is the primary")
        XCTAssertTrue(b.ambiguities.isEmpty)
    }

    func testBindingAKeyTakesItAwayFromWhoeverHadIt() {
        var b = QuickCullBindings.default
        b.bind(.character("z"), to: .next)
        XCTAssertEqual(command(0, "z", b), .next)
        XCTAssertNotEqual(command(0, "z", b), .undo, "a key means exactly one thing")
        XCTAssertFalse(b.keys(for: .undo).contains(.character("z")))
    }

    func testRebindingTakesTheKeyFromAnotherCommand() {
        var b = QuickCullBindings.default
        // "d" currently means mark-and-advance; give it to undo.
        b.bind(.character("d"), to: .undo)
        XCTAssertEqual(command(0, "d", b), .undo)
        XCTAssertEqual(b.primary(for: .undo)?.label, "D")
        XCTAssertFalse(b.keys(for: .markAndAdvance).contains(.character("d")))
        XCTAssertTrue(b.ambiguities.isEmpty, "a key belongs to one command only")
    }

    func testRebindingHardwareKeysWorks() {
        var b = QuickCullBindings.default
        b.bind(.character("j"), to: .next)
        b.bind(.character("k"), to: .previous)
        XCTAssertEqual(command(0, "j", b), .next)
        XCTAssertEqual(command(0, "k", b), .previous)
        XCTAssertEqual(command(0, "\u{F703}", b), .next, "→ stays an alias of next")
    }

    func testCommandModifiersAreNeverSwallowed() {
        let b = QuickCullBindings.default
        XCTAssertNil(command(0, "z", command: true, b), "⌘Z belongs to the menu")
        XCTAssertNil(command(QuickCullKeyMap.KeyCode.returnKey, nil, command: true, b))
    }

    func testResetRestoresOneCommandAndResetAllRestoresEverything() {
        var b = QuickCullBindings.default
        b.bind(.character("b"), to: .undo)
        b.reset(.undo)
        XCTAssertEqual(b, .default)

        b.bind(.character("b"), to: .undo)
        b.bind(.code(QuickCullKeyMap.KeyCode.space), to: .apply)
        b.resetAll()
        XCTAssertEqual(b, .default)
    }

    func testBindingSurvivesEncodeDecode() throws {
        var b = QuickCullBindings.default
        b.bind(.character("b"), to: .undo)
        let data = try JSONEncoder().encode(b)
        let decoded = try JSONDecoder().decode(QuickCullBindings.self, from: data)
        XCTAssertEqual(decoded, b)
    }

    func testDecodingToleratesMissingOrUnknownCommands() throws {
        let json = #"{"keys":{"undo":[{"kind":"character","code":0,"character":"b"}],"madeUp":[{"kind":"character","code":0,"character":"q"}]}}"#
        let decoded = try JSONDecoder().decode(QuickCullBindings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.primary(for: .undo)?.label, "B")
        XCTAssertEqual(decoded.primary(for: .next)?.label, "→", "untouched commands keep their defaults")
    }

    func testStoreRoundTrip() {
        let defaults = UserDefaults(suiteName: "quickcull.tests")!
        defaults.removePersistentDomain(forName: "quickcull.tests")
        var b = QuickCullBindings.default
        b.bind(.character("b"), to: .undo)
        QuickCullBindingsStore.save(b, to: defaults)
        XCTAssertEqual(QuickCullBindingsStore.load(from: defaults), b)

        QuickCullBindingsStore.clear(from: defaults)
        XCTAssertEqual(QuickCullBindingsStore.load(from: defaults), .default)
    }

    func testSummaryShowsPrimaryThenOneAlias() {
        let b = QuickCullBindings.default
        XCTAssertEqual(b.summary(for: .next), "→ / ↓")
        XCTAssertEqual(b.summary(for: .undo), "Z / U")
    }
}
