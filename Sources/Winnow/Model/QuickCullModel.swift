import Foundation
import Observation
import Photos
import WinnowCore

/// Drives one album's sequential clean-up pass (the "快清" view).
///
/// It owns only *positioning*: which photo is on screen, what the user marked,
/// and how to undo. Everything to do with PhotoKit lives in `PhotoLibraryService`,
/// and the marks themselves live in `AppModel`'s pending-deletion bin — the same
/// bin group review uses — so nothing here can delete a photo by itself and a
/// session survives relaunch.
@MainActor
@Observable
final class QuickCullModel {
    let collectionID: String
    private(set) var title: String
    private(set) var session: QuickCullSession?
    private(set) var infos: [AssetID: AssetInfo] = [:]
    private(set) var loading = true
    private(set) var loadError: String?
    /// What the last `applyToPhotos()` did, for the toast under the photo.
    private(set) var lastCommit: String?
    private(set) var applyError: String?
    private(set) var applying = false
    /// `false` = the original is only in iCloud and will be downloaded on demand.
    private(set) var isLocal: [AssetID: Bool] = [:]
    /// Photos waiting in the bin across every album.
    private(set) var binCount = 0
    /// Newest first by default: a camera roll is cleaned from the newest end.
    var newestFirst = true { didSet { if oldValue != newestFirst { flipOrder() } } }
    /// Side length the view renders at; used for the prefetch window.
    private(set) var previewSide: CGFloat = 1200

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var synced: Set<AssetID> = []
    @ObservationIgnored private var cursorTask: Task<Void, Never>?
    @ObservationIgnored private var probeGeneration = 0

    init(collectionID: String, title: String, app: AppModel) {
        self.collectionID = collectionID
        self.title = title
        self.app = app
    }

    var currentID: AssetID? { session?.currentID }
    var isEmpty: Bool { session?.isEmpty ?? true }
    /// Marked photos this album still has queued up (shown next to the apply button).
    var markedCount: Int { session?.marked.count ?? 0 }

    // MARK: - Loading

    /// Reads the album the first time this view appears; later appearances (switching
    /// away and back) keep the cursor and marks where the user left them.
    func loadIfNeeded() async {
        if session == nil {
            await load()
        } else {
            refreshWindow()
        }
    }

    func load() async {
        guard let app else { return }
        loading = true
        defer { loading = false }
        loadError = nil
        let id = collectionID
        let descending = newestFirst
        let fetched = await Task.detached(priority: .userInitiated) {
            PhotoLibraryService.fetchPhotos(in: id, descending: descending)
        }.value
        guard !Task.isCancelled else { return }

        var order: [AssetID] = []
        var table: [AssetID: AssetInfo] = [:]
        order.reserveCapacity(fetched.count)
        table.reserveCapacity(fetched.count)
        for entry in fetched {
            order.append(entry.info.id)
            table[entry.info.id] = entry.info
        }
        infos = table
        if order.isEmpty { loadError = "这个相册里没有照片。" }

        let storedCursor = await app.cache.cullCursor(for: id)
        let restored = QuickCullSession(ids: order, marked: Set(app.bin.items), cursorID: storedCursor)
        session = restored
        synced = restored.marked
        binCount = app.bin.count
        // Drop the prefetch window and availability cache from a previous order.
        isLocal = [:]
        refreshWindow()
    }

    /// Newest/oldest flip without refetching the library.
    private func flipOrder() {
        guard var session else { return }
        session.reorder(session.ids.reversed())
        self.session = session
        isLocal = [:]
        refreshWindow()
    }

    // MARK: - Moving

    func next() { edit { $0.next() } }
    func previous() { edit { $0.previous() } }
    func goTo(index: Int) { edit { $0.goTo(index: index) } }
    func restart() { edit { $0.restart() } }

    /// ⌫ / D: mark the photo for deletion and move on.
    func markCurrentAndAdvance() { edit { $0.markCurrent() } }

    /// Space: toggle without moving.
    func toggleCurrent() { edit { $0.toggleCurrent() } }

    /// What the last "undo the delete" did, for the banner under the photo.
    struct UndoNotice: Equatable {
        let text: String
        /// False when the photo is elsewhere in the album and the cursor stayed.
        let moved: Bool
    }
    private(set) var lastUndo: UndoNotice?
    /// Shown when there is nothing to take back.
    private(set) var undoHint: String?
    @ObservationIgnored private var undoToken = UUID()

