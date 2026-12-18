// Values match CGEventFlags and NX_DEVICE*KEYMASK.
enum Flag {
    static let shift: UInt64 = 0x0002_0000
    static let control: UInt64 = 0x0004_0000
    static let option: UInt64 = 0x0008_0000
    static let command: UInt64 = 0x0010_0000
    static let numericPad: UInt64 = 0x0020_0000
    static let help: UInt64 = 0x0040_0000
    static let function: UInt64 = 0x0080_0000
}

/// An unsided modifier class: in input it means left, right or both.
enum ModifierClass: String, CaseIterable {
    case shift, control, option, command

    var flag: UInt64 {
        switch self {
        case .shift: return Flag.shift
        case .control: return Flag.control
        case .option: return Flag.option
        case .command: return Flag.command
        }
    }
}

enum Modifier: String, CaseIterable {
    case leftControl = "left_control"
    case rightControl = "right_control"
    case leftShift = "left_shift"
    case rightShift = "right_shift"
    case leftOption = "left_option"
    case rightOption = "right_option"
    case leftCommand = "left_command"
    case rightCommand = "right_command"

    var deviceBit: UInt64 {
        switch self {
        case .leftControl: return 0x0001
        case .leftShift: return 0x0002
        case .rightShift: return 0x0004
        case .leftCommand: return 0x0008
        case .rightCommand: return 0x0010
        case .leftOption: return 0x0020
        case .rightOption: return 0x0040
        case .rightControl: return 0x2000
        }
    }

    var modifierClass: ModifierClass {
        switch self {
        case .leftControl, .rightControl: return .control
        case .leftShift, .rightShift: return .shift
        case .leftOption, .rightOption: return .option
        case .leftCommand, .rightCommand: return .command
        }
    }

    var bits: UInt64 { deviceBit | modifierClass.flag }

    /// Virtual key code of the modifier for flagsChanged events.
    var keyCode: UInt16 {
        switch self {
        case .rightCommand: return 54
        case .leftCommand: return 55
        case .leftShift: return 56
        case .leftOption: return 58
        case .leftControl: return 59
        case .rightShift: return 60
        case .rightOption: return 61
        case .rightControl: return 62
        }
    }
}

/// A physical key: macOS virtual key code (kVK_*), flags the system sets for the key itself, and aliases.
struct Key: Hashable {
    let name: String
    let code: UInt16
    let intrinsic: UInt64
    var aliases: [String] = []
    var note: String = ""
}

/// The canonical key table; KEYS.md is generated from it and checked by scripts/test.sh.
enum Keys {
    private static let arrow = Flag.numericPad | Flag.function
    private static let fn = Flag.function
    private static let pad = Flag.numericPad

