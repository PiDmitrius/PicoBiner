import AppKit
import Carbon

enum Mode {
    case service
    case check
    case debug(seconds: Int)
}

struct LoadError: Error, CustomStringConvertible {
    let description: String
}

struct InputSourceTarget {
    let source: TISInputSource
    let language: String?
}

final class InputSourceObserver: NSObject {
    @objc func changed(_ notification: Notification) {
        context.language = currentInputSource()?.language
    }
}

/// Reloads on events of the directory (atomic replace, delete, create) and of the file itself (in-place write).
/// The burst of events from one save becomes one reload.
final class ConfigWatcher {
    private let path: String
    private let onChange: () -> Void
    private var directorySource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init(path: String, onChange: @escaping () -> Void) {
        self.path = path
        self.onChange = onChange
    }

    func start() -> Bool {
        guard let source = watch((path as NSString).deletingLastPathComponent, [.write, .delete, .rename]) else { return false }
        directorySource = source
        fileSource = watch(path, [.write, .extend, .delete, .rename, .attrib])
        return true
    }

    private func watch(_ target: String, _ mask: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(target, O_EVTONLY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: .main)
        source.setEventHandler { [unowned self] in self.changed() }
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }

    private func changed() {
        fileSource?.cancel()
        fileSource = watch(path, [.write, .extend, .delete, .rename, .attrib])
        pending?.cancel()
        let item = DispatchWorkItem { [unowned self] in self.onChange() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200), execute: item)
    }
}

let usage = "usage: PicoBiner [--config PATH] | --check [--config PATH] | --debug SECONDS [--config PATH]"
let maxDebugSeconds = 600
let home = FileManager.default.homeDirectoryForCurrentUser
let defaultConfigPath = home.appendingPathComponent(".config/picobiner/config.json").path
let supportPath = home.appendingPathComponent("Library/Application Support/PicoBiner").path
let lockPath = supportPath + "/lock"
/// Marker of synthetic events: the handler passes them through unchanged.
let syntheticMarker: Int64 = 0x5049_434F

var remapper = Remapper(config: .empty)
var activeTap: CFMachPort?
/// Mouse events are intercepted only while mouse rules exist or a remapped button is still held.
var mouseTap: CFMachPort?
var mouseTapSource: CFRunLoopSource?
var context = Context(app: nil, language: nil)
var targets: [String: InputSourceTarget] = [:]
var mouseRulesActive = false
var tapDisabledCount = 0
var capsPending = false
var capsRestoreDeferred = false
var lastCapsMessage: String?
var configPath = defaultConfigPath
/// Contents of the last applied configuration and the last reported load error.
var appliedConfigData: Data?
var configError: String?
var configWatcher: ConfigWatcher?
var debugStart: UInt64?
/// Presses that started in a fully excluded app: diagnostics hide them until release.
var hiddenKeys = Set<UInt16>()
var hiddenButtons = Set<Int>()
let capsCode = Keys.byName["caps_lock"]!.code
let inputSourceObserver = InputSourceObserver()
var signalSources: [DispatchSourceSignal] = []
let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy.MM.dd HH:mm:ss"
    return formatter
}()

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("PicoBiner: \(message)\n".utf8))
    exit(2)
}

/// A service status line; it never contains input events.
func log(_ message: String) {
    print("\(timeFormatter.string(from: Date())) \(message)")
}

func parseArguments(_ args: [String]) -> Mode {
    var mode: Mode?
    var path: String?
    var index = 0
    while index < args.count {
        switch args[index] {
        case "--check" where mode == nil:
            mode = .check
        case "--debug" where mode == nil && index + 1 < args.count:
            guard let seconds = Int(args[index + 1]), (1...maxDebugSeconds).contains(seconds) else {
                fail("--debug: duration must be an integer number of seconds from 1 to \(maxDebugSeconds)")
            }
            mode = .debug(seconds: seconds)
            index += 1
        case "--config" where path == nil && index + 1 < args.count:
            path = args[index + 1]
            index += 1
        default:
            fail("invalid argument \(args[index])\n\(usage)")
        }
        index += 1
    }
    if let path = path {
        guard path.hasPrefix("/") else { fail("--config: the path must be absolute") }
        configPath = path
    }
    return mode ?? .service
}

