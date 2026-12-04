import Foundation

/// Sequential, keyboard-driven culling of one collection: a fixed order of
/// assets, a cursor, the set marked for deletion, and an undo stack.
///
/// Pure state — nothing here talks to PhotoKit and nothing here deletes.
/// The app mirrors `marked` into the pending-deletion bin (see
/// `AppModel.updateBin`), so a cull session survives relaunch and commits
/// through exactly the same batch path as group review.
///
/// Keys map onto this directly: ← → move the cursor, ⌫ marks the current
/// asset and advances, Z undoes the last mark/unmark.
public struct QuickCullSession: Sendable, Equatable {
    /// Display order, already sorted by the caller (newest-first by default).
    public private(set) var ids: [AssetID]
    /// Index into `ids`. Equals `ids.count` once the user has marked/advanced
    /// past the last asset, which is how "finished" is represented.
    public private(set) var cursor: Int = 0
    /// Assets the user decided to delete, in this session and in previous ones.
    public private(set) var marked: Set<AssetID> = []

    private var index: [AssetID: Int] = [:]
    private var history: [Change] = []

    /// One undoable step.
    public enum Change: Sendable, Equatable {
        case marked(AssetID)
        case unmarked(AssetID)
    }

    public init(ids: [AssetID], marked: Set<AssetID> = [], cursorID: AssetID? = nil) {
        self.ids = ids
        self.marked = marked.intersection(ids)
        self.index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        if let cursorID, let position = index[cursorID] { cursor = position }
    }

    // MARK: - Position

    public var count: Int { ids.count }
    public var isEmpty: Bool { ids.isEmpty }
    /// 1-based position for the HUD; clamps to the last asset once finished.
    public var position: Int { ids.isEmpty ? 0 : min(cursor, ids.count - 1) + 1 }
    public var currentID: AssetID? { ids.indices.contains(cursor) ? ids[cursor] : nil }
    public var currentIndex: Int? { ids.indices.contains(cursor) ? cursor : nil }
    /// True once the cursor has moved past the last asset.
    public var isFinished: Bool { !ids.isEmpty && cursor >= ids.count }
    public var markedCount: Int { marked.count }
    public var canUndo: Bool { !history.isEmpty }

    /// Assets not yet marked, from the cursor on (how much cleaning is left).
    public var remainingCount: Int {
        guard !isFinished else { return ids.filter { !marked.contains($0) }.count }
        return ids[cursor...].reduce(0) { $0 + (marked.contains($1) ? 0 : 1) }
    }

    public func isMarked(_ id: AssetID) -> Bool { marked.contains(id) }

    // MARK: - Navigation (not undoable)

    /// Moves the cursor by `delta`, clamped to `0...ids.count`.
    public mutating func move(by delta: Int) {
        guard !ids.isEmpty else { return }
        cursor = max(0, min(cursor + delta, ids.count))
    }

    public mutating func next() { move(by: 1) }
    public mutating func previous() { move(by: -1) }

    public mutating func goTo(index position: Int) {
        guard !ids.isEmpty else { return }
        cursor = max(0, min(position, ids.count))
    }

    public mutating func goTo(id: AssetID) {
        if let position = index[id] { cursor = position }
    }

    public mutating func restart() { cursor = 0 }

    // MARK: - Marking (undoable)

    /// Marks the current asset for deletion and advances to the next one.
    /// At the last asset the cursor moves past the end (finished).
    @discardableResult
    public mutating func markCurrent() -> AssetID? {
        guard let id = currentID else { return nil }
        setMarked(id, true)
        cursor += 1
        return id
    }

    /// Toggles the current asset without moving the cursor.
    @discardableResult
    public mutating func toggleCurrent() -> AssetID? {
        guard let id = currentID else { return nil }
        setMarked(id, !marked.contains(id))
        return id
    }

    public mutating func mark(_ id: AssetID) { setMarked(id, true) }
    public mutating func unmark(_ id: AssetID) { setMarked(id, false) }

    private mutating func setMarked(_ id: AssetID, _ value: Bool) {
        guard index[id] != nil else { return }
        if value {
            guard marked.insert(id).inserted else { return }
            history.append(.marked(id))
        } else {
            guard marked.remove(id) != nil else { return }
            history.append(.unmarked(id))
        }
    }

    /// Reverses the last mark or unmark and returns the asset it touched, so the
    /// caller can move the user back to it (undoing a delete should show the photo).
    @discardableResult
    public mutating func undo() -> AssetID? {
        guard let change = history.popLast() else { return nil }
        switch change {
        case let .marked(id):
            marked.remove(id)
            goTo(id: id)
            return id
        case let .unmarked(id):
            marked.insert(id)
            goTo(id: id)
            return id
        }
    }

    /// After a successful commit: those assets now live in Photos › Recently
    /// Deleted, so they leave the order entirely and the user continues on the
    /// next photo. History is dropped because it would point at assets that are
    /// gone from the library.
    public mutating func drop(_ removed: Set<AssetID>) {
        guard !removed.isEmpty else { return }
        let anchor = currentID
        ids.removeAll { removed.contains($0) }
        index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        marked.subtract(removed)
        history.removeAll()
        if let anchor, let position = index[anchor] {
            cursor = position
        } else {
            goTo(index: min(cursor, ids.count))
        }
    }

    /// Rewrites the order (e.g. the user flipped newest/oldest) while keeping the
    /// same asset under the cursor.
    public mutating func reorder(_ newIDs: [AssetID]) {
        let anchor = currentID
        ids = newIDs
        index = Dictionary(newIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        marked = marked.intersection(newIDs)
        if let anchor, let position = index[anchor] { cursor = position } else { goTo(index: min(cursor, newIDs.count)) }
    }
}
