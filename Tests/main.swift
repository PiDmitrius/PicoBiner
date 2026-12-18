import Foundation
#if canImport(Glibc)
import Glibc
#endif

var failures = 0
var checks = 0

func check(_ condition: Bool, _ name: String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL: \(name)")
    }
}

func parse(_ json: String) throws -> Config {
    try ConfigParser.parse(Data(json.utf8))
}

func expectError(_ json: String, _ location: String, _ name: String) {
    do {
        _ = try parse(json)
        check(false, "\(name): no error")
    } catch let error as ConfigError {
        check(error.location == location, "\(name): \(error)")
    } catch {
        check(false, "\(name): \(error)")
    }
}

func rules(_ body: String, mouse: String = "") -> String {
    "{\"excluded_apps\": [\"com.example.excluded\"], \"rules\": [\(body)], \"mouse_buttons\": [\(mouse)]}"
}

func rule(_ key: String, _ modifiers: String, when: String? = nil, to: String = "\"input_source\": \"x\"") -> String {
    "{\"from\": {\"key\": \"\(key)\", \"modifiers\": \(modifiers)}\(when.map { ", \"when\": \($0)" } ?? ""), \(to)}"
}

// MARK: strict configuration validation

expectError("{", "$", "not JSON")
expectError("[]", "$", "root is not an object")
expectError("{\"rules\": [], \"mouse_buttons\": []}", "$.excluded_apps", "no excluded_apps")
expectError("{\"excluded_apps\": [], \"rules\": [], \"mouse_buttons\": null}", "$.mouse_buttons", "mouse_buttons null")
expectError("{\"excluded_apps\": [], \"rules\": [], \"mouse_buttons\": {}}", "$.mouse_buttons", "mouse_buttons as an object")
expectError("{\"excluded_apps\": [], \"rules\": [], \"mouse_buttons\": \"button5\"}", "$.mouse_buttons", "mouse_buttons as a string")
check((try? parse("{\"excluded_apps\": [], \"rules\": []}"))?.mouseButtons == [], "missing mouse_buttons means no mouse rules")
check((try? parse("{\"excluded_apps\": [], \"rules\": [], \"mouse_buttons\": []}"))?.mouseButtons == [], "empty mouse_buttons")
expectError("{\"excluded_apps\": [], \"rules\": [], \"mouse_buttons\": [], \"x\": 1}", "$.x", "unknown field")
expectError("{\"excluded_apps\": [\"a\", \"a\"], \"rules\": [], \"mouse_buttons\": []}", "$.excluded_apps[1]", "duplicate app")
expectError("{\"excluded_apps\": [], \"rules\": {}, \"mouse_buttons\": []}", "$.rules", "rules is not an array")
expectError(rules(rule("nokey", "[]")), "$.rules[0].from.key", "unknown key")
expectError(rules(rule("a", "[\"ctrl\"]")), "$.rules[0].from.modifiers[0]", "unknown modifier")
expectError(rules(rule("a", "[\"left_shift\", \"left_shift\"]")), "$.rules[0].from.modifiers[1]", "duplicate modifier")
expectError(rules(rule("a", "[\"left_shift\", \"shift\"]")), "$.rules[0].from.modifiers", "side and class together")
expectError(rules(rule("a", "\"all\"")), "$.rules[0].from.modifiers", "string other than any")
expectError(rules("{\"from\": {\"key\": \"a\"}, \"input_source\": \"x\"}"), "$.rules[0].from.modifiers", "no modifiers")
expectError(rules("{\"from\": {\"key\": \"a\", \"modifiers\": []}}"), "$.rules[0]", "no action")
expectError(rules(rule("a", "[]", to: "\"input_source\": \"x\", \"key\": {\"key\": \"b\", \"modifiers\": []}")), "$.rules[0]", "two actions")
expectError(rules(rule("a", "[]", to: "\"input_source\": \"\"")), "$.rules[0].input_source", "empty input source")
expectError(rules(rule("a", "[]", to: "\"input_source\": 1")), "$.rules[0].input_source", "input source is not a string")
expectError(rules(rule("a", "[]", to: "\"key\": {\"key\": \"b\", \"modifiers\": [\"shift\"]}")), "$.rules[0].key.modifiers[0]", "output without a side")
expectError(rules(rule("a", "[]", to: "\"key\": {\"key\": \"left_shift\", \"modifiers\": [\"left_shift\"]}")), "$.rules[0].key.modifiers", "modifier repeated in output")
expectError(rules(rule("a", "[]", to: "\"key\": {\"key\": \"b\"}")), "$.rules[0].key.modifiers", "output without modifiers")
expectError(rules(rule("a", "[]", when: "{}")), "$.rules[0].when", "empty condition")
expectError(rules(rule("a", "[]", when: "{\"app\": \"x\"}")), "$.rules[0].when.app", "unknown condition")
expectError(rules(rule("a", "[]", when: "{\"apps\": [\"p\"], \"except_apps\": [\"q\"]}")), "$.rules[0].when", "apps and except_apps together")
expectError(rules(rule("a", "[]", when: "{\"apps\": []}")), "$.rules[0].when.apps", "empty apps")
expectError(rules(rule("a", "[]", when: "{\"language\": \"\"}")), "$.rules[0].when.language", "empty language")
expectError(rules(rule("a", "[]", when: "{\"apps\": [\"com.example.excluded\"]}")), "$.rules[0].when.apps", "rule for an excluded app")
expectError(rules(rule("a", "[]") + "," + rule("a", "[]")), "$.rules[1]", "overlap without conditions")
expectError(rules(rule("a", "\"any\"") + "," + rule("a", "[\"left_shift\"]")), "$.rules[1]", "any overlaps exact")
expectError(rules(rule("a", "[\"shift\"]") + "," + rule("a", "[\"right_shift\"]")), "$.rules[1]", "class overlaps side")
expectError(rules(rule("backslash", "[]") + "," + rule("non_us_pound", "[]")), "$.rules[1]", "overlap through one code")
expectError(rules(rule("a", "[]", when: "{\"apps\": [\"p\"]}") + "," + rule("a", "[]", when: "{\"language\": \"en\"}")), "$.rules[1]", "overlap through different conditions")
expectError(rules(rule("a", "[]", when: "{\"except_apps\": [\"p\"]}") + "," + rule("a", "[]", when: "{\"apps\": [\"p\", \"q\"]}")), "$.rules[1]", "except does not cover all apps")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button5\"}"), "$.mouse_buttons[0].to", "mouse without to")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button05\", \"to\": \"button3\"}"), "$.mouse_buttons[0].from", "malformed button name")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button33\", \"to\": \"button3\"}"), "$.mouse_buttons[0].from", "button number out of range")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button3\", \"to\": \"button3\"}"), "$.mouse_buttons[0]", "button to itself")
expectError(rules("", mouse: "{\"vendor_id\": 0, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button3\"}"), "$.mouse_buttons[0].vendor_id", "vendor_id out of range")
expectError(rules("", mouse: "{\"vendor_id\": \"1\", \"product_id\": 2, \"from\": \"button5\", \"to\": \"button3\"}"), "$.mouse_buttons[0].vendor_id", "vendor_id as a string")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button3\"}, {\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button4\"}"), "$.mouse_buttons[1]", "duplicate device button")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button1\", \"to\": \"button3\"}"), "$.mouse_buttons[0].from", "left button is not intercepted")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button2\"}"), "$.mouse_buttons[0].to", "right button is not an output")
expectError(rules("", mouse: "{\"vendor_id\": true, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button3\"}"), "$.mouse_buttons[0].vendor_id", "vendor_id as a boolean")
expectError(rules("", mouse: "{\"vendor_id\": 1, \"product_id\": 2.0, \"from\": \"button5\", \"to\": \"button3\"}"), "$.mouse_buttons[0].product_id", "product_id as a fraction")
do {
    let config = try parse(rules(rule("a", "[]", when: "{\"apps\": [\"p\"]}") + "," + rule("a", "[]", when: "{\"except_apps\": [\"p\"]}")
        + "," + rule("a", "[\"left_shift\"]") + "," + rule("a", "[\"right_shift\"]")))
    check(config.rules.count == 4, "apps and except of the same app, different sides: no overlap")
} catch {
    check(false, "no overlap: \(error)")
}