func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }

func frontmostBundleID() -> String? {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier
}

func stringProperty(_ source: TISInputSource, _ key: CFString) -> String? {
    guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
    return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
}

/// The input source's primary language: the first one in kTISPropertyInputSourceLanguages.
func language(of source: TISInputSource) -> String? {
    guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return nil }
    return (Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as! [String]).first
}

func currentInputSource() -> (id: String, language: String?)? {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let id = stringProperty(source, kTISPropertyInputSourceID) else { return nil }
    return (id: id, language: language(of: source))
}

/// Input sources enabled in the system.
func enabledInputSources() -> [TISInputSource] {
    guard let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() else { return [] }
    return list as! [TISInputSource]
}

func selectInputSource(_ id: String) {
    guard let target = targets[id] else { return }
    let status = TISSelectInputSource(target.source)
    if status != 0 {
        // The handler set the language in advance; on failure rules must see the actual input source.
        context.language = currentInputSource()?.language
        log("Input source selection failed: TISSelectInputSource \(status)")
    }
}

func capsLockIsOn() -> Bool {
    CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
}

/// Checks the configuration and the enabled input sources without applying them.
func loadConfig(_ data: Data) throws -> (Config, [String: InputSourceTarget]) {
    let config: Config
    do {
        config = try ConfigParser.parse(data)
    } catch {
        throw LoadError(description: "\(configPath): \(error)")
    }
    let enabled = enabledInputSources()
    var found: [String: InputSourceTarget] = [:]
    for reference in config.inputSources {
        guard let source = enabled.first(where: { stringProperty($0, kTISPropertyInputSourceID) == reference.id }) else {
            throw LoadError(description: "\(configPath): \(reference.location): input source \(reference.id) is not enabled")
        }
        found[reference.id] = InputSourceTarget(source: source, language: language(of: source))
    }
    let languages = Set(enabled.compactMap { language(of: $0) })
    for reference in config.languages where !languages.contains(reference.language) {
        throw LoadError(description: "\(configPath): \(reference.location): no enabled input source with language \(reference.language)")
    }
    return (config, found)
}

func describe(_ config: Config) -> String {
    "keyboard rules \(config.rules.count), mouse rules \(config.mouseButtons.count), excluded apps \(config.excludedApps.count)"
}

func reportConfigError(_ message: String) {
    if message != configError { log("Configuration error: \(message); keeping the previous one (\(describe(remapper.config)))") }
    configError = message
}

/// Applies the file if its contents differ from the applied ones; on error the previous configuration stays.
/// After an error (permissions, input sources) a file with the same bytes is checked again; the error is not logged twice.
func reloadConfig() {
    let data: Data
    do {
        data = try ConfigFile.load(configPath)
    } catch {
        reportConfigError("\(error)")
        return
    }
    if data == appliedConfigData {
        if configError != nil { log("Configuration \(configPath): readable again, unchanged") }
        configError = nil
        return
    }
    do {
        let (config, found) = try loadConfig(data)
        remapper.replace(config: config)
        targets = found
        appliedConfigData = data
        configError = nil
        log("Configuration \(configPath): \(describe(config))")
        updateCapsLockMapping()
        updateMouse()
    } catch {
        reportConfigError("\(error)")
    }
}