    /// Z / ⌘Z. The target is predictable: the photo on screen if it is marked,
    /// otherwise the one you just deleted, otherwise the newest still-pending
    /// delete — and in that last case the cursor stays where it is.
    func undoLastDeletion() {
        guard var session else { return }
        undoHint = nil
        guard let outcome = session.undoDeletion() else {
            lastUndo = nil
            undoHint = "没有可撤回的删除"
            scheduleUndoHintClear()
            return
        }
        self.session = session
        syncBin()
        persistCursor()
        refreshWindow()
        let position = outcome.index + 1
        switch outcome.kind {
        case .currentPhoto:
            lastUndo = UndoNotice(text: "已撤回当前这张的删除", moved: false)
        case .previousPhoto:
            lastUndo = UndoNotice(text: "已撤回第 \(position) 张的删除", moved: true)
        case .earlierPhoto:
            lastUndo = UndoNotice(text: "已撤回第 \(position) 张的删除（按 ← 可回去看）", moved: false)
        }
        scheduleUndoNoticeClear()
    }

    private func scheduleUndoNoticeClear() {
        let token = UUID()
        undoToken = token
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard token == self.undoToken else { return }
            self.lastUndo = nil
        }
    }

    private func scheduleUndoHintClear() {
        let token = UUID()
        undoToken = token
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard token == self.undoToken else { return }
            self.undoHint = nil
        }
    }

    private func edit(_ change: (inout QuickCullSession) -> Void) {
        guard var session else { return }
        change(&session)
        self.session = session
        syncBin()
        persistCursor()
        refreshWindow()
        lastCommit = nil
        applyError = nil
        lastUndo = nil
        undoHint = nil
    }

    // MARK: - Bin (the shared pending-deletion state)

    private func syncBin() {
        guard let app, let session else { return }
        let now = session.marked
        let added = now.subtracting(synced)
        let removed = synced.subtracting(now)
        if !added.isEmpty || !removed.isEmpty {
            app.updateBin(add: Array(added), remove: removed)
        }
        synced = now
        binCount = app.bin.count
    }

    private func persistCursor() {
        guard let session, let app else { return }
        let id = session.currentID
        let collectionID = self.collectionID
        cursorTask?.cancel()
        cursorTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await app.cache.setCullCursor(id, for: collectionID)
        }
    }

    // MARK: - Commit

    /// Sends every pending photo to Photos › Recently Deleted in one batch. macOS
    /// asks once; if the user declines nothing changes and the marks stay.
    func applyToPhotos() async {
        guard let app, let session, !applying, !session.marked.isEmpty else { return }
        applying = true
        applyError = nil
        lastCommit = nil
        let committing = session.marked
        do {
            try await app.commitBin()
            lastCommit = "已把 \(committing.count) 张照片移到「最近删除」，30 天内可在照片 App 里恢复。"
        } catch {
            applyError = "没有删除任何照片：\(error.localizedDescription)"
        }
        applying = false
    }

    /// Called by `AppModel.commitBin()` (from anywhere) once assets really are in
    /// Photos › Recently Deleted: they leave this album's order so the cursor
    /// lands on the next photo.
    func dropCommitted(_ ids: Set<AssetID>) {
        guard var session else { return }
        session.drop(ids)
        self.session = session
        synced = session.marked
        binCount = app?.bin.count ?? 0
        persistCursor()
        refreshWindow()
    }

    /// Restores one photo from the bin (used by the "待删除" strip).
    func unmark(_ id: AssetID) {
        guard var session else { return }
        session.unmark(id)
        self.session = session
        syncBin()
        refreshWindow()
    }

    // MARK: - Preview window

    /// Tells the model what size the view renders at, so prefetching warms the
    /// right resolution.
    func setPreviewSide(_ side: CGFloat) {
        guard abs(side - previewSide) > 1 else { return }
        previewSide = side
        refreshWindow()
    }

    /// Keeps a few photos ahead and behind warm, and probes which ones are
    /// iCloud-only so the HUD can say "从 iCloud 下载".
    private func refreshWindow() {
        guard let session, let app, !session.ids.isEmpty else {
            app?.library.stopPrefetch()
            return
        }
        let lo = max(0, session.cursor - 3)
        let hi = min(session.ids.count, session.cursor + 8)
        guard lo < hi else { return }
        let window = Array(session.ids[lo..<hi])
        app.library.prefetch(window, side: previewSide)
        if let current = session.currentID { app.ensureSizes([current]) }

        probeGeneration += 1
        let generation = probeGeneration
        Task {
            let availability = await Task.detached(priority: .utility) {
                window.map { ($0, PhotoLibraryService.isLocallyAvailable($0)) }
            }.value
            guard generation == self.probeGeneration else { return }
            for (id, local) in availability { self.isLocal[id] = local }
        }
    }

    /// Called when the view goes away.
    func stop() {
        cursorTask?.cancel()
        app?.library.stopPrefetch()
    }
}