// MARK: reference configuration config.json

let config: Config
do {
    config = try ConfigParser.parse(try Data(contentsOf: URL(fileURLWithPath: "config.json")))
} catch {
    print("FAIL: config.json: \(error)")
    exit(1)
}
check(config.rules.count == 24, "24 keyboard rules")
check(config.mouseButtons.isEmpty, "no mouse rules in the reference configuration")
check(config.usesCapsLock, "Caps Lock is used")
check(config.inputSources.map { $0.id } == ["com.apple.keylayout.Russian", "com.apple.keylayout.US"], "action input sources")
check(Set(config.languages.map { $0.language }) == ["en", "ru"], "condition languages")

let rdc = "com.microsoft.rdc.macos"
let terminal = "com.apple.Terminal"
let iterm = "com.googlecode.iterm2"
let app = "com.apple.TextEdit"

let lShift = Modifier.leftShift.bits, rShift = Modifier.rightShift.bits
let lControl = Modifier.leftControl.bits, rControl = Modifier.rightControl.bits
let lOption = Modifier.leftOption.bits, lCommand = Modifier.leftCommand.bits
let fn = Flag.function, arrow = Flag.numericPad | Flag.function
let alphaShift: UInt64 = 0x0001_0000

let remapper = Remapper(config: config)
var selected: [String] = []

func press(_ phase: Phase, _ key: String, _ flags: UInt64, app: String? = app, language: String? = "en") -> Outcome {
    remapper.handle(phase: phase, code: Keys.byName[key]!.code, flags: flags,
                    context: Context(app: app, language: language)) { selected.append($0) }
}

/// Press, autorepeat and release give one result; release ends the hold.
func stroke(_ name: String, _ key: String, _ flags: UInt64, app: String? = app, language: String? = "en", expect: Outcome) {
    check(press(.down, key, flags, app: app, language: language) == expect, "\(name): press")
    check(press(.autoRepeat, key, flags, app: app, language: language) == expect, "\(name): autorepeat")
    check(press(.up, key, flags, app: app, language: language) == expect, "\(name): release")
    check(press(.up, key, flags, app: app, language: language) == .pass, "\(name): second release")
}

func code(_ key: String) -> UInt16 { Keys.byName[key]!.code }

// Caps Lock: EN ↔ RU with any modifiers, repeated presses, no reselection on autorepeat.
selected = []
check(press(.down, "caps_lock", fn) == .drop && selected == ["com.apple.keylayout.Russian"], "Caps EN → Russian")
check(press(.autoRepeat, "caps_lock", fn) == .drop && selected.count == 1, "Caps autorepeat without selection")
check(press(.up, "caps_lock", fn, language: "ru") == .drop, "Caps release after the input source change")
check(press(.down, "caps_lock", fn, language: "ru") == .drop && selected.last == "com.apple.keylayout.US", "Caps RU → US")
_ = press(.up, "caps_lock", fn)
check(press(.down, "caps_lock", fn | lCommand | rShift | alphaShift) == .drop && selected.last == "com.apple.keylayout.Russian", "Caps with any modifiers")
_ = press(.up, "caps_lock", fn)
check(press(.down, "caps_lock", fn, language: "de") == .pass, "Caps in another input source passes")
_ = press(.up, "caps_lock", fn)
check(press(.down, "caps_lock", fn, app: nil) == .drop, "Caps without an active app")
_ = press(.up, "caps_lock", fn, app: nil)
check(selected.count == 4, "Caps: exactly four selections")