/// Opens the HID devices of mouse rules and keeps the mouse tap only while it is needed.
func updateMouse() {
    let rules = remapper.config.mouseButtons
    if let count = MouseDevices.open(rules) {
        mouseRulesActive = !rules.isEmpty
        if !rules.isEmpty { log("Mouse rule devices: \(count) HID interfaces found") }
    } else {
        mouseRulesActive = false
        log("Mouse rule HID devices not opened: mouse rules are not applied")
    }
    let needed = mouseRulesActive || remapper.holdsButtons
    if needed && mouseTap == nil {
        guard let tap = createActiveTap(remapCallback, types: mouseEvents) else {
            mouseRulesActive = false
            log("Mouse event tap not created: mouse rules are not applied")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        mouseTap = tap
        mouseTapSource = source
    } else if !needed, let tap = mouseTap {
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source = mouseTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        mouseTap = nil
        mouseTapSource = nil
    }
}

func reportCaps(_ message: String) {
    if message != lastCapsMessage { log(message) }
    lastCapsMessage = message
}

/// Caps Lock stays remapped while the configuration needs it and the active app is not fully excluded.
/// While the case lock is on, the remapping waits until it is off: otherwise nothing could turn it off.
func updateCapsLockMapping() {
    capsPending = false
    guard remapper.config.usesCapsLock && !remapper.isExcluded(context) else {
        // A held Caps Lock is released as F18 by its rule; the mapping is removed after the release.
        capsRestoreDeferred = CapsLockMapping.isApplied && remapper.holds(capsCode)
        if CapsLockMapping.isApplied && !capsRestoreDeferred {
            let errors = CapsLockMapping.restoreAll()
            reportCaps(errors.isEmpty ? "Caps Lock restored" : "Caps Lock restore error: \(errors.joined(separator: "; "))")
        }
        return
    }
    if capsLockIsOn() {
        capsPending = true
        reportCaps("Caps Lock is on: the F18 remapping waits until it is off")
        return
    }
    let errors = CapsLockMapping.applyMissing()
    if !errors.isEmpty {
        reportCaps("Caps Lock: \(errors.joined(separator: "; "))")
    } else if CapsLockMapping.isApplied {
        reportCaps("Caps Lock remapped to F18")
    }
}

func printEnvironment() {
    let source = currentInputSource()
    print("Bundle: \(Bundle.main.bundleIdentifier ?? "none, running outside PicoBiner.app")")
    print("Accessibility (AXIsProcessTrusted): \(yesNo(AXIsProcessTrusted()))")
    print("Input Monitoring (CGPreflightListenEventAccess): \(yesNo(CGPreflightListenEventAccess()))")
    print("Event posting (CGPreflightPostEventAccess): \(yesNo(CGPreflightPostEventAccess()))")
    print("Secure input (IsSecureEventInputEnabled): \(yesNo(IsSecureEventInputEnabled()))")
    print("Caps Lock on: \(yesNo(capsLockIsOn()))")
    print("UserKeyMapping: \(CapsLockMapping.status)")
    print("Active app: \(frontmostBundleID() ?? "none")")
    print("Input source: \(source?.id ?? "none") (\(source?.language ?? "language unknown"))")
}

let keyboardEvents: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
let mouseEvents: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged]

func createActiveTap(_ callback: CGEventTapCallBack, types: [CGEventType]) -> CFMachPort? {
    let mask = types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << CGEventMask($1.rawValue) }
    return CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                             eventsOfInterest: mask, callback: callback, userInfo: nil)
}

/// One instance per session; nil means the lock is taken.
func takeLock() -> Int32? {
    do {
        try FileManager.default.createDirectory(atPath: supportPath, withIntermediateDirectories: true)
    } catch {
        fail("\(supportPath): \(error.localizedDescription)")
    }
    let fd = open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    guard fd >= 0 else { fail("\(lockPath): \(String(cString: strerror(errno)))") }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        close(fd)
        return nil
    }
    return fd
}

func modifierEvent(_ modifier: ModifierEvent, source: CGEventSource?) -> CGEvent? {
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(modifier.code), keyDown: true) else { return nil }
    event.type = .flagsChanged
    event.flags = CGEventFlags(rawValue: modifier.flags)
    event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
    return event
}

/// Releases what rules hold, outside the handler (sleep, tap disabled, exit): modifiers, keys, buttons.
func releaseHeld() {
    let release = remapper.reset()
    for modifier in release.modifiers {
        modifierEvent(modifier, source: nil)?.post(tap: .cgSessionEventTap)
    }
    for code in release.keys {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false) else { continue }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        event.post(tap: .cgSessionEventTap)
    }
    let location = CGEvent(source: nil)?.location ?? .zero
    for button in release.buttons {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: location,
                                  mouseButton: .center) else { continue }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        event.post(tap: .cgSessionEventTap)
    }
    if mouseTap != nil && !mouseRulesActive { DispatchQueue.main.async { updateMouse() } }
}

