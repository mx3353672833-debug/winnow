import Foundation

/// One key the user can bind: either a hardware key code (arrows, ⌫, ↩, Esc —
/// these keep their meaning on every keyboard layout) or a character (letters
/// and symbols, which follow the layout).
public struct QuickCullKey: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case code, character }

    public let kind: Kind
    /// Meaningful when `kind == .code`.
    public let code: UInt16
    /// Meaningful when `kind == .character`; stored lowercased.
    public let character: String

    private init(kind: Kind, code: UInt16, character: String) {
        self.kind = kind
        self.code = code
        self.character = character
    }

    public static func code(_ code: UInt16) -> QuickCullKey {
        QuickCullKey(kind: .code, code: code, character: "")
    }

    public static func character(_ text: String) -> QuickCullKey {
        QuickCullKey(kind: .character, code: 0, character: text.lowercased())
    }

    public init(keyCode: UInt16, characters: String?) {
        // Prefer the hardware code; fall back to the character (and translate the
        // AppKit function-key characters some input sources send without a code).
        if keyCode != 0 {
            self = .code(keyCode)
        } else if let characters, let mapped = QuickCullKeyMap.functionKeyCode(for: characters) {
            self = .code(mapped)
        } else if let characters, !characters.isEmpty, characters != " " {
            self = .character(characters)
        } else {
            self = .code(keyCode)
        }
    }

    /// How the key is drawn in the UI and the hint bar.
    public var label: String {
        switch kind {
        case .code:
            switch code {
            case QuickCullKeyMap.KeyCode.left: return "←"
            case QuickCullKeyMap.KeyCode.right: return "→"
            case QuickCullKeyMap.KeyCode.up: return "↑"
            case QuickCullKeyMap.KeyCode.down: return "↓"
            case QuickCullKeyMap.KeyCode.delete: return "⌫"
            case QuickCullKeyMap.KeyCode.forwardDelete: return "⌦"
            case QuickCullKeyMap.KeyCode.returnKey: return "↩"
            case QuickCullKeyMap.KeyCode.enter: return "⌤"
            case QuickCullKeyMap.KeyCode.escape: return "Esc"
            case QuickCullKeyMap.KeyCode.space: return "Space"
            case QuickCullKeyMap.KeyCode.tab: return "Tab"
            default: return "键码 \(code)"
            }
        case .character:
            return character.uppercased()
        }
    }
}

/// Every key that triggers a command, stored so the user can re-bind any of them.
///
/// The first key of each command is its *primary* binding (what the settings
/// screen edits and what the hint bar shows); the rest are conveniences that
/// ship by default. A key belongs to at most one command: binding a key that is
/// already used elsewhere takes it away from there, which keeps behaviour
/// unambiguous.
public struct QuickCullBindings: Codable, Equatable, Sendable {
    /// `QuickCullCommand.rawValue` → keys, primary first.
    public private(set) var keys: [String: [QuickCullKey]]

    public init(keys: [String: [QuickCullKey]] = QuickCullBindings.default.keys) {
        self.keys = keys
    }

    public static let `default` = QuickCullBindings(keys: [
        QuickCullCommand.previous.rawValue: [.code(QuickCullKeyMap.KeyCode.left),
                                             .code(QuickCullKeyMap.KeyCode.up),
                                             .character("p")],
        QuickCullCommand.next.rawValue: [.code(QuickCullKeyMap.KeyCode.right),
                                         .code(QuickCullKeyMap.KeyCode.down),
                                         .code(QuickCullKeyMap.KeyCode.space),
                                         .character("n")],
        QuickCullCommand.markAndAdvance.rawValue: [.code(QuickCullKeyMap.KeyCode.delete),
                                                   .code(QuickCullKeyMap.KeyCode.forwardDelete),
                                                   .character("d"),
                                                   .character("x")],
        QuickCullCommand.toggleMark.rawValue: [.character("s")],
        QuickCullCommand.undo.rawValue: [.character("z"), .character("u")],
        QuickCullCommand.apply.rawValue: [.code(QuickCullKeyMap.KeyCode.returnKey),
                                          .code(QuickCullKeyMap.KeyCode.enter)],
        QuickCullCommand.toggleFit.rawValue: [.character("f")],
        QuickCullCommand.toggleInfo.rawValue: [.character("i")],
        QuickCullCommand.restart.rawValue: [.character("r")],
        QuickCullCommand.help.rawValue: [.character("?"), .character("/")],
        QuickCullCommand.close.rawValue: [.code(QuickCullKeyMap.KeyCode.escape)],
    ])

    public func keys(for command: QuickCullCommand) -> [QuickCullKey] {
        keys[command.rawValue] ?? []
    }

    public func primary(for command: QuickCullCommand) -> QuickCullKey? {
        keys(for: command).first
    }

    /// `←` / `⇧→` style summary for the hint bar and the help sheet.
    public func summary(for command: QuickCullCommand) -> String {
        let all = keys(for: command).map(\.label)
        return all.isEmpty ? "未绑定" : all.prefix(2).joined(separator: " / ")
    }

    public func command(using key: QuickCullKey) -> QuickCullCommand? {
        for command in QuickCullCommand.allCases where keys(for: command).contains(key) {
            return command
        }
        return nil
    }

    /// Makes `key` the primary binding of `command`, removes it from every other
    /// command (no key means two things), and keeps the previous primary as an
    /// alias.
    public mutating func bind(_ key: QuickCullKey, to command: QuickCullCommand) {
        for other in QuickCullCommand.allCases where other != command {
            keys[other.rawValue]?.removeAll { $0 == key }
        }
        var list = keys[command.rawValue] ?? []
        // The new key becomes primary; the one it replaces stays on as an alias
        // so nobody loses a habit they still have. The settings screen lists the
        // aliases, so the extra keys are visible rather than hidden behaviour.
        list.removeAll { $0 == key }
        list.insert(key, at: 0)
        keys[command.rawValue] = list
    }

    /// Restores the shipped key for one command only.
    public mutating func reset(_ command: QuickCullCommand) {
        if let shipped = Self.default.keys[command.rawValue] {
            keys[command.rawValue] = shipped
        }
    }

    public mutating func resetAll() { self = .default }

    /// Commands that would answer to the same key — shown as a warning.
    public var ambiguities: [(key: QuickCullKey, commands: [QuickCullCommand])] {
        var seen: [QuickCullKey: [QuickCullCommand]] = [:]
        for command in QuickCullCommand.allCases {
            for key in keys(for: command) { seen[key, default: []].append(command) }
        }
        return seen.filter { $0.value.count > 1 }
            .map { (key: $0.key, commands: $0.value) }
            .sorted { $0.key.label < $1.key.label }
    }

    // Codable: keep the dictionary but tolerate missing/unknown commands.
    private enum CodingKeys: String, CodingKey { case keys }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([String: [QuickCullKey]].self, forKey: .keys)
        var merged = Self.default.keys
        for (key, value) in raw where QuickCullCommand(rawValue: key) != nil { merged[key] = value }
        self.keys = merged
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keys, forKey: .keys)
    }
}

/// Saves the bindings so they survive quitting the app.
public enum QuickCullBindingsStore {
    private static let key = "quickCull.bindings.v1"

    public static func load(from defaults: UserDefaults = .standard) -> QuickCullBindings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(QuickCullBindings.self, from: data) else {
            return .default
        }
        return decoded
    }

    public static func save(_ bindings: QuickCullBindings, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(bindings) else { return }
        defaults.set(data, forKey: key)
    }

    public static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