// Caps Lock in Windows App: left Option, then left Shift; released in reverse order.
let altShiftDown = Outcome.post([ModifierEvent(code: 58, flags: lOption), ModifierEvent(code: 56, flags: lOption | lShift)])
let altShiftUp = Outcome.post([ModifierEvent(code: 56, flags: lOption), ModifierEvent(code: 58, flags: 0)])
selected = []
check(press(.down, "caps_lock", fn, app: rdc) == altShiftDown, "Windows App: Caps → Option+Shift")
check(press(.autoRepeat, "caps_lock", fn, app: rdc) == .drop, "Windows App: autorepeat dropped")
check(press(.up, "caps_lock", fn, app: rdc, language: "ru") == altShiftUp, "Windows App: release")
check(press(.down, "caps_lock", fn | lCommand, app: rdc, language: "ru") == altShiftDown, "Windows App: Caps with a modifier, RU")
check(remapper.reset() == Release(modifiers: [ModifierEvent(code: 56, flags: lOption), ModifierEvent(code: 58, flags: 0)]), "reset releases synthetic modifiers")
check(press(.up, "caps_lock", fn, app: rdc) == .pass, "no hold after reset")
check(selected.isEmpty, "Windows App: no input source selected")

// RU punctuation.
stroke("RU slash → right Shift+7", "slash", 0, language: "ru", expect: .replace(code: code("7"), flags: rShift))
stroke("EN slash passes", "slash", 0, expect: .pass)
stroke("RU slash in Windows App passes", "slash", 0, app: rdc, language: "ru", expect: .pass)
stroke("RU left Shift+slash passes", "slash", lShift, language: "ru", expect: .pass)
stroke("RU right Shift+slash → right Shift+6", "slash", rShift, language: "ru", expect: .replace(code: code("6"), flags: rShift))
stroke("RU right Shift+7 → right Shift+slash", "7", rShift, language: "ru", expect: .replace(code: code("slash"), flags: rShift))
stroke("RU left Shift+7 passes", "7", lShift, language: "ru", expect: .pass)
stroke("EN right Shift+7 passes", "7", rShift, expect: .pass)
stroke("RU right Shift+Ctrl+7 passes", "7", rShift | lControl, language: "ru", expect: .pass)
stroke("RU grave → non_us_pound", "grave_accent_and_tilde", 0, language: "ru", expect: .replace(code: 42, flags: 0))
stroke("EN grave unchanged", "grave_accent_and_tilde", 0, expect: .pass)
stroke("RU Shift+grave passes", "grave_accent_and_tilde", lShift, language: "ru", expect: .pass)
stroke("RU left Shift+3 → Option+3", "3", lShift, language: "ru", expect: .replace(code: code("3"), flags: lOption))
stroke("RU right Shift+3 → Option+3", "3", rShift, language: "ru", expect: .replace(code: code("3"), flags: lOption))
stroke("RU both Shift+3 → Option+3", "3", lShift | rShift, language: "ru", expect: .replace(code: code("3"), flags: lOption))
stroke("RU 3 without Shift passes", "3", 0, language: "ru", expect: .pass)
stroke("RU Ctrl+Shift+3 passes", "3", lShift | lControl, language: "ru", expect: .pass)
stroke("EN Shift+3 passes", "3", lShift, expect: .pass)
stroke("RU Shift+3 in Windows App passes", "3", lShift, app: rdc, language: "ru", expect: .pass)

// Navigation.
stroke("Page Down → Option+Page Down", "page_down", fn, expect: .replace(code: code("page_down"), flags: fn | lOption))
stroke("Page Up → Option+Page Up", "page_up", fn, language: "ru", expect: .replace(code: code("page_up"), flags: fn | lOption))
stroke("Shift+Page Down passes", "page_down", fn | lShift, expect: .pass)
stroke("Page Up in Windows App passes", "page_up", fn, app: rdc, expect: .pass)
stroke("Home → Command+←", "home", fn, expect: .replace(code: code("left_arrow"), flags: arrow | lCommand))
stroke("End → Command+→", "end", fn, expect: .replace(code: code("right_arrow"), flags: arrow | lCommand))
stroke("left Shift+End → Shift+Command+→", "end", fn | lShift, expect: .replace(code: code("right_arrow"), flags: arrow | lShift | lCommand))
stroke("right Shift+End passes", "end", fn | rShift, expect: .pass)
stroke("Home in Windows App passes", "home", fn, app: rdc, expect: .pass)
stroke("Home with the Caps Lock state", "home", fn | alphaShift, expect: .replace(code: code("left_arrow"), flags: arrow | lCommand | alphaShift))
stroke("Home without the Fn flag", "home", 0, expect: .replace(code: code("left_arrow"), flags: arrow | lCommand))

// Ctrl.
for letter in ["c", "v", "s", "f", "h", "z", "a", "x"] {
    stroke("left Ctrl+\(letter)", letter, lControl, expect: .replace(code: code(letter), flags: lCommand))
    stroke("right Ctrl+\(letter) passes", letter, rControl, expect: .pass)
    stroke("left Ctrl+Shift+\(letter) passes", letter, lControl | lShift, expect: .pass)
    stroke("Fn+Ctrl+\(letter) passes", letter, lControl | fn, expect: .pass)
    stroke("Ctrl+\(letter) in Windows App passes", letter, lControl, app: rdc, expect: .pass)
    let terminalExpect: Outcome = ["c", "z", "x"].contains(letter) ? .pass : .replace(code: code(letter), flags: lCommand)
    stroke("Ctrl+\(letter) in Terminal", letter, lControl, app: terminal, expect: terminalExpect)
    stroke("Ctrl+\(letter) in iTerm2", letter, lControl, app: iterm, language: "ru", expect: terminalExpect)
}
stroke("left Ctrl+Y → Command+Shift+Z", "y", lControl, expect: .replace(code: code("z"), flags: lCommand | lShift))
stroke("Ctrl+Y in Terminal → Command+Shift+Z", "y", lControl, app: terminal, expect: .replace(code: code("z"), flags: lCommand | lShift))
stroke("Ctrl+Y in Windows App passes", "y", lControl, app: rdc, expect: .pass)