/// Tracks presses in an excluded app; true means diagnostics do not show the event.
func hidden<T: Hashable>(_ set: inout Set<T>, _ item: T, down: Bool, up: Bool) -> Bool {
    if down {
        if remapper.isExcluded(context) { set.insert(item) } else { set.remove(item) }
    }
    let result = set.contains(item)
    if up { set.remove(item) }
    return result
}

/// A diagnostic line is printed after the handler returns so that output does not delay the event.
func trace(hidden: Bool, _ line: @escaping (Double) -> String) {
    guard let start = debugStart, !hidden, !remapper.isExcluded(context) else { return }
    let time = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    DispatchQueue.main.async { print(line(time)) }
}

let passCallback: CGEventTapCallBack = { _, _, event, _ in
    Unmanaged.passUnretained(event)
}

let remapCallback: CGEventTapCallBack = { proxy, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        tapDisabledCount += 1
        releaseHeld()
        for tap in [activeTap, mouseTap].compactMap({ $0 }) { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if event.getIntegerValueField(.eventSourceUserData) == syntheticMarker {
        return Unmanaged.passUnretained(event)
    }
    switch type {
    case .flagsChanged:
        if capsPending && !event.flags.contains(.maskAlphaShift) {
            DispatchQueue.main.async { updateCapsLockMapping() }
        }
        return Unmanaged.passUnretained(event)
    case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
        let phase: MousePhase = type == .otherMouseDown ? .down : type == .otherMouseUp ? .up : .dragged
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let pressedOn: (MouseRule) -> Bool = { mouseRulesActive && MouseDevices.isPressed($0) }
        let target = remapper.handleMouse(phase: phase, button: button, context: context, pressedOn: pressedOn)
        if let target = target {
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(target))
        }
        let rule = remapper.lastRule, where_ = context
        let hide = hidden(&hiddenButtons, button, down: phase == .down, up: phase == .up)
        trace(hidden: hide) { Trace.mouse(time: $0, phase: phase, button: button, context: where_, rule: rule, target: target) }
        if phase == .up && !mouseRulesActive && !remapper.holdsButtons { DispatchQueue.main.async { updateMouse() } }
        return Unmanaged.passUnretained(event)
    case .keyDown, .keyUp:
        break
    default:
        return Unmanaged.passUnretained(event)
    }
    let phase: Phase = type == .keyUp ? .up : event.getIntegerValueField(.keyboardEventAutorepeat) != 0 ? .autoRepeat : .down
    let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    let flags = event.flags.rawValue
    let where_ = context
    let outcome = remapper.handle(phase: phase, code: code, flags: flags, context: context) { id in
        // The next press must see the new input source without waiting for the TIS notification.
        context.language = targets[id]?.language
        DispatchQueue.main.async { selectInputSource(id) }
    }
    if code == capsCode && phase == .up && capsRestoreDeferred { DispatchQueue.main.async { updateCapsLockMapping() } }
    let rule = remapper.lastRule, action = remapper.lastAction
    let hide = hidden(&hiddenKeys, code, down: phase == .down, up: phase == .up)
    trace(hidden: hide) { Trace.key(time: $0, phase: phase, code: code, flags: flags, context: where_, rule: rule, action: action, outcome: outcome) }
    switch outcome {
    case .pass:
        return Unmanaged.passUnretained(event)
    case .drop:
        return nil
    case .post(let modifiers):
        let source = CGEventSource(event: event)
        for modifier in modifiers {
            modifierEvent(modifier, source: source)?.tapPostEvent(proxy)
        }
        return nil
    case .replace(let outCode, let outFlags):
        guard let out = CGEvent(keyboardEventSource: CGEventSource(event: event), virtualKey: CGKeyCode(outCode),
                                keyDown: phase != .up) else { return Unmanaged.passUnretained(event) }
        out.flags = CGEventFlags(rawValue: outFlags)
        out.timestamp = event.timestamp
        out.setIntegerValueField(.keyboardEventAutorepeat, value: phase == .autoRepeat ? 1 : 0)
        out.setIntegerValueField(.keyboardEventKeyboardType, value: event.getIntegerValueField(.keyboardEventKeyboardType))
        out.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        return Unmanaged.passRetained(out)
    }
}