    static let all: [Key] = [
        Key(name: "a", code: 0x00, intrinsic: 0), Key(name: "b", code: 0x0B, intrinsic: 0),
        Key(name: "c", code: 0x08, intrinsic: 0), Key(name: "d", code: 0x02, intrinsic: 0),
        Key(name: "e", code: 0x0E, intrinsic: 0), Key(name: "f", code: 0x03, intrinsic: 0),
        Key(name: "g", code: 0x05, intrinsic: 0), Key(name: "h", code: 0x04, intrinsic: 0),
        Key(name: "i", code: 0x22, intrinsic: 0), Key(name: "j", code: 0x26, intrinsic: 0),
        Key(name: "k", code: 0x28, intrinsic: 0), Key(name: "l", code: 0x25, intrinsic: 0),
        Key(name: "m", code: 0x2E, intrinsic: 0), Key(name: "n", code: 0x2D, intrinsic: 0),
        Key(name: "o", code: 0x1F, intrinsic: 0), Key(name: "p", code: 0x23, intrinsic: 0),
        Key(name: "q", code: 0x0C, intrinsic: 0), Key(name: "r", code: 0x0F, intrinsic: 0),
        Key(name: "s", code: 0x01, intrinsic: 0), Key(name: "t", code: 0x11, intrinsic: 0),
        Key(name: "u", code: 0x20, intrinsic: 0), Key(name: "v", code: 0x09, intrinsic: 0),
        Key(name: "w", code: 0x0D, intrinsic: 0), Key(name: "x", code: 0x07, intrinsic: 0),
        Key(name: "y", code: 0x10, intrinsic: 0), Key(name: "z", code: 0x06, intrinsic: 0),
        Key(name: "1", code: 0x12, intrinsic: 0), Key(name: "2", code: 0x13, intrinsic: 0),
        Key(name: "3", code: 0x14, intrinsic: 0), Key(name: "4", code: 0x15, intrinsic: 0),
        Key(name: "5", code: 0x17, intrinsic: 0), Key(name: "6", code: 0x16, intrinsic: 0),
        Key(name: "7", code: 0x1A, intrinsic: 0), Key(name: "8", code: 0x1C, intrinsic: 0),
        Key(name: "9", code: 0x19, intrinsic: 0), Key(name: "0", code: 0x1D, intrinsic: 0),
        Key(name: "return_or_enter", code: 0x24, intrinsic: 0),
        Key(name: "escape", code: 0x35, intrinsic: 0),
        Key(name: "delete_or_backspace", code: 0x33, intrinsic: 0),
        Key(name: "tab", code: 0x30, intrinsic: 0),
        Key(name: "spacebar", code: 0x31, intrinsic: 0),
        Key(name: "hyphen", code: 0x1B, intrinsic: 0),
        Key(name: "equal_sign", code: 0x18, intrinsic: 0),
        Key(name: "open_bracket", code: 0x21, intrinsic: 0),
        Key(name: "close_bracket", code: 0x1E, intrinsic: 0),
        Key(name: "backslash", code: 0x2A, intrinsic: 0, aliases: ["non_us_pound"],
            note: "macOS maps HID 0x32 (non_us_pound) to the same code"),
        Key(name: "semicolon", code: 0x29, intrinsic: 0),
        Key(name: "quote", code: 0x27, intrinsic: 0),
        Key(name: "grave_accent_and_tilde", code: 0x32, intrinsic: 0,
            note: "swapped with non_us_backslash by macOS on ISO keyboards"),
        Key(name: "comma", code: 0x2B, intrinsic: 0),
        Key(name: "period", code: 0x2F, intrinsic: 0),
        Key(name: "slash", code: 0x2C, intrinsic: 0),
        Key(name: "non_us_backslash", code: 0x0A, intrinsic: 0, note: "ISO § / <>"),
        Key(name: "caps_lock", code: 0x4F, intrinsic: fn,
            note: "remapped to F18 (UserKeyMapping) while running; f18 is then unavailable in the configuration"),
        Key(name: "f1", code: 0x7A, intrinsic: fn), Key(name: "f2", code: 0x78, intrinsic: fn),
        Key(name: "f3", code: 0x63, intrinsic: fn), Key(name: "f4", code: 0x76, intrinsic: fn),
        Key(name: "f5", code: 0x60, intrinsic: fn), Key(name: "f6", code: 0x61, intrinsic: fn),
        Key(name: "f7", code: 0x62, intrinsic: fn), Key(name: "f8", code: 0x64, intrinsic: fn),
        Key(name: "f9", code: 0x65, intrinsic: fn), Key(name: "f10", code: 0x6D, intrinsic: fn),
        Key(name: "f11", code: 0x67, intrinsic: fn), Key(name: "f12", code: 0x6F, intrinsic: fn),
        Key(name: "f13", code: 0x69, intrinsic: fn), Key(name: "f14", code: 0x6B, intrinsic: fn),
        Key(name: "f15", code: 0x71, intrinsic: fn), Key(name: "f16", code: 0x6A, intrinsic: fn),
        Key(name: "f17", code: 0x40, intrinsic: fn),
        Key(name: "f18", code: 0x4F, intrinsic: fn, note: "code is taken by Caps Lock when the configuration uses caps_lock"),
        Key(name: "f19", code: 0x50, intrinsic: fn), Key(name: "f20", code: 0x5A, intrinsic: fn),
        Key(name: "help", code: 0x72, intrinsic: Flag.help | fn, aliases: ["insert"], note: "Insert on PC keyboards"),
        Key(name: "home", code: 0x73, intrinsic: fn),
        Key(name: "page_up", code: 0x74, intrinsic: fn),
        Key(name: "delete_forward", code: 0x75, intrinsic: fn),
        Key(name: "end", code: 0x77, intrinsic: fn),
        Key(name: "page_down", code: 0x79, intrinsic: fn),
        Key(name: "left_arrow", code: 0x7B, intrinsic: arrow),
        Key(name: "right_arrow", code: 0x7C, intrinsic: arrow),
        Key(name: "down_arrow", code: 0x7D, intrinsic: arrow),
        Key(name: "up_arrow", code: 0x7E, intrinsic: arrow),
        Key(name: "keypad_0", code: 0x52, intrinsic: pad), Key(name: "keypad_1", code: 0x53, intrinsic: pad),
        Key(name: "keypad_2", code: 0x54, intrinsic: pad), Key(name: "keypad_3", code: 0x55, intrinsic: pad),
        Key(name: "keypad_4", code: 0x56, intrinsic: pad), Key(name: "keypad_5", code: 0x57, intrinsic: pad),
        Key(name: "keypad_6", code: 0x58, intrinsic: pad), Key(name: "keypad_7", code: 0x59, intrinsic: pad),
        Key(name: "keypad_8", code: 0x5B, intrinsic: pad), Key(name: "keypad_9", code: 0x5C, intrinsic: pad),
        Key(name: "keypad_period", code: 0x41, intrinsic: pad),
        Key(name: "keypad_asterisk", code: 0x43, intrinsic: pad),
        Key(name: "keypad_plus", code: 0x45, intrinsic: pad),
        Key(name: "keypad_num_lock", code: 0x47, intrinsic: pad, note: "Clear"),
        Key(name: "keypad_slash", code: 0x4B, intrinsic: pad),
        Key(name: "keypad_enter", code: 0x4C, intrinsic: pad),
        Key(name: "keypad_hyphen", code: 0x4E, intrinsic: pad),
        Key(name: "keypad_equal_sign", code: 0x51, intrinsic: pad),
        Key(name: "keypad_comma", code: 0x5F, intrinsic: pad, note: "JIS"),
        Key(name: "international1", code: 0x5E, intrinsic: 0, note: "JIS _ (ro)"),
        Key(name: "international3", code: 0x5D, intrinsic: 0, note: "JIS ¥"),
        Key(name: "japanese_eisuu", code: 0x66, intrinsic: 0, note: "JIS 英数"),
        Key(name: "japanese_kana", code: 0x68, intrinsic: 0, note: "JIS かな"),
        Key(name: "application", code: 0x6E, intrinsic: 0, note: "context menu; intrinsic flags not verified"),
        Key(name: "volume_increment", code: 0x48, intrinsic: 0,
            note: "only keyboards that send kVK_VolumeUp; Apple media keys are system events and are not intercepted"),
        Key(name: "volume_decrement", code: 0x49, intrinsic: 0, note: "as volume_increment"),
        Key(name: "mute", code: 0x4A, intrinsic: 0, note: "as volume_increment"),
    ]