// Additions beyond the Karabiner profile: Shift+Delete → Command+X, Shift+Insert → Command+V.
let help = Flag.help
let cut = Outcome.replace(code: code("x"), flags: lCommand), paste = Outcome.replace(code: code("v"), flags: lCommand)
stroke("left Shift+Delete → Command+X", "delete_forward", fn | lShift, expect: cut)
stroke("right Shift+Delete → Command+X", "delete_forward", fn | rShift, language: "ru", expect: cut)
stroke("both Shift+Delete → Command+X", "delete_forward", fn | lShift | rShift, expect: cut)
stroke("Shift+Delete without the Fn flag", "delete_forward", lShift, expect: cut)
stroke("Shift+Delete in Windows App passes", "delete_forward", fn | lShift, app: rdc, expect: .pass)
stroke("Shift+Delete in Terminal passes", "delete_forward", fn | lShift, app: terminal, expect: .pass)
stroke("Shift+Delete in iTerm2 passes", "delete_forward", fn | rShift, app: iterm, expect: .pass)
stroke("Delete without Shift passes", "delete_forward", fn, expect: .pass)
stroke("Ctrl+Shift+Delete passes", "delete_forward", fn | lShift | lControl, expect: .pass)
stroke("Command+Shift+Delete passes", "delete_forward", fn | rShift | lCommand, expect: .pass)
stroke("Ctrl+Delete passes", "delete_forward", fn | lControl, expect: .pass)
stroke("Shift+Backspace passes", "delete_or_backspace", lShift, expect: .pass)
stroke("left Shift+Insert → Command+V", "insert", help | fn | lShift, expect: paste)
stroke("right Shift+Insert → Command+V", "insert", help | fn | rShift, language: "ru", expect: paste)
stroke("both Shift+Insert → Command+V", "insert", help | lShift | rShift, expect: paste)
stroke("Shift+Insert without intrinsic flags", "insert", lShift, expect: paste)
stroke("Shift+Insert in Terminal → Command+V", "insert", help | fn | lShift, app: terminal, expect: paste)
stroke("Shift+Insert in iTerm2 → Command+V", "insert", help | fn | rShift, app: iterm, expect: paste)
stroke("Shift+Insert in Windows App passes", "insert", help | fn | lShift, app: rdc, expect: .pass)
stroke("Insert without Shift passes", "insert", help | fn, expect: .pass)
stroke("Option+Shift+Insert passes", "insert", help | fn | lShift | lOption, expect: .pass)
stroke("Ctrl+Insert passes", "insert", help | fn | lControl, expect: .pass)
stroke("Shift+Help on a letter passes", "v", lShift | help, expect: .pass)
stroke("Ctrl+B has no rule", "b", lControl, expect: .pass)
stroke("unsided modifier passes", "c", Flag.control, expect: .pass)

// The press decision holds until release across app and input source changes.
check(press(.down, "home", fn) == .replace(code: code("left_arrow"), flags: arrow | lCommand), "Home pressed")
check(press(.up, "home", fn, app: rdc, language: "ru") == .replace(code: code("left_arrow"), flags: arrow | lCommand), "Home released in another app")
check(press(.down, "home", fn, app: rdc) == .pass, "Home pressed in Windows App")
check(press(.up, "home", fn) == .pass, "Home released after leaving Windows App")
check(press(.down, "slash", 0, language: "ru") == .replace(code: code("7"), flags: rShift), "slash pressed in RU")
check(press(.up, "slash", 0, language: "en") == .replace(code: code("7"), flags: rShift), "slash released after switching to EN")

// Fully excluded app.
do {
    let excluded = Remapper(config: try parse(rules(rule("a", "[]", to: "\"key\": {\"key\": \"b\", \"modifiers\": []}"),
        mouse: "{\"vendor_id\": 1, \"product_id\": 2, \"from\": \"button5\", \"to\": \"button3\"}")))
    let context = Context(app: "com.example.excluded", language: "en")
    check(excluded.handle(phase: .down, code: 0, flags: 0, context: context) { _ in } == .pass, "fully excluded app")
    check(excluded.handleMouse(phase: .down, button: 4, context: context) { _ in true } == nil, "mouse in an excluded app")
    check(excluded.handleMouse(phase: .down, button: 4, context: Context(app: "p", language: nil)) { _ in true } == 2, "mouse in another app")
} catch {
    check(false, "exclusion: \(error)")
}

// The earlier 24 + 1 form of the configuration: the same keyboard rules plus an example mouse rule.
let exampleMouse: [String: Any] = ["vendor_id": 1133, "product_id": 45083, "from": "button5", "to": "button3"]
var withMouseJSON = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "config.json"))) as! [String: Any]
withMouseJSON["mouse_buttons"] = [exampleMouse]
let withMouse = try! ConfigParser.parse(try! JSONSerialization.data(withJSONObject: withMouseJSON))
check(withMouse.rules == config.rules, "24 + 1: keyboard rules unchanged")
check(withMouse.mouseButtons == [MouseRule(vendorID: 1133, productID: 45083, from: 5, to: 3)], "24 + 1: mouse rule")
let mouseRemapper = Remapper(config: withMouse)

