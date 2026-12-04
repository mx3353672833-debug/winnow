import XCTest
@testable import WinnowCore

final class QuickCullSessionTests: XCTestCase {
    private let a = AssetID("a"), b = AssetID("b"), c = AssetID("c"), d = AssetID("d")
    private var ids: [AssetID] { [a, b, c, d] }

    func testStartsAtFirstPhoto() {
        let s = QuickCullSession(ids: ids)
        XCTAssertEqual(s.currentID, a)
        XCTAssertEqual(s.position, 1)
        XCTAssertEqual(s.remainingCount, 4)
        XCTAssertFalse(s.canUndo)
    }

    func testMarkMovesOnAndIsUndoable() {
        var s = QuickCullSession(ids: ids)
        s.markCurrent()
        XCTAssertEqual(s.marked, [a])
        XCTAssertEqual(s.currentID, b, "marking advances to the next photo")
        XCTAssertEqual(s.markedCount, 1)
        XCTAssertTrue(s.canUndo)

        XCTAssertEqual(s.undo(), a, "undo reports the photo it took back")
        XCTAssertEqual(s.currentID, a, "undo jumps back to that photo")
        XCTAssertTrue(s.marked.isEmpty)
        XCTAssertFalse(s.canUndo)
    }

    func testMarkingTheLastPhotoFinishesTheAlbum() {
        var s = QuickCullSession(ids: [a, b])
        s.markCurrent()
        s.markCurrent()
        XCTAssertTrue(s.isFinished)
        XCTAssertNil(s.currentID)
        XCTAssertEqual(s.marked, [a, b])
        XCTAssertEqual(s.position, 2, "position clamps for the HUD")

        s.previous()
        XCTAssertEqual(s.currentID, b, "stepping back from finished works")
    }

    func testNavigationClampsAtBothEnds() {
        var s = QuickCullSession(ids: ids)
        s.previous()
        XCTAssertEqual(s.currentID, a)
        s.goTo(index: 99)
        XCTAssertNil(s.currentID)
        XCTAssertTrue(s.isFinished)
        s.next()
        XCTAssertTrue(s.isFinished, "cannot move past finished")
    }

    func testUndoOfAnUnmarkMarksAgain() {
        var s = QuickCullSession(ids: ids, marked: [c])
        s.goTo(id: c)
        s.unmark(c)
        XCTAssertTrue(s.marked.isEmpty)
        XCTAssertEqual(s.undo(), c)
        XCTAssertEqual(s.marked, [c])
    }

    func testToggleDoesNotMoveTheCursor() {
        var s = QuickCullSession(ids: ids)
        s.toggleCurrent()
        XCTAssertEqual(s.currentID, a)
        XCTAssertEqual(s.marked, [a])
        s.toggleCurrent()
        XCTAssertTrue(s.marked.isEmpty)
    }

    func testRestoresCursorByIDAndDropsForeignMarks() {
        let s = QuickCullSession(ids: ids, marked: [b, AssetID("gone")], cursorID: c)
        XCTAssertEqual(s.currentID, c)
        XCTAssertEqual(s.marked, [b], "marks for photos outside this album are ignored")
    }

    func testUnknownCursorIDFallsBackToStart() {
        let s = QuickCullSession(ids: ids, cursorID: AssetID("gone"))
        XCTAssertEqual(s.currentID, a)
    }

    func testDropAfterCommitAnchorsOnTheCurrentPhoto() {
        var s = QuickCullSession(ids: ids)
        s.goTo(index: 2)                 // c
        s.mark(a); s.mark(d)             // queued elsewhere in the album
        s.drop([a, d])                   // committed to Photos
        XCTAssertEqual(s.ids, [b, c])
        XCTAssertEqual(s.currentID, c, "the photo under the cursor stays on screen")
        XCTAssertTrue(s.marked.isEmpty)
        XCTAssertFalse(s.canUndo, "history would point at deleted assets")
    }

    func testDropOfTheCurrentPhotoLandsOnItsSuccessor() {
        var s = QuickCullSession(ids: ids)
        s.goTo(index: 1)                 // b
        s.mark(b)
        s.drop([b])
        XCTAssertEqual(s.ids, [a, c, d])
        XCTAssertEqual(s.currentID, c)
    }

    func testReorderKeepsTheSamePhotoUnderTheCursor() {
        var s = QuickCullSession(ids: ids, marked: [b])
        s.goTo(index: 2)                 // c
        s.reorder(ids.reversed())        // d, c, b, a
        XCTAssertEqual(s.ids, [d, c, b, a])
        XCTAssertEqual(s.currentID, c)
        XCTAssertEqual(s.marked, [b])
    }

    func testEmptySessionIsSafe() {
        var s = QuickCullSession(ids: [])
        XCTAssertTrue(s.isEmpty)
        XCTAssertNil(s.markCurrent())
        XCTAssertNil(s.undo())
        s.next(); s.previous()
        XCTAssertNil(s.currentID)
        XCTAssertFalse(s.isFinished)
    }

    func testRemainingCountTracksMarkedAhead() {
        var s = QuickCullSession(ids: ids)
        s.mark(d)
        XCTAssertEqual(s.remainingCount, 3)
        s.markCurrent()                   // marks a, now at b
        XCTAssertEqual(s.remainingCount, 2)
    }
}
