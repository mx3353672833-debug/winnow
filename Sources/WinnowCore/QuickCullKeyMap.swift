import Foundation

/// What a key press means inside the quick-cull view.
public enum QuickCullCommand: String, CaseIterable, Sendable, Hashable {
    case previous
    case next
    case markAndAdvance
    case toggleMark
    case undo
    case apply
    case toggleFit
    case toggleInfo
    case restart
    case help
    case close

    /// Chinese label for the settings screen and the help sheet.
    public var title: String {
        switch self {
        case .previous: "上一张"
        case .next: "下一张"
        case .markAndAdvance: "删除并跳到下一张"
        case .toggleMark: "只切换当前这张的删除标记"
        case .undo: "撤回删除"
        case .apply: "发送到「最近删除」"
        case .toggleFit: "适应 / 填满窗口"
        case .toggleInfo: "显示 / 隐藏照片信息"
        case .restart: "回到第一张"
        case .help: "快捷键说明"
        case .close: "返回相册"
        }
    }
}

/// Translates a key press into a command, through the user's bindings.
///
/// Hardware key codes are used for keys whose position matters (arrows, ⌫, ↩,
/// Esc) — those mean the same thing on every layout — and characters for the
/// letter shortcuts, so those follow the layout.
public enum QuickCullKeyMap {
    public struct Input: Sendable, Equatable {
        public var keyCode: UInt16
        public var characters: String?
        public var hasCommand: Bool

        public init(keyCode: UInt16, characters: String? = nil, hasCommand: Bool = false) {
            self.keyCode = keyCode
            self.characters = characters
            self.hasCommand = hasCommand
        }
    }

    public enum KeyCode {
        public static let returnKey: UInt16 = 36
        public static let tab: UInt16 = 48
        public static let space: UInt16 = 49
        public static let delete: UInt16 = 51
        public static let escape: UInt16 = 53
        public static let enter: UInt16 = 76
        public static let forwardDelete: UInt16 = 117
        public static let left: UInt16 = 123
        public static let right: UInt16 = 124
        public static let down: UInt16 = 125
        public static let up: UInt16 = 126
    }

    /// The key code for the AppKit function-key characters, for input sources
    /// that deliver those characters without a key code (remote control,
    /// synthetic events). Without this, such a press would leak through to the
    /// sidebar instead of the photo.
    public static func functionKeyCode(for characters: String) -> UInt16? {
        switch characters {
        case "\u{F702}": return KeyCode.left
        case "\u{F703}": return KeyCode.right
        case "\u{F700}": return KeyCode.up
        case "\u{F701}": return KeyCode.down
        case "\u{F728}": return KeyCode.forwardDelete
        case "\u{7F}", "\u{08}": return KeyCode.delete
        case "\r", "\u{3}": return KeyCode.returnKey
        case "\u{1B}": return KeyCode.escape
        case " ": return KeyCode.space
        default: return nil
        }
    }

    /// Resolves against the shipped bindings.
    public static func command(for input: Input) -> QuickCullCommand? {
        command(for: input, using: .default)
    }

    public static func command(for input: Input, using bindings: QuickCullBindings) -> QuickCullCommand? {
        // ⌘Z / ⌘↩ are menu items; they act on `AppModel.activeCull`.
        if input.hasCommand { return nil }
        if input.keyCode != 0, let hit = bindings.command(using: .code(input.keyCode)) { return hit }
        if let characters = input.characters, !characters.isEmpty {
            let key = QuickCullKey(keyCode: 0, characters: characters)
            if let hit = bindings.command(using: key) { return hit }
        }
        return nil
    }
}