// Mouse: only button5 of the given device; the press decision holds through drag and release.
func mouse(_ phase: MousePhase, _ button: Int, _ pressedOn: (MouseRule) -> Bool) -> Int? {
    mouseRemapper.handleMouse(phase: phase, button: button, context: Context(app: app, language: "en"), pressedOn: pressedOn)
}
func onDevice(_ pressed: Bool) -> (MouseRule) -> Bool {
    { rule in pressed && rule.vendorID == 1133 && rule.productID == 45083 }
}
check(mouse(.down, 4, onDevice(true)) == 2, "device button5 → button3")
check(mouse(.dragged, 4, onDevice(false)) == 2, "button3 drag")
check(mouse(.up, 4, onDevice(false)) == 2, "button3 release")
check(mouse(.dragged, 4, onDevice(true)) == nil, "no hold after release")
check(mouse(.down, 4, onDevice(false)) == nil, "button5 of another device passes")
check(mouse(.dragged, 4, onDevice(true)) == nil, "drag of another device passes")
check(mouse(.up, 4, onDevice(true)) == nil, "release of another device passes")
check(mouse(.down, 4, onDevice(true)) == 2 && mouseRemapper.reset() == Release(buttons: [2]), "reset releases the remapped button")
check(mouse(.up, 4, onDevice(false)) == nil, "after reset the button release passes as is")
check(mouse(.down, 3, onDevice(true)) == nil, "button4 passes")
_ = mouse(.up, 3, onDevice(true))
check(mouseRemapper.handleMouse(phase: .down, button: 4, context: Context(app: "com.example.excluded", language: "en"), pressedOn: onDevice(true)) == 2, "mouse outside the configuration's exclusions")
_ = mouse(.up, 4, onDevice(true))
check(mouseRemapper.buttons == 6, "button counter")
check(remapper.buttons == 0, "keyboard-only configuration remaps no buttons")
check(mouse(.down, 4, onDevice(true)) == 2 && mouseRemapper.holdsButtons, "held remapped button is tracked")
mouseRemapper.replace(config: config)
check(mouse(.dragged, 4, onDevice(false)) == 2 && mouse(.up, 4, onDevice(false)) == 2 && !mouseRemapper.holdsButtons,
      "removing mouse rules keeps the held button until release")
check(mouse(.down, 4, onDevice(true)) == nil && !mouseRemapper.holdsButtons, "without mouse rules the button passes")
mouseRemapper.replace(config: withMouse)
check(mouse(.up, 4, onDevice(true)) == nil && !mouseRemapper.holdsButtons,
      "mouse rules added while an unremapped button is held: its release passes")
check(mouse(.down, 4, onDevice(true)) == 2 && mouse(.up, 4, onDevice(false)) == 2, "mouse rules added back apply")

// UserKeyMapping: the original value is restored in full; external changes made while running are kept.
let caps = CapsLockRemap.entry
let other = KeyMappingEntry(source: 0x7_0000_0004, target: 0x7_0000_0005)
let added = KeyMappingEntry(source: 0x7_0000_0006, target: 0x7_0000_0007)
let ownCaps = KeyMappingEntry(source: caps.source, target: 0x7_0000_00E0)
check(CapsLockRemap.applied([]) == [caps], "empty original: only F18")
check(CapsLockRemap.restored(current: [caps], original: []) == [], "empty original is restored empty")
check(CapsLockRemap.applied([other, ownCaps]) == [other, caps], "other Caps mapping replaced while running")
check(CapsLockRemap.restored(current: [other, caps], original: [other, ownCaps]) == [other, ownCaps], "original Caps mapping restored")
check(CapsLockRemap.restored(current: [other, caps, added], original: [other]) == [other, added], "externally added entry kept")
check(CapsLockRemap.restored(current: [caps], original: [other]) == [], "externally removed entry is not restored")
check(CapsLockRemap.restored(current: [other, ownCaps], original: [other]) == nil, "our entry replaced externally: leave it")
check(CapsLockRemap.restored(current: [], original: [other]) == nil, "value cleared externally: leave it")
check(CapsLockRemap.restored(current: CapsLockRemap.applied([caps]), original: [caps]) == [caps], "F18 mapping set before start is kept")

// MARK: key dictionary

