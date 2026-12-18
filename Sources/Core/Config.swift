import Foundation
#if canImport(Glibc)
import Glibc
#endif

struct Trigger: Equatable {
    let key: Key
    let modifiers: ModifierPattern
}

struct Condition: Equatable {
    let apps: Set<String>?
    let exceptApps: Set<String>
    let language: String?

    static let always = Condition(apps: nil, exceptApps: [], language: nil)

    func allows(_ context: Context) -> Bool {
        if let apps = apps {
            guard let app = context.app, apps.contains(app) else { return false }
        }
        if let app = context.app, exceptApps.contains(app) { return false }
        if let language = language, context.language != language { return false }
        return true
    }

    /// Whether some app and input source satisfy both conditions.
    func overlaps(_ other: Condition) -> Bool {
        if let a = language, let b = other.language, a != b { return false }
        let excluded = exceptApps.union(other.exceptApps)
        switch (apps, other.apps) {
        case (nil, nil): return true
        case (let a?, nil): return !a.subtracting(excluded).isEmpty
        case (nil, let b?): return !b.subtracting(excluded).isEmpty
        case (let a?, let b?): return !a.intersection(b).subtracting(excluded).isEmpty
        }
    }
}

enum Action: Equatable {
    /// A key with exactly the given modifiers.
    case key(Key, Set<Modifier>)
    /// Modifiers only, pressed in the given order and released in reverse.
    case modifiers([Modifier])
    /// Select an input source by its TIS identifier.
    case inputSource(String)
}

struct Rule: Equatable {
    let from: Trigger
    let when: Condition
    let action: Action
}

/// Buttons are numbered from 1 as in HID: button3 is the middle one. Left and right (button1, button2) are not intercepted.
struct MouseRule: Equatable {
    let vendorID: Int
    let productID: Int
    let from: Int
    let to: Int
}

struct Config {
    let excludedApps: Set<String>
    let rules: [Rule]
    let mouseButtons: [MouseRule]

    static let empty = Config(excludedApps: [], rules: [], mouseButtons: [])

    var usesCapsLock: Bool { rules.contains { $0.from.key.name == "caps_lock" } }

    /// Input sources used by actions, checked against the system.
    var inputSources: [(location: String, id: String)] {
        rules.enumerated().compactMap { index, rule -> (location: String, id: String)? in
            guard case .inputSource(let id) = rule.action else { return nil }
            return (location: "$.rules[\(index)].input_source", id: id)
        }
    }

    /// Languages used by conditions, checked against the system.
    var languages: [(location: String, language: String)] {
        rules.enumerated().compactMap { index, rule -> (location: String, language: String)? in
            guard let language = rule.when.language else { return nil }
            return (location: "$.rules[\(index)].when.language", language: language)
        }
    }
}

struct ConfigError: Error, CustomStringConvertible, Equatable {
    let location: String
    let message: String
    var description: String { "\(location): \(message)" }
}

/// The configuration is loaded only from a regular file owned by the current user or root: someone else's file does not define input rules.
/// The check and the read use one descriptor; O_NONBLOCK keeps opening a FIFO from blocking.
enum ConfigFile {
    static func problem(mode: mode_t, owner: uid_t, user: uid_t) -> String? {
        if mode & mode_t(S_IFMT) != mode_t(S_IFREG) { return "not a regular file" }
        if owner != user && owner != 0 { return "owner is uid \(owner), not the current user (uid \(user)) or root" }
        return nil
    }

    static func load(_ path: String) throws -> Data {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ConfigError(location: path, message: errno == ENOENT ? "no such file" : String(cString: strerror(errno))) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw ConfigError(location: path, message: String(cString: strerror(errno))) }
        if let problem = problem(mode: info.st_mode, owner: info.st_uid, user: getuid()) {
            throw ConfigError(location: path, message: problem)
        }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw ConfigError(location: path, message: String(cString: strerror(errno)))
            }
            data.append(contentsOf: buffer[0..<count])
        }
    }
}

