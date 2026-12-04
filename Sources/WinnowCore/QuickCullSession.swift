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
    /// The photo the cursor just left — i.e. the one a ⌫ press deleted.
    public var previousID: AssetID? { ids.indices.contains(cursor - 1) ? ids[cursor - 1] : nil }
    public func position(of id: AssetID) -> Int? { index[id] }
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

    /// Reverses the last mark or unmark. The cursor does not move: undoing must
    /// not yank the user away from the photo they are looking at.
    @discardableResult
    public mutating func undo() -> AssetID? {
        guard let change = history.popLast() else { return nil }
        switch change {
        case let .marked(id):
            marked.remove(id)
            return id
        case let .unmarked(id):
            marked.insert(id)
            return id
        }
    }

    /// What `undoDeletion()` just took back.
    public struct UndoOutcome: Sendable, Equatable {
        public enum Kind: String, Sendable {
            /// The photo on screen was marked — undo applies to it.
            case currentPhoto
            /// The photo just before the cursor was marked — the ⌫ the user just pressed.
            case previousPhoto
            /// Something marked earlier in this session; the cursor stays put.
            case earlierPhoto
        }

        public let id: AssetID
        public let index: Int
        public let kind: Kind
        /// True when the cursor moved (only for `previousPhoto`).
        public let moved: Bool
    }

    /// "Undo the delete" with a predictable target, in this order:
    ///
    /// 1. the photo on screen, when it is marked (red) — always what you see;
    /// 2. the photo just before the cursor — the ⌫ you pressed a keystroke ago,
    ///    with the cursor stepping back onto it so you can see it come back;
    /// 3. the most recent still-effective mark from earlier in the session,
    ///    without moving — long sessions must not teleport you somewhere random.
    @discardableResult
    public mutating func undoDeletion() -> UndoOutcome? {
        if let current = currentID, marked.contains(current) {
            setMarked(current, false)
            return UndoOutcome(id: current, index: cursor, kind: .currentPhoto, moved: false)
        }
        if let previous = previousID, marked.contains(previous), let position = index[previous] {
            setMarked(previous, false)
            cursor = position
            return UndoOutcome(id: previous, index: position, kind: .previousPhoto, moved: true)
        }
        // Walk back to the newest mark that is still in effect.
        guard let hit = history.lastIndex(where: { change in
            if case let .marked(id) = change { return marked.contains(id) }
            return false
        }), case let .marked(id) = history[hit], let position = index[id] else { return nil }
        history.remove(at: hit)
        marked.remove(id)
        return UndoOutcome(id: id, index: position, kind: .earlierPhoto, moved: false)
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
        // Only the steps that touch committed photos become invalid; other
        // pending marks in this session stay undoable.
        history.removeAll { change in
            switch change {
            case let .marked(id), let .unmarked(id): return removed.contains(id)
            }
        }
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