/// kVK_* from the macOS SDK (HIToolbox/Events.h).
let sdk: [(String, UInt16)] = [
    ("ANSI_A", 0x00),
    ("ANSI_S", 0x01),
    ("ANSI_D", 0x02),
    ("ANSI_F", 0x03),
    ("ANSI_H", 0x04),
    ("ANSI_G", 0x05),
    ("ANSI_Z", 0x06),
    ("ANSI_X", 0x07),
    ("ANSI_C", 0x08),
    ("ANSI_V", 0x09),
    ("ANSI_B", 0x0B),
    ("ANSI_Q", 0x0C),
    ("ANSI_W", 0x0D),
    ("ANSI_E", 0x0E),
    ("ANSI_R", 0x0F),
    ("ANSI_Y", 0x10),
    ("ANSI_T", 0x11),
    ("ANSI_1", 0x12),
    ("ANSI_2", 0x13),
    ("ANSI_3", 0x14),
    ("ANSI_4", 0x15),
    ("ANSI_6", 0x16),
    ("ANSI_5", 0x17),
    ("ANSI_Equal", 0x18),
    ("ANSI_9", 0x19),
    ("ANSI_7", 0x1A),
    ("ANSI_Minus", 0x1B),
    ("ANSI_8", 0x1C),
    ("ANSI_0", 0x1D),
    ("ANSI_RightBracket", 0x1E),
    ("ANSI_O", 0x1F),
    ("ANSI_U", 0x20),
    ("ANSI_LeftBracket", 0x21),
    ("ANSI_I", 0x22),
    ("ANSI_P", 0x23),
    ("ANSI_L", 0x25),
    ("ANSI_J", 0x26),
    ("ANSI_Quote", 0x27),
    ("ANSI_K", 0x28),
    ("ANSI_Semicolon", 0x29),
    ("ANSI_Backslash", 0x2A),
    ("ANSI_Comma", 0x2B),
    ("ANSI_Slash", 0x2C),
    ("ANSI_N", 0x2D),
    ("ANSI_M", 0x2E),
    ("ANSI_Period", 0x2F),
    ("ANSI_Grave", 0x32),
    ("ANSI_KeypadDecimal", 0x41),
    ("ANSI_KeypadMultiply", 0x43),
    ("ANSI_KeypadPlus", 0x45),
    ("ANSI_KeypadClear", 0x47),
    ("ANSI_KeypadDivide", 0x4B),
    ("ANSI_KeypadEnter", 0x4C),
    ("ANSI_KeypadMinus", 0x4E),
    ("ANSI_KeypadEquals", 0x51),
    ("ANSI_Keypad0", 0x52),
    ("ANSI_Keypad1", 0x53),
    ("ANSI_Keypad2", 0x54),
    ("ANSI_Keypad3", 0x55),
    ("ANSI_Keypad4", 0x56),
    ("ANSI_Keypad5", 0x57),
    ("ANSI_Keypad6", 0x58),
    ("ANSI_Keypad7", 0x59),
    ("ANSI_Keypad8", 0x5B),
    ("ANSI_Keypad9", 0x5C),
    ("Return", 0x24),
    ("Tab", 0x30),
    ("Space", 0x31),
    ("Delete", 0x33),
    ("Escape", 0x35),
    ("Command", 0x37),
    ("Shift", 0x38),
    ("CapsLock", 0x39),
    ("Option", 0x3A),
    ("Control", 0x3B),
    ("RightCommand", 0x36),
    ("RightShift", 0x3C),
    ("RightOption", 0x3D),
    ("RightControl", 0x3E),
    ("Function", 0x3F),
    ("F17", 0x40),
    ("VolumeUp", 0x48),
    ("VolumeDown", 0x49),
    ("Mute", 0x4A),
    ("F18", 0x4F),
    ("F19", 0x50),
    ("F20", 0x5A),
    ("F5", 0x60),
    ("F6", 0x61),
    ("F7", 0x62),
    ("F3", 0x63),
    ("F8", 0x64),
    ("F9", 0x65),
    ("F11", 0x67),
    ("F13", 0x69),
    ("F16", 0x6A),
    ("F14", 0x6B),
    ("F10", 0x6D),
    ("ContextualMenu", 0x6E),
    ("F12", 0x6F),
    ("F15", 0x71),
    ("Help", 0x72),
    ("Home", 0x73),
    ("PageUp", 0x74),
    ("ForwardDelete", 0x75),
    ("F4", 0x76),
    ("End", 0x77),
    ("F2", 0x78),
    ("PageDown", 0x79),
    ("F1", 0x7A),
    ("LeftArrow", 0x7B),
    ("RightArrow", 0x7C),
    ("DownArrow", 0x7D),
    ("UpArrow", 0x7E),
    ("ISO_Section", 0x0A),
    ("JIS_Yen", 0x5D),
    ("JIS_Underscore", 0x5E),
    ("JIS_KeypadComma", 0x5F),
    ("JIS_Eisu", 0x66),
    ("JIS_Kana", 0x68)
]
check(sdk.count == 120, "SDK table: 120 codes")
let sdkCodes = Set(sdk.map { $0.1 })
for (name, sdkCode) in sdk {
    let covered = Keys.all.contains { $0.code == sdkCode } || Modifier.allCases.contains { $0.keyCode == sdkCode }
        || Keys.unsupported.contains { $0.code == sdkCode }
    check(covered, "kVK_\(name) 0x\(String(sdkCode, radix: 16)) covered")
}
for key in Keys.all { check(sdkCodes.contains(key.code), "\(key.name): code is in the SDK") }
for modifier in Modifier.allCases { check(sdkCodes.contains(modifier.keyCode), "\(modifier.rawValue): code is in the SDK") }
let names = Keys.all.flatMap { [$0.name] + $0.aliases }
check(Set(names).count == names.count && Keys.byName.count == names.count, "names and aliases are unique")
check(Set(names).isDisjoint(with: Modifier.allCases.map { $0.rawValue } + ModifierClass.allCases.map { $0.rawValue }),
      "key names differ from modifiers")
let shared = Dictionary(grouping: Keys.all, by: { $0.code }).values.filter { $0.count > 1 }.map { Set($0.map { $0.name }) }
check(shared == [["caps_lock", "f18"]], "only caps_lock and f18 share a code: \(shared)")
check(Keys.byName["insert"]?.code == 0x72 && Keys.byName["help"]?.code == 0x72, "insert is an alias of help")
check(Keys.byName["non_us_pound"]?.code == 0x2A, "non_us_pound is an alias of backslash")
check(Keys.byName["space"] == nil && Keys.byName["spacebar"]?.code == 0x31, "space is spacebar")
for number in 1...20 { check(Keys.byName["f\(number)"]?.intrinsic == Flag.function, "f\(number): intrinsic fn flag") }
for name in ["keypad_0", "keypad_9", "keypad_enter", "keypad_num_lock", "keypad_comma"] {
    check(Keys.byName[name]?.intrinsic == Flag.numericPad, "\(name): intrinsic keypad flag")
}
check(Keys.byName["left_arrow"]?.intrinsic == Flag.numericPad | Flag.function, "arrow: keypad and fn")
check(Keys.byName["help"]?.intrinsic == Flag.help | Flag.function, "help: help and fn")

// KEYS.md is generated from the table.
let keysFile = (try? String(contentsOfFile: "KEYS.md", encoding: .utf8)) ?? ""
check(keysFile == Trace.reference, "KEYS.md matches the table")
if keysFile != Trace.reference { print("--- expected KEYS.md ---\n\(Trace.reference)--- end ---") }

