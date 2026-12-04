import AppKit
import Photos
import SwiftUI
import WinnowCore

/// Sequential clean-up of one album: one photo on screen, keyboard only.
///
/// ← → move, ⌫ (or D) marks for deletion and moves on, Z (or ⌘Z) takes it back,
/// ↩ sends everything marked to Photos › Recently Deleted, Esc leaves.
/// Photos that live only in iCloud are shown the same way — PhotoKit downloads
/// them on demand — and deleting them removes them from the iCloud library too.
struct QuickCullView: View {
    @Environment(AppModel.self) private var app
    let collection: LibraryCollection
    let close: () -> Void

    @State private var showHelp = false
    @State private var showInfo = true
    @State private var fit = true
    @State private var monitor: Any?
    @State private var bindings = QuickCullBindingsStore.load()
    @State private var showKeySettings = false

    var body: some View {
        let model = app.cull(for: collection)
        VStack(spacing: 0) {
            header(model)
            Divider()
            body(model)
            Divider()
            footer(model)
        }
        .onAppear {
            app.activeCull = model
            app.library.stopPrefetch()
            installKeyMonitor(model)
        }
        .onDisappear {
            removeKeyMonitor()
            if app.activeCull === model { app.activeCull = nil }
            model.stop()
        }
        .task { await model.loadIfNeeded() }
        .sheet(isPresented: $showHelp) {
            CullShortcutsSheet(bindings: $bindings, openSettings: {
                // Let the help sheet finish dismissing before presenting the next one.
                showHelp = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    showKeySettings = true
                }
            })
        }
        .sheet(isPresented: $showKeySettings) {
            CullKeySettingsSheet(bindings: $bindings)
        }
    }

    // MARK: - Header

    private func header(_ model: QuickCullModel) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button(action: close) { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .help("返回相册 (Esc)")
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title).font(.headline).lineLimit(1)
                    Text(subtitle(model)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .fixedSize()
                Spacer(minLength: 8)
                Button {
                    model.newestFirst.toggle()
                } label: {
                    Label(model.newestFirst ? "新 → 旧" : "旧 → 新", systemImage: "arrow.up.arrow.down")
                }
                .help("切换顺序（保持当前这一张）")
                Button {
                    showInfo.toggle()
                } label: {
                    Image(systemName: showInfo ? "info.circle.fill" : "info.circle")
                }
                .help("显示 / 隐藏照片信息 (I)")
                Button { showKeySettings = true } label: { Image(systemName: "keyboard.badge.ellipsis") }
                    .help("自定义键位")
                Button { showHelp = true } label: { Image(systemName: "questionmark.circle") }
                    .help("快捷键说明 (\(bindings.summary(for: .help)))")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)

            ProgressView(value: progressValue(model), total: progressTotal(model))
                .progressViewStyle(.linear)
                .tint(.accentColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func subtitle(_ model: QuickCullModel) -> String {
        guard let session = model.session, !session.isEmpty else { return "没有可清理的照片" }
        if session.isFinished { return "已看完 · \(session.count) 张" }
        return "第 \(session.position) / \(session.count) 张 · 待删除 \(session.markedCount) · 未看 \(session.remainingCount)"
    }

    private func progressValue(_ model: QuickCullModel) -> Double {
        guard let session = model.session, !session.isEmpty else { return 0 }
        return Double(min(session.cursor, session.count))
    }

    private func progressTotal(_ model: QuickCullModel) -> Double {
        Double(max(model.session?.count ?? 1, 1))
    }

    // MARK: - Photo

    @ViewBuilder
    private func body(_ model: QuickCullModel) -> some View {
        ZStack {
            Color.black
            if model.loading {
                ProgressView("正在读取相册…").tint(.white).foregroundStyle(.white)
            } else if let error = model.loadError {
                ContentUnavailableView {
                    Label("无法读取这个相册", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                }
            } else if model.session?.isFinished == true {
                finished(model)
            } else if let id = model.currentID {
                photo(model, id: id)
            } else {
                ContentUnavailableView("没有照片", systemImage: "photo")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func photo(_ model: QuickCullModel, id: AssetID) -> some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height)
            let marked = model.session?.isMarked(id) ?? false
            ZStack {
                CullImageView(id: id, side: side, fit: fit)
                    .id("image-\(id.rawValue)")
                if marked {
                    Color.red.opacity(0.10).allowsHitTesting(false)
                    RoundedRectangle(cornerRadius: 0)
                        .strokeBorder(Color.red, lineWidth: 6)
                        .allowsHitTesting(false)
                }
                if showInfo {
                    details(model, id: id, marked: marked)
                }
            }
            .task(id: side) { model.setPreviewSide(side) }
        }
    }

    private func details(_ model: QuickCullModel, id: AssetID, marked: Bool) -> some View {
        VStack {
            HStack(alignment: .top) {
                if marked {
                    Label("将删除 · Z 撤回", systemImage: "trash.fill")
                        .font(.callout.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.red, in: .capsule)
                        .foregroundStyle(.white)
                }
                Spacer()
                if model.isLocal[id] == false {
                    Label("iCloud", systemImage: "icloud.and.arrow.down")
                        .font(.callout)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: .capsule)
                        .foregroundStyle(.white)
                        .help("原图不在本机，显示时自动从 iCloud 下载；删除同样会同步到 iCloud")
                }
            }
            Spacer()
            HStack {
                if let info = model.infos[id] {
                    HStack(spacing: 10) {
                        Text(info.creationDate.formatted(date: .abbreviated, time: .shortened))
                        Text("\(info.pixelWidth)×\(info.pixelHeight)")
                        if let size = app.fileSizes[id], size > 0 {
                            Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        }
                        if info.isFavorite { Image(systemName: "heart.fill").foregroundStyle(.red) }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: .capsule)
                    .foregroundStyle(.white)
                }
                Spacer()
                if model.applying {
                    Label("正在发送…", systemImage: "arrow.up.circle")
                        .font(.caption).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: .capsule).foregroundStyle(.white)
                }
            }
        }
        .padding(12)
    }

    private func finished(_ model: QuickCullModel) -> some View {
        ContentUnavailableView {
            Label("这个相册看完了", systemImage: "checkmark.seal.fill")
        } description: {
            Text("共 \(model.session?.count ?? 0) 张，标记了 \(model.markedCount) 张待删除。发送后它们会进「最近删除」，30 天内可以恢复。")
        } actions: {
            Button {
                Task { await model.applyToPhotos() }
            } label: {
                Label("移到「最近删除」", systemImage: "trash")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.markedCount == 0 || model.applying)
            Button("从头再看一遍") { model.restart() }
            Button("返回相册", action: close)
        }
    }

    // MARK: - Footer

    private func footer(_ model: QuickCullModel) -> some View {
        VStack(spacing: 6) {
            if let undo = model.lastUndo {
                Label(undo.text, systemImage: "arrow.uturn.backward.circle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .transition(.opacity)
            }
            if let hint = model.undoHint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            if let note = model.lastCommit {
                Text(note).font(.caption).foregroundStyle(.green)
            }
            if let error = model.applyError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack(spacing: 8) {
                Button { model.previous() } label: { Label("上一张", systemImage: "chevron.left") }
                    .help("←")
                Button { model.next() } label: { Label("下一张", systemImage: "chevron.right") }
                    .help("→")
                Button { model.markCurrentAndAdvance() } label: { Label("删除", systemImage: "trash") }
                    .tint(.red)
                    .help("⌫ 或 D：标记删除并跳到下一张")
                Button { model.undoLastDeletion() } label: { Label("撤回删除", systemImage: "arrow.uturn.backward") }
                    .disabled(!(model.session?.canUndo ?? false))
                    .help("Z 或 ⌘Z：撤回上一张的删除")
                Divider().frame(height: 16)
                Button {
                    fit.toggle()
                } label: {
                    Label(fit ? "适应" : "填充", systemImage: fit ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .help("F：适应窗口 / 填满窗口")

                Spacer(minLength: 8)

                Text("待删除 \(app.bin.count) 张")
                    .font(.callout).monospacedDigit()
                    .foregroundStyle(app.bin.count > 0 ? .red : .secondary)
                Button {
                    Task { await model.applyToPhotos() }
                } label: {
                    Label("移到「最近删除」", systemImage: "trash.slash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(app.bin.isEmpty || model.applying)
                .help("↩：把待删除的照片一次性送进照片 App 的「最近删除」")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 12) {
                ForEach(hints, id: \.self) { Text($0) }
                Spacer(minLength: 0)
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var hints: [String] {
        [
            "\(bindings.summary(for: .previous)) / \(bindings.summary(for: .next)) 上一张 / 下一张",
            "\(bindings.summary(for: .markAndAdvance)) 删除",
            "\(bindings.summary(for: .undo)) 撤回删除",
            "\(bindings.summary(for: .apply)) 发送到最近删除",
            "\(bindings.summary(for: .help)) 全部快捷键",
        ]
    }

    // MARK: - Keyboard

    /// A local monitor instead of `.onKeyPress` on purpose: keys keep working
    /// after the user clicks a button, and they do nothing while a sheet or a
    /// system alert (Photos' own delete confirmation) owns the keyboard.
    private func installKeyMonitor(_ model: QuickCullModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                handle(event, model) ? nil : event
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns true when the press was consumed.
    private func handle(_ event: NSEvent, _ model: QuickCullModel) -> Bool {
        if NSApp.modalWindow != nil || NSApp.keyWindow?.isSheet == true { return false }
        let input = QuickCullKeyMap.Input(keyCode: event.keyCode,
                                          characters: event.charactersIgnoringModifiers,
                                          hasCommand: event.modifierFlags.contains(.command))
        guard let command = QuickCullKeyMap.command(for: input, using: bindings) else { return false }
        switch command {
        case .previous: model.previous()
        case .next: model.next()
        case .markAndAdvance: model.markCurrentAndAdvance()
        case .toggleMark: model.toggleCurrent()
        case .undo: model.undoLastDeletion()
        case .apply: Task { await model.applyToPhotos() }
        case .toggleFit: fit.toggle()
        case .toggleInfo: showInfo.toggle()
        case .restart: model.restart()
        case .help: showHelp = true
        case .close:
            if showHelp { showHelp = false } else { close() }
        }
        return true
    }
}

// MARK: - Image

/// One photo at (roughly) the size of the pane, downloading from iCloud when
/// the original isn't on this Mac and reporting that download's progress.
private struct CullImageView: View {
    @Environment(AppModel.self) private var app
    let id: AssetID
    let side: CGFloat
    var fit = true

    @State private var image: NSImage?
    @State private var progress: Double?
    /// Keeps the previous frame on screen while the next one decodes, so ←/→
    /// doesn't flash black between photos.
    @State private var lastImage: NSImage?

    private struct Key: Hashable { let id: AssetID; let side: CGFloat }

    var body: some View {
        ZStack {
            Color.black
            if let shown = image ?? lastImage {
                Image(nsImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: fit ? .fit : .fill)
                    .clipped()
            } else if progress == nil {
                ProgressView().controlSize(.large).tint(.white)
            }
            if let progress, progress < 0.999 {
                VStack(spacing: 8) {
                    ProgressView(value: progress).frame(width: 200)
                    Text("正在从 iCloud 下载 \(Int(progress * 100))%")
                        .font(.caption).monospacedDigit()
                }
                .padding(14)
                .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
        .task(id: Key(id: id, side: side)) {
            if let image { lastImage = image }
            image = nil
            progress = nil
            let library = app.library
            var request: PHImageRequestID?
            await withTaskCancellationHandler {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    var resumed = false
                    request = library.requestPreview(id, maxSide: side, progress: { value in
                        progress = value
                    }, handler: { loaded in
                        image = loaded
                        if !resumed { resumed = true; done.resume() }
                    })
                    if request == nil { resumed = true; done.resume() }
                }
            } onCancel: {
                if let request { Task { @MainActor in library.cancel(request) } }
            }
        }
    }
}

// MARK: - Help

private struct CullShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var bindings: QuickCullBindings
    var openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("快清 · 键盘操作").font(.title2.bold())
                Spacer()
                Button("自定义键位…", action: openSettings)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(QuickCullCommand.allCases, id: \.self) { command in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(bindings.summary(for: command))
                                .font(.body.monospaced()).bold()
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.quaternary, in: .rect(cornerRadius: 4))
                                .frame(width: 120, alignment: .leading)
                            Text(detail(command))
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 320)
            Text("删除先进入「待删除」，只有按「发送到最近删除」才会真正写进照片 App；照片 App 里还有 30 天的「最近删除」可以恢复。iCloud 里的照片会按需下载后显示，删除同样会同步到 iCloud。")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("好") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
        .onExitCommand { dismiss() }
    }

    private func detail(_ command: QuickCullCommand) -> String {
        switch command {
        case .undo:
            "先撤屏幕这张；否则撤刚删的那张并退回去；更早的只撤标记、画面不动"
        case .markAndAdvance:
            "标记后自动前进到下一张"
        case .toggleMark:
            "不跳转，适合回过头改主意"
        default:
            command.title
        }
    }
}

/// The settings screen: every action with the key that triggers it, rebindable
/// by pressing the key you want.
private struct CullKeySettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var bindings: QuickCullBindings
    @State private var capturing: QuickCullCommand?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("自定义键位").font(.title2.bold())
                Spacer()
                Button("全部恢复默认") {
                    bindings.resetAll()
                    save()
                }
            }
            Text("点一下右边的键，然后按下你想换成的键；Esc 取消这次修改。同一个键只属于一个动作，绑到新动作时会从别处移走；原来的键保留成别名（右边灰字），仍然有效。")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(QuickCullCommand.allCases, id: \.self) { command in
                        row(command)
                        Divider()
                    }
                }
            }
            if !bindings.ambiguities.isEmpty {
                Text("重复绑定：" + bindings.ambiguities
                    .map { "\($0.key.label) → \($0.commands.map(\.title).joined(separator: "、"))" }
                    .joined(separator: "；"))
                    .font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 560)
        .onAppear(perform: install)
        .onDisappear(perform: remove)
        .onExitCommand { if capturing != nil { capturing = nil } else { dismiss() } }
    }

    private func row(_ command: QuickCullCommand) -> some View {
        HStack(spacing: 10) {
            Text(command.title).frame(width: 200, alignment: .leading)
            Button {
                capturing = capturing == command ? nil : command
            } label: {
                Text(capturing == command ? "按下新键…" : (bindings.primary(for: command)?.label ?? "未绑定"))
                    .frame(minWidth: 74)
                    .monospaced()
            }
            .buttonStyle(.bordered)
            .tint(capturing == command ? .accentColor : nil)

            Text(bindings.keys(for: command).dropFirst().map(\.label).joined(separator: " "))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("还原") {
                bindings.reset(command)
                save()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .disabled(bindings.keys(for: command) == QuickCullBindings.default.keys(for: command))
        }
        .padding(.vertical, 2)
    }

    private func save() { QuickCullBindingsStore.save(bindings) }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                guard let command = capturing else { return event }
                if event.keyCode == QuickCullKeyMap.KeyCode.escape {
                    capturing = nil
                    return nil
                }
                if event.modifierFlags.contains(.command) { return nil }
                let key = QuickCullKey(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
                bindings.bind(key, to: command)
                save()
                capturing = nil
                return nil
            }
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