    /// SDK codes missing from the key table, with the reason.
    static let unsupported: [(name: String, code: UInt16, reason: String)] = [
        (name: "fn", code: 0x3F, reason: "Fn/Globe is handled by the system; not supported in input or output"),
        (name: "caps_lock (native code)", code: 0x39, reason: "Caps Lock arrives as F18 after the remapping; without it the system toggles the case lock"),
    ]

    static let byName: [String: Key] = {
        var result: [String: Key] = [:]
        for key in all {
            for name in [key.name] + key.aliases {
                precondition(result[name] == nil, "duplicate name \(name)")
                result[name] = key
            }
        }
        return result
    }()

    /// Key names with this code: canonical names and aliases.
    static func names(code: UInt16) -> [String] {
        all.filter { $0.code == code }.flatMap { [$0.name] + $0.aliases }
    }
}

enum Flags {
    static let modifierBits = Modifier.allCases.reduce(UInt64(0)) { $0 | $1.bits }
    static let keyBits = Flag.numericPad | Flag.function | Flag.help

    /// Held sided modifiers; nil if a side cannot be determined or an unsupported flag is set.
    static func modifiers(_ flags: UInt64, key: Key) -> Set<Modifier>? {
        if flags & keyBits & ~key.intrinsic != 0 { return nil }
        let held = Set(Modifier.allCases.filter { flags & $0.deviceBit != 0 })
        for modifierClass in ModifierClass.allCases {
            if (flags & modifierClass.flag != 0) != held.contains(where: { $0.modifierClass == modifierClass }) {
                return nil
            }
        }
        return held
    }

    /// Event state flags without modifiers and the key's intrinsic flags.
    static func base(_ flags: UInt64) -> UInt64 {
        flags & ~(modifierBits | keyBits)
    }

    /// Output event flags: the previous state flags, the key's intrinsic flags and exactly the given modifiers.
    static func output(base flags: UInt64, key: Key, modifiers: Set<Modifier>) -> UInt64 {
        modifiers.reduce(base(flags) | key.intrinsic) { $0 | $1.bits }
    }
}

/// A rule's input modifiers: any, or exactly the given ones; an unsided class allows either side.
enum ModifierPattern: Equatable {
    case any
    case exact(sided: Set<Modifier>, classes: Set<ModifierClass>)

    func matches(_ held: Set<Modifier>) -> Bool {
        switch self {
        case .any:
            return true
        case .exact(let sided, let classes):
            guard sided.isSubset(of: held) else { return false }
            for modifier in held where !sided.contains(modifier) && !classes.contains(modifier.modifierClass) {
                return false
            }
            return classes.allSatisfy { modifierClass in held.contains { $0.modifierClass == modifierClass } }
        }
    }

    func overlaps(_ other: ModifierPattern) -> Bool {
        (0..<(1 << Modifier.allCases.count)).contains { mask in
            let held = Set(Modifier.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map { $0.element })
            return matches(held) && other.matches(held)
        }
    }
}