// Intrinsic flags in input and output.
func single(_ from: String, _ to: String) -> Remapper {
    Remapper(config: try! parse(rules(rule(from, "[]", to: "\"key\": {\"key\": \"\(to)\", \"modifiers\": []}"))))
}
func one(_ r: Remapper, _ key: String, _ flags: UInt64) -> Outcome {
    r.handle(phase: .down, code: Keys.byName[key]!.code, flags: flags, context: Context(app: app, language: "en")) { _ in }
}
check(one(single("f5", "a"), "f5", fn) == .replace(code: 0x00, flags: 0), "F5 → a: fn cleared")
check(one(single("f5", "a"), "f5", 0) == .replace(code: 0x00, flags: 0), "F5 without fn matches")
check(one(single("a", "f5"), "a", 0) == .replace(code: 0x60, flags: fn), "a → F5: fn set")
check(one(single("a", "f5"), "a", fn) == .pass, "fn on a letter is extra")
check(one(single("keypad_1", "1"), "keypad_1", Flag.numericPad) == .replace(code: 0x12, flags: 0), "keypad_1 → 1: keypad cleared")
check(one(single("1", "keypad_1"), "1", Flag.numericPad) == .pass, "keypad on a digit is extra")
check(one(single("1", "keypad_1"), "1", alphaShift) == .replace(code: 0x53, flags: Flag.numericPad | alphaShift), "1 → keypad_1: keypad set")
check(one(single("help", "home"), "help", Flag.help | fn) == .replace(code: 0x73, flags: fn), "help → home: help cleared")
check(one(single("japanese_kana", "spacebar"), "japanese_kana", 0) == .replace(code: 0x31, flags: 0), "JIS")
check(one(single("non_us_backslash", "grave_accent_and_tilde"), "non_us_backslash", 0) == .replace(code: 0x32, flags: 0), "ISO")

// Dictionary limits in the configuration.
expectError(rules(rule("left_shift", "[]")), "$.rules[0].from.key", "modifier as an input key")
expectError(rules(rule("shift", "[]")), "$.rules[0].from.key", "modifier class as an input key")
expectError(rules(rule("fn", "[]")), "$.rules[0].from.key", "fn is not supported")
expectError(rules(rule("a", "[]", to: "\"key\": {\"key\": \"caps_lock\", \"modifiers\": []}")), "$.rules[0].key.key", "caps_lock in output")
expectError(rules(rule("caps_lock", "\"any\"", when: "{\"language\": \"en\"}") + "," + rule("a", "[]", to: "\"key\": {\"key\": \"f18\", \"modifiers\": []}")),
            "$.rules[1]", "f18 in output with Caps Lock")
expectError(rules(rule("caps_lock", "\"any\"", when: "{\"language\": \"en\"}") + "," + rule("f18", "[]", when: "{\"language\": \"ru\"}")),
            "$.rules[1]", "f18 in input with Caps Lock")
expectError(rules(rule("caps_lock", "\"any\"") + "," + rule("f18", "[]")), "$.rules[1]", "caps_lock and f18 overlap")
check((try? parse(rules(rule("f18", "[]") + "," + rule("a", "[]", to: "\"key\": {\"key\": \"f18\", \"modifiers\": []}")))) != nil, "f18 without Caps Lock is allowed")
check((try? parse(rules(rule("insert", "[\"shift\"]", to: "\"key\": {\"key\": \"non_us_pound\", \"modifiers\": []}"))))?.rules.first?.from.key.code == 0x72, "aliases in the configuration")

// Reloading the configuration keeps held keys.
do {
    let first = try parse(rules(rule("home", "[]", to: "\"key\": {\"key\": \"left_arrow\", \"modifiers\": [\"left_command\"]}")
        + "," + rule("f19", "\"any\"", to: "\"key\": {\"key\": \"left_shift\", \"modifiers\": [\"left_option\"]}")))
    let second = try parse(rules(rule("end", "[]", to: "\"key\": {\"key\": \"right_arrow\", \"modifiers\": [\"left_command\"]}")))
    let live = Remapper(config: first)
    let ctx = Context(app: app, language: "en")
    let homeOut = Outcome.replace(code: 0x7B, flags: arrow | lCommand)
    check(live.handle(phase: .down, code: 0x73, flags: fn, context: ctx) { _ in } == homeOut && live.lastRule == 0 && live.lastAction == first.rules[0].action, "before reload")
    _ = live.handle(phase: .down, code: 0x50, flags: fn, context: ctx) { _ in }
    live.replace(config: second)
    check(live.handle(phase: .autoRepeat, code: 0x73, flags: fn, context: ctx) { _ in } == homeOut, "autorepeat by the previous rule")
    check(live.handle(phase: .up, code: 0x73, flags: fn, context: ctx) { _ in } == homeOut && live.lastRule == 0, "release by the previous rule")
    check(live.handle(phase: .down, code: 0x73, flags: fn, context: ctx) { _ in } == .pass && live.lastRule == nil && live.lastAction == nil, "new press follows the new configuration")
    check(live.handle(phase: .down, code: 0x77, flags: fn, context: ctx) { _ in } == .replace(code: 0x7C, flags: arrow | lCommand), "new rule applies")
    check(live.holds(0x50) && live.holds(0x77) && !live.holds(0x73), "hold is visible by code")
    check(live.reset() == Release(modifiers: [ModifierEvent(code: 56, flags: lOption), ModifierEvent(code: 58, flags: 0)], keys: [0x7C]),
          "reset releases the previous rule's modifiers and output key")
    check(!live.holds(0x77) && live.handle(phase: .up, code: 0x77, flags: fn, context: ctx) { _ in } == .pass, "after reset the release passes as is")
    live.replace(config: .empty)
    check(live.handle(phase: .down, code: 0x77, flags: fn, context: ctx) { _ in } == .pass, "empty configuration passes everything")
} catch {
    check(false, "reload: \(error)")
}

