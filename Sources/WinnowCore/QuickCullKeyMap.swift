import Foundation

/// What a key press means inside the quick-cull view.
public enum QuickCullCommand: String, CaseIterable, Sendable {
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
}

/// Pure key table for quick culling, kept out of the view so every binding is
/// unit-tested without a window (see `QuickCullKeyMapTests`).
///
/// Hardware key codes are used for the keys whose position matters (arrows,
/// ⌫, ↩, Esc) — those mean the same thing on every layout — and the resulting
/// characters are used for the letter shortcuts, so they follow the layout.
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

    /// Returns the command for a press, or `nil` to let the event through
    /// (text fields, ⌘-menu shortcuts, everything else).
    public static func command(for input: Input) -> QuickCullCommand? {
        // ⌘Z / ⌘↩ are menu items; they act on `AppModel.activeCull`.
        if input.hasCommand { return nil }

        switch input.keyCode {
        case KeyCode.left: return .previous
        case KeyCode.right, KeyCode.space, KeyCode.down: return .next
        case KeyCode.up: return .previous
        case KeyCode.delete, KeyCode.forwardDelete: return .markAndAdvance
        case KeyCode.returnKey, KeyCode.enter: return .apply
        case KeyCode.escape: return .close
        default: break
        }

        // Fallback for input that carries the AppKit function-key characters but
        // not the hardware key code (some remote-control and synthetic sources).
        switch input.characters {
        case "\u{F702}": return .previous      // ←
        case "\u{F703}", "\u{F701}": return .next   // → ↓
        case "\u{F700}": return .previous      // ↑
        case "\u{7F}", "\u{08}", "\u{F728}": return .markAndAdvance  // ⌫ ⌦
        case "\r", "\u{3}": return .apply      // ↩
        case "\u{1B}": return .close           // Esc
        default: break
        }

        switch input.characters?.lowercased() {
        case "d", "x": return .markAndAdvance
        case "s": return .toggleMark
        case "z", "u": return .undo
        case "n": return .next
        case "p": return .previous
        case "f": return .toggleFit
        case "i": return .toggleInfo
        case "r": return .restart
        case "?", "/": return .help
        default: return nil
        }
    }
}