enum ConfigParser {
    static func parse(_ data: Data) throws -> Config {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ConfigError(location: "$", message: "invalid JSON")
        }
        let object = try fields(root, at: "$", required: ["excluded_apps", "rules"], optional: ["mouse_buttons"])
        let excluded = Set(try strings(object["excluded_apps"]!, at: "$.excluded_apps"))
        var rules: [Rule] = []
        for (index, raw) in try array(object["rules"]!, at: "$.rules").enumerated() {
            let at = "$.rules[\(index)]"
            let rule = try parseRule(raw, at: at)
            if let apps = rule.when.apps, !apps.isDisjoint(with: excluded) {
                throw ConfigError(location: "\(at).when.apps", message: "app is fully excluded")
            }
            if let other = rules.firstIndex(where: {
                $0.from.key.code == rule.from.key.code && $0.from.modifiers.overlaps(rule.from.modifiers)
                    && $0.when.overlaps(rule.when)
            }) {
                throw ConfigError(location: at, message: "overlaps $.rules[\(other)]")
            }
            rules.append(rule)
        }
        var mouse: [MouseRule] = []
        // A missing mouse_buttons section means no mouse rules.
        for (index, raw) in try array(object["mouse_buttons"] ?? [Any](), at: "$.mouse_buttons").enumerated() {
            let at = "$.mouse_buttons[\(index)]"
            let rule = try parseMouse(raw, at: at)
            if let other = mouse.firstIndex(where: {
                $0.vendorID == rule.vendorID && $0.productID == rule.productID && $0.from == rule.from
            }) {
                throw ConfigError(location: at, message: "overlaps $.mouse_buttons[\(other)]")
            }
            mouse.append(rule)
        }
        if rules.contains(where: { $0.from.key.name == "caps_lock" }),
           let index = rules.firstIndex(where: { rule in
               if rule.from.key.name == "f18" { return true }
               if case .key(let key, _) = rule.action, key.name == "f18" { return true }
               return false
           }) {
            throw ConfigError(location: "$.rules[\(index)]", message: "f18 is taken by the Caps Lock remapping")
        }
        return Config(excludedApps: excluded, rules: rules, mouseButtons: mouse)
    }

    private static func parseRule(_ raw: Any, at: String) throws -> Rule {
        let object = try fields(raw, at: at, required: ["from"], optional: ["when", "key", "input_source"])
        let from = try trigger(object["from"]!, at: "\(at).from")
        var when = Condition.always
        if let rawWhen = object["when"] {
            let w = try fields(rawWhen, at: "\(at).when", required: [], optional: ["apps", "except_apps", "language"])
            if w.isEmpty { throw ConfigError(location: "\(at).when", message: "empty condition") }
            if w["apps"] != nil && w["except_apps"] != nil {
                throw ConfigError(location: "\(at).when", message: "apps and except_apps together")
            }
            when = Condition(
                apps: try w["apps"].map { Set(try nonEmpty(strings($0, at: "\(at).when.apps"), at: "\(at).when.apps")) },
                exceptApps: Set(try w["except_apps"].map { try nonEmpty(strings($0, at: "\(at).when.except_apps"), at: "\(at).when.except_apps") } ?? []),
                language: try w["language"].map { try string($0, at: "\(at).when.language") })
        }
        let action: Action
        switch (object["key"], object["input_source"]) {
        case (let key?, nil): action = try output(key, at: "\(at).key")
        case (nil, let source?): action = .inputSource(try string(source, at: "\(at).input_source"))
        default: throw ConfigError(location: at, message: "exactly one action is required: key or input_source")
        }
        return Rule(from: from, when: when, action: action)
    }

    private static func trigger(_ raw: Any, at: String) throws -> Trigger {
        let object = try fields(raw, at: at, required: ["key", "modifiers"], optional: [])
        if let name = object["key"] as? String, Modifier(rawValue: name) != nil || ModifierClass(rawValue: name) != nil {
            throw ConfigError(location: "\(at).key", message: "modifier \(name) cannot be an input key")
        }
        let key = try keyNamed(object["key"]!, at: "\(at).key")
        if let any = object["modifiers"] as? String {
            guard any == "any" else {
                throw ConfigError(location: "\(at).modifiers", message: "expected an array or \"any\"")
            }
            return Trigger(key: key, modifiers: .any)
        }
        var sided = Set<Modifier>()
        var classes = Set<ModifierClass>()
        for (index, name) in try strings(object["modifiers"]!, at: "\(at).modifiers").enumerated() {
            if let modifier = Modifier(rawValue: name) {
                sided.insert(modifier)
            } else if let modifierClass = ModifierClass(rawValue: name) {
                classes.insert(modifierClass)
            } else {
                throw ConfigError(location: "\(at).modifiers[\(index)]", message: "unknown modifier \(name)")
            }
        }
        if sided.contains(where: { classes.contains($0.modifierClass) }) {
            throw ConfigError(location: "\(at).modifiers", message: "modifier given both with and without a side")
        }
        return Trigger(key: key, modifiers: .exact(sided: sided, classes: classes))
    }

    private static func output(_ raw: Any, at: String) throws -> Action {
        let object = try fields(raw, at: at, required: ["key", "modifiers"], optional: [])
        var modifiers: [Modifier] = []
        for (index, name) in try strings(object["modifiers"]!, at: "\(at).modifiers").enumerated() {
            guard let modifier = Modifier(rawValue: name) else {
                throw ConfigError(location: "\(at).modifiers[\(index)]", message: "output needs a sided modifier, not \(name)")
            }
            modifiers.append(modifier)
        }
        if let name = object["key"] as? String, let modifier = Modifier(rawValue: name) {
            if modifiers.contains(modifier) {
                throw ConfigError(location: "\(at).modifiers", message: "duplicate \(name)")
            }
            return .modifiers(modifiers + [modifier])
        }
        let key = try keyNamed(object["key"]!, at: "\(at).key")
        if key.name == "caps_lock" {
            throw ConfigError(location: "\(at).key", message: "caps_lock cannot be an output key")
        }
        return .key(key, Set(modifiers))
    }

    private static func parseMouse(_ raw: Any, at: String) throws -> MouseRule {
        let object = try fields(raw, at: at, required: ["vendor_id", "product_id", "from", "to"], optional: [])
        let from = try button(object["from"]!, at: "\(at).from")
        let to = try button(object["to"]!, at: "\(at).to")
        if from == to { throw ConfigError(location: at, message: "button is mapped to itself") }
        return MouseRule(vendorID: try usbID(object["vendor_id"]!, at: "\(at).vendor_id"),
                         productID: try usbID(object["product_id"]!, at: "\(at).product_id"),
                         from: from, to: to)
    }

    private static func button(_ raw: Any, at: String) throws -> Int {
        let name = try string(raw, at: at)
        guard name.hasPrefix("button"), let number = Int(name.dropFirst("button".count)),
              String(number) == name.dropFirst("button".count), (3...32).contains(number) else {
            throw ConfigError(location: at, message: "expected button3…button32")
        }
        return number
    }

    private static func usbID(_ raw: Any, at: String) throws -> Int {
        // JSONSerialization returns true and 1133.0 as an NSNumber that casts to Int; only an integer is accepted.
        guard let number = raw as? NSNumber, !["c", "d", "f"].contains(String(cString: number.objCType)),
              (1...0xFFFF).contains(number.intValue) else {
            throw ConfigError(location: at, message: "expected an integer 1…65535")
        }
        return number.intValue
    }

    private static func keyNamed(_ raw: Any, at: String) throws -> Key {
        let name = try string(raw, at: at)
        guard let key = Keys.byName[name] else {
            throw ConfigError(location: at, message: "unknown key \(name)")
        }
        return key
    }

    private static func fields(_ raw: Any, at: String, required: [String], optional: [String]) throws -> [String: Any] {
        guard let object = raw as? [String: Any] else {
            throw ConfigError(location: at, message: "expected an object")
        }
        for name in object.keys.sorted() where !required.contains(name) && !optional.contains(name) {
            throw ConfigError(location: "\(at).\(name)", message: "unknown field")
        }
        for name in required where object[name] == nil {
            throw ConfigError(location: "\(at).\(name)", message: "missing required field")
        }
        return object
    }

    private static func array(_ raw: Any, at: String) throws -> [Any] {
        guard let array = raw as? [Any] else {
            throw ConfigError(location: at, message: "expected an array")
        }
        return array
    }

    private static func string(_ raw: Any, at: String) throws -> String {
        guard let value = raw as? String, !value.isEmpty else {
            throw ConfigError(location: at, message: "expected a non-empty string")
        }
        return value
    }

    /// An array of distinct non-empty strings.
    private static func strings(_ raw: Any, at: String) throws -> [String] {
        var values: [String] = []
        for (index, item) in try array(raw, at: at).enumerated() {
            let value = try string(item, at: "\(at)[\(index)]")
            if values.contains(value) {
                throw ConfigError(location: "\(at)[\(index)]", message: "duplicate \(value)")
            }
            values.append(value)
        }
        return values
    }

    private static func nonEmpty(_ values: [String], at: String) throws -> [String] {
        if values.isEmpty { throw ConfigError(location: at, message: "empty list") }
        return values
    }
}