func finish(_ reason: String) -> Never {
    for tap in [activeTap, mouseTap].compactMap({ $0 }) { CGEvent.tapEnable(tap: tap, enable: false) }
    releaseHeld()
    if CapsLockMapping.isApplied {
        let errors = CapsLockMapping.restoreAll()
        log(errors.isEmpty ? "Caps Lock restored" : "Caps Lock restore error: \(errors.joined(separator: "; "))")
    }
    if debugStart != nil {
        print("Key events replaced: \(remapper.replaced); modifier events: \(remapper.posted); input source selections: \(remapper.selections); mouse button events: \(remapper.buttons); tap disabled by the system: \(tapDisabledCount).")
    }
    log("Exit: \(reason)")
    exit(0)
}

/// Service and diagnostics: one interception, one handler; diagnostics are time-limited and print to the terminal.
func run(debugSeconds: Int?) -> Never {
    guard takeLock() != nil else {
        fail(debugSeconds == nil ? "PicoBiner is already running in this session"
            : "PicoBiner is already running in this session; run diagnostics in place of the service: scripts/picobiner.sh debug SECONDS")
    }
    CapsLockMapping.statePath = supportPath + "/usermapping.json"
    if let errors = CapsLockMapping.recover() {
        log(errors.isEmpty ? "Caps Lock: mapping left by a crashed previous run restored"
            : "Caps Lock after a crashed previous run: \(errors.joined(separator: "; "))")
    }
    log("Start \(Bundle.main.bundleIdentifier ?? "outside PicoBiner.app")")
    context = Context(app: frontmostBundleID(), language: currentInputSource()?.language)

    guard let tap = createActiveTap(remapCallback, types: keyboardEvents) else {
        log("Active event tap not created (PicoBiner needs Accessibility and Input Monitoring): rules are not applied, input is unchanged")
        exit(1)
    }
    activeTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)

    if configPath == defaultConfigPath {
        try? FileManager.default.createDirectory(atPath: (configPath as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let watcher = ConfigWatcher(path: configPath, onChange: reloadConfig)
    if !watcher.start() { log("Configuration directory is not watched: changes apply after a restart") }
    configWatcher = watcher
    reloadConfig()
    KeyboardArrivals.watch { updateCapsLockMapping() }

    let workspace = NSWorkspace.shared.notificationCenter
    _ = workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
        context.app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        updateCapsLockMapping()
    }
    _ = workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
        releaseHeld()
    }
    _ = workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
        releaseHeld()
        updateCapsLockMapping()
    }
    // A background app without deliverImmediately receives distributed notifications late.
    DistributedNotificationCenter.default().addObserver(
        inputSourceObserver, selector: #selector(InputSourceObserver.changed(_:)),
        name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
        object: nil, suspensionBehavior: .deliverImmediately)

    for (number, name) in [(SIGINT, "SIGINT"), (SIGTERM, "SIGTERM"), (SIGHUP, "SIGHUP")] {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler { finish(name) }
        source.resume()
        signalSources.append(source)
    }
    if let seconds = debugSeconds {
        debugStart = DispatchTime.now().uptimeNanoseconds
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) { finish("\(seconds) s elapsed") }
        print("Diagnostics for \(seconds) s: presses are printed here only; excluded apps and secure input are not shown.")
    }
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
    finish("event loop stopped")
}

setvbuf(stdout, nil, _IOLBF, 0)
switch parseArguments(Array(CommandLine.arguments.dropFirst())) {
case .check:
    CapsLockMapping.statePath = supportPath + "/usermapping.json"
    printEnvironment()
    if let fd = takeLock() {
        flock(fd, LOCK_UN)
        close(fd)
        print("PicoBiner instance in this session: none")
    } else {
        print("PicoBiner instance in this session: running")
    }
    if let tap = createActiveTap(passCallback, types: keyboardEvents) {
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        print("Active event tap: available (created and closed at once)")
    } else {
        print("Active event tap: not available")
    }
    do {
        print("Configuration \(configPath): \(describe(try loadConfig(try ConfigFile.load(configPath)).0))")
    } catch {
        print("Configuration error: \(error)")
        exit(1)
    }
case .debug(let seconds):
    guard isatty(STDOUT_FILENO) != 0 else { fail("--debug prints only to an interactive terminal") }
    run(debugSeconds: seconds)
case .service:
    run(debugSeconds: nil)
}
