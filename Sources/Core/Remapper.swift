enum Phase {
    case down
    case autoRepeat
    case up
}

enum MousePhase {
    case down
    case dragged
    case up
}

/// A synthetic flagsChanged event: the modifier key code and the flags after it.
struct ModifierEvent: Equatable {
    let code: UInt16
    let flags: UInt64
}

enum Outcome: Equatable {
    case pass
    case replace(code: UInt16, flags: UInt64)
    case drop
    /// The original event is dropped and these modifier events are sent instead.
    case post([ModifierEvent])
}

/// What rules hold at reset time: releases of synthetic modifiers, output keys and mouse buttons (CGEvent numbers).
struct Release: Equatable {
    var modifiers: [ModifierEvent] = []
    var keys: [UInt16] = []
    var buttons: [Int] = []
}

struct Context {
    var app: String?
    var language: String?
}

/// The decision is made on press and holds until that key or button is released.
/// Replacing the configuration leaves held keys alone: they are released by the rule that pressed them.
final class Remapper {
    private(set) var config: Config
    private var held: [UInt16: (rule: Int, action: Action)] = [:]
    private var heldButtons: [Int: (rule: Int, button: Int)] = [:]
    /// Rule and action of the last handled event, for diagnostics.
    private(set) var lastRule: Int?
    private(set) var lastAction: Action?
    private(set) var replaced = 0
    private(set) var posted = 0
    private(set) var selections = 0
    private(set) var buttons = 0

    init(config: Config) {
        self.config = config
    }

    func replace(config: Config) {
        self.config = config
    }

    func isExcluded(_ context: Context) -> Bool {
        context.app.map { config.excludedApps.contains($0) } ?? false
    }

    func holds(_ code: UInt16) -> Bool {
        held[code] != nil
    }

    var holdsButtons: Bool { !heldButtons.isEmpty }

    /// Forgets held keys and buttons and returns their releases so that nothing stays stuck.
    func reset() -> Release {
        var release = Release()
        for entry in held.values {
            switch entry.action {
            case .modifiers(let list): release.modifiers += Remapper.releases(list, base: 0)
            case .key(let key, _): release.keys.append(key.code)
            case .inputSource: break
            }
        }
        release.keys.sort()
        release.buttons = heldButtons.values.map { $0.button }.sorted()
        held.removeAll()
        heldButtons.removeAll()
        return release
    }

    func handle(phase: Phase, code: UInt16, flags: UInt64, context: Context,
                selectInputSource: (String) -> Void) -> Outcome {
        let entry: (rule: Int, action: Action)
        switch phase {
        case .down:
            held[code] = match(code: code, flags: flags, context: context)
            guard let matched = held[code] else { lastRule = nil; lastAction = nil; return .pass }
            entry = matched
        case .autoRepeat:
            guard let current = held[code] else { lastRule = nil; lastAction = nil; return .pass }
            entry = current
        case .up:
            guard let current = held.removeValue(forKey: code) else { lastRule = nil; lastAction = nil; return .pass }
            entry = current
        }
        lastRule = entry.rule
        lastAction = entry.action
        let action = entry.action
        switch action {
        case .key(let key, let modifiers):
            replaced += 1
            return .replace(code: key.code, flags: Flags.output(base: flags, key: key, modifiers: modifiers))
        case .inputSource(let id):
            if phase == .down {
                selections += 1
                selectInputSource(id)
            }
            return .drop
        case .modifiers(let list):
            switch phase {
            case .down:
                let events = Remapper.presses(list, base: Flags.base(flags))
                posted += events.count
                return .post(events)
            case .autoRepeat:
                return .drop
            case .up:
                let events = Remapper.releases(list, base: Flags.base(flags))
                posted += events.count
                return .post(events)
            }
        }
    }

    /// Buttons are CGEvent numbers from 0, rules use HID numbers from 1. pressedOn tells whether the rule's button is down on its device.
    func handleMouse(phase: MousePhase, button: Int, context: Context, pressedOn: (MouseRule) -> Bool) -> Int? {
        let result: (rule: Int, button: Int)?
        switch phase {
        case .down:
            result = isExcluded(context) ? nil : config.mouseButtons.indices
                .first { config.mouseButtons[$0].from == button + 1 && pressedOn(config.mouseButtons[$0]) }
                .map { (rule: $0, button: config.mouseButtons[$0].to - 1) }
            heldButtons[button] = result
        case .dragged:
            result = heldButtons[button]
        case .up:
            result = heldButtons.removeValue(forKey: button)
        }
        lastRule = result?.rule
        if result != nil { buttons += 1 }
        return result?.button
    }

    private func match(code: UInt16, flags: UInt64, context: Context) -> (rule: Int, action: Action)? {
        if isExcluded(context) { return nil }
        return config.rules.indices.first { index in
            let rule = config.rules[index]
            guard rule.from.key.code == code, rule.when.allows(context) else { return false }
            if rule.from.modifiers == .any { return true }
            guard let held = Flags.modifiers(flags, key: rule.from.key) else { return false }
            return rule.from.modifiers.matches(held)
        }.map { (rule: $0, action: config.rules[$0].action) }
    }

    private static func presses(_ list: [Modifier], base: UInt64) -> [ModifierEvent] {
        var flags = base
        return list.map { modifier in
            flags |= modifier.bits
            return ModifierEvent(code: modifier.keyCode, flags: flags)
        }
    }

    /// Flags after each release are rebuilt from the remaining modifiers: the shared Shift flag stays while the other side is down.
    private static func releases(_ list: [Modifier], base: UInt64) -> [ModifierEvent] {
        list.indices.reversed().map { index in
            ModifierEvent(code: list[index].keyCode, flags: list[..<index].reduce(base) { $0 | $1.bits })
        }
    }
}