// Diagnostic lines.
check(Trace.key(time: 1.5, phase: .down, code: 0x72, flags: Flag.help | fn | rShift, context: Context(app: "com.apple.TextEdit", language: "en"),
                rule: 23, action: nil, outcome: .replace(code: 0x09, flags: lCommand))
      == "   1.500 down help/insert 0x72 [right_shift+fn+help] | en com.apple.TextEdit | rule $.rules[23] → v 0x09 [left_command]",
      "press line")
check(Trace.key(time: 0, phase: .down, code: 0x4F, flags: fn, context: Context(app: nil, language: "en"),
                rule: 0, action: .inputSource("com.apple.keylayout.Russian"), outcome: .drop).hasSuffix("caps_lock/f18 0x4F [fn] | en ? | rule $.rules[0] → select com.apple.keylayout.Russian"),
      "input source selection line")
check(Trace.key(time: 0, phase: .up, code: 0x4F, flags: 0, context: Context(app: rdc, language: "ru"), rule: 2, action: nil,
                outcome: .post([ModifierEvent(code: 56, flags: lOption), ModifierEvent(code: 58, flags: 0)])).hasSuffix("→ left_shift↑ left_option↑"),
      "modifiers line")
check(Trace.key(time: 0, phase: .autoRepeat, code: 0x00, flags: Flag.shift, context: Context(app: app, language: "en"), rule: nil, action: nil, outcome: .pass)
      .contains("repeat a 0x00 [shift(side unknown)]"), "unsided modifier in the line")
check(Trace.mouse(time: 2, phase: .dragged, button: 4, context: Context(app: app, language: "en"), rule: 0, target: 2)
      == "   2.000 drag button5 | com.apple.TextEdit | rule $.mouse_buttons[0] → button3", "mouse line")

// Saved original mappings for restore after a crash.
let saved = [SavedMapping(service: 0x1_0000_0001, original: [other, ownCaps]), SavedMapping(service: 7, original: [])]
check((try? SavedMapping.decode(SavedMapping.encode(saved))) == saved, "state: write and read")
check((try? SavedMapping.decode(Data("{".utf8))) == nil, "state: corrupt file is an error")

// Configuration file: a regular file of the current user or root, checked on the open descriptor.
func loadError(_ path: String) -> String? {
    do {
        _ = try ConfigFile.load(path)
        return nil
    } catch {
        return "\(error)"
    }
}
let me = getuid()
let regular = mode_t(S_IFREG) | 0o644
check(ConfigFile.problem(mode: regular, owner: me, user: me) == nil, "file: own, 644 allowed")
check(ConfigFile.problem(mode: regular, owner: 0, user: me) == nil, "file: root")
check(ConfigFile.problem(mode: regular, owner: me + 1, user: me) == "owner is uid \(me + 1), not the current user (uid \(me)) or root", "file: foreign owner")
check(ConfigFile.problem(mode: mode_t(S_IFIFO) | 0o600, owner: me, user: me) == "not a regular file", "file: FIFO by mode")
check(ConfigFile.problem(mode: mode_t(S_IFDIR) | 0o700, owner: me, user: me) == "not a regular file", "file: directory by mode")
let scratch = NSTemporaryDirectory() + "picobiner-tests-\(getpid())"
try! FileManager.default.createDirectory(atPath: scratch, withIntermediateDirectories: true)
let sample = scratch + "/config.json"
check(FileManager.default.createFile(atPath: sample, contents: Data("{\"x\": 1}".utf8), attributes: [.posixPermissions: 0o644]), "file: created")
check((try? ConfigFile.load(sample)) == Data("{\"x\": 1}".utf8), "file: own 644 is read in full")
let large = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
check(FileManager.default.createFile(atPath: sample, contents: large, attributes: nil), "file: rewritten")
check((try? ConfigFile.load(sample)) == large, "file: larger than the buffer is read in full")
check(loadError(scratch + "/missing.json") == "\(scratch)/missing.json: no such file", "file: missing")
check(loadError(scratch) == "\(scratch): not a regular file", "file: directory")
let fifo = scratch + "/fifo.json"
check(mkfifo(fifo, 0o600) == 0, "file: FIFO created")
check(loadError(fifo) == "\(fifo): not a regular file", "file: FIFO rejected without blocking")
let link = scratch + "/link.json"
try! FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: fifo)
check(loadError(link) == "\(link): not a regular file", "file: link to a FIFO rejected")
check(loadError("/etc/passwd") == nil, "file: root owner is allowed")
try! FileManager.default.removeItem(atPath: scratch)

// Output with both Shift sides: the shared Shift flag stays while the other side is down.
do {
    let both = Remapper(config: try parse(rules(rule("f19", "\"any\"", to: "\"key\": {\"key\": \"right_shift\", \"modifiers\": [\"left_shift\"]}"))))
    let ctx = Context(app: app, language: "en")
    check(both.handle(phase: .down, code: 0x50, flags: fn, context: ctx) { _ in } == .post([ModifierEvent(code: 56, flags: lShift), ModifierEvent(code: 60, flags: lShift | rShift)]), "both Shift: press")
    check(both.handle(phase: .up, code: 0x50, flags: fn, context: ctx) { _ in } == .post([ModifierEvent(code: 60, flags: lShift), ModifierEvent(code: 56, flags: 0)]), "both Shift: right released, left keeps the flag")
} catch {
    check(false, "both Shift: \(error)")
}

print(failures == 0 ? "ok: \(checks) checks" : "failed \(failures) of \(checks)")
exit(failures == 0 ? 0 : 1)
