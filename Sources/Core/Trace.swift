import Foundation

/// Diagnostic lines and the key reference. No characters are printed, only physical names and codes.
enum Trace {
    static func keyName(_ code: UInt16) -> String {
        let names = Keys.names(code: code) + Modifier.allCases.filter { $0.keyCode == code }.map { $0.rawValue }
        return (names.isEmpty ? "?" : names.joined(separator: "/")) + String(format: " 0x%02X", code)
    }

    /// Sided modifiers and the key's intrinsic flags.
    static func flags(_ flags: UInt64) -> String {
        var parts = Modifier.allCases.filter { flags & $0.deviceBit != 0 }.map { $0.rawValue }
        for modifierClass in ModifierClass.allCases where flags & modifierClass.flag != 0
            && !Modifier.allCases.contains(where: { $0.modifierClass == modifierClass && flags & $0.deviceBit != 0 }) {
            parts.append("\(modifierClass.rawValue)(side unknown)")
        }
        if flags & Flag.function != 0 { parts.append("fn") }
        if flags & Flag.numericPad != 0 { parts.append("keypad") }
        if flags & Flag.help != 0 { parts.append("help") }
        return parts.isEmpty ? "—" : parts.joined(separator: "+")
    }

    static func key(time: Double, phase: Phase, code: UInt16, flags: UInt64, context: Context,
                    rule: Int?, action: Action?, outcome: Outcome) -> String {
        let phaseName: String
        switch phase {
        case .down: phaseName = "down"
        case .autoRepeat: phaseName = "repeat"
        case .up: phaseName = "up"
        }
        let result: String
        switch outcome {
        case .pass:
            result = "pass"
        case .replace(let outCode, let outFlags):
            result = "→ \(keyName(outCode)) [\(self.flags(outFlags))]"
        case .drop:
            if case .inputSource(let id)? = action, phase == .down {
                result = "→ select \(id)"
            } else {
                result = "dropped"
            }
        case .post(let events):
            result = "→ " + events.map { event in
                let name = Modifier.allCases.first { $0.keyCode == event.code }?.rawValue ?? "?"
                let pressed = Modifier.allCases.contains { $0.keyCode == event.code && event.flags & $0.deviceBit != 0 }
                return name + (pressed ? "↓" : "↑")
            }.joined(separator: " ")
        }
        let where_ = "\(context.language ?? "?") \(context.app ?? "?")"
        let ruleText = rule.map { "rule $.rules[\($0)] " } ?? ""
        return String(format: "%8.3f", time) + " \(phaseName) \(keyName(code)) [\(self.flags(flags))] | \(where_) | \(ruleText)\(result)"
    }

    static func mouse(time: Double, phase: MousePhase, button: Int, context: Context, rule: Int?, target: Int?) -> String {
        let phaseName: String
        switch phase {
        case .down: phaseName = "down"
        case .dragged: phaseName = "drag"
        case .up: phaseName = "up"
        }
        let result = target.map { "→ button\($0 + 1)" } ?? "pass"
        let ruleText = rule.map { "rule $.mouse_buttons[\($0)] " } ?? ""
        return String(format: "%8.3f", time) + " \(phaseName) button\(button + 1) | \(context.app ?? "?") | \(ruleText)\(result)"
    }

    /// Reference of valid names: the contents of KEYS.md.
    static var reference: String {
        func flagNames(_ value: UInt64) -> String {
            var names: [String] = []
            if value & Flag.function != 0 { names.append("fn") }
            if value & Flag.numericPad != 0 { names.append("keypad") }
            if value & Flag.help != 0 { names.append("help") }
            return names.joined(separator: ", ")
        }
        var lines = [
            "# PicoBiner key names",
            "",
            "Generated from the table in `Sources/Core/Keys.swift`; `scripts/test.sh` checks that this file matches it.",
            "Code is the macOS virtual key code (kVK). Intrinsic flags are set by the system for the key itself: on input their presence or absence does not affect matching, on output they are set.",
            "",
            "## Keys",
            "",
            "| Name | Aliases | Code | Intrinsic flags | Note |",
            "|---|---|---|---|---|",
        ]
        for key in Keys.all {
            lines.append("| `\(key.name)` | \(key.aliases.map { "`\($0)`" }.joined(separator: ", ")) | "
                + String(format: "0x%02X", key.code) + " | \(flagNames(key.intrinsic)) | \(key.note) |")
        }
        lines += [
            "",
            "## Modifiers",
            "",
            "Sided names work in input and output, and as an output key (a modifiers-only action). Unsided names work in input only and mean left, right or both. A modifier is never an input key.",
            "",
            "| Name | Code |",
            "|---|---|",
        ]
        for modifier in Modifier.allCases {
            lines.append("| `\(modifier.rawValue)` | " + String(format: "0x%02X", modifier.keyCode) + " |")
        }
        for modifierClass in ModifierClass.allCases {
            lines.append("| `\(modifierClass.rawValue)` | unsided |")
        }
        lines += ["", "## Not supported", "", "| Name | Code | Reason |", "|---|---|---|"]
        for item in Keys.unsupported {
            lines.append("| \(item.name) | " + String(format: "0x%02X", item.code) + " | \(item.reason) |")
        }
        lines += ["", "## Mouse buttons", "", "`button3` … `button32`: button3 is the middle button. Left and right buttons (button1, button2) are not intercepted.", ""]
        return lines.joined(separator: "\n")
    }
}
