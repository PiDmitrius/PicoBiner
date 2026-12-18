import Foundation
import IOKit.hid
import IOKit.hidsystem

/// While running, Caps Lock is remapped to F18 through the standard HID UserKeyMapping property:
/// the system then neither locks the case nor lights the LED, and the tap gets plain press, repeat and release.
/// The value is read and written per keyboard: the system client may not return it,
/// and a blind write would overwrite other mappings. Original values are kept in statePath while F18 is set,
/// so that the next start restores them after a crash.
enum CapsLockMapping {
    private static let key = "UserKeyMapping" as CFString
    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let targetKey = "HIDKeyboardModifierMappingDst"
    private static let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    static var statePath = ""
    /// Keyboards with our mapping set or not yet restored: registry ID → original value.
    private static var applied: [UInt64: [KeyMappingEntry]] = [:]
    /// A corrupt state is never overwritten: until the file is removed, Caps Lock is not remapped.
    private static var stateCorrupt = false

    /// nil means the HID service list was not obtained, which says nothing about absent keyboards.
    private static func keyboards() -> [(id: UInt64, service: IOHIDServiceClient)]? {
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
        return services.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0,
                  let id = (IOHIDServiceClientGetRegistryID(service) as? NSNumber)?.uint64Value else { return nil }
            return (id: id, service: service)
        }
    }

    private static func name(_ service: IOHIDServiceClient) -> String {
        IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String ?? "unnamed keyboard"
    }

    /// A missing property is an empty list; nil means the value cannot be parsed and must not be written.
    private static func read(_ service: IOHIDServiceClient) -> [KeyMappingEntry]? {
        guard let value = IOHIDServiceClientCopyProperty(service, key) else { return [] }
        guard let list = value as? [[String: Any]] else { return nil }
        var entries: [KeyMappingEntry] = []
        for item in list {
            guard Set(item.keys) == [sourceKey, targetKey],
                  let source = item[sourceKey] as? NSNumber, let target = item[targetKey] as? NSNumber else { return nil }
            entries.append(KeyMappingEntry(source: source.uint64Value, target: target.uint64Value))
        }
        return entries
    }

    private static func write(_ service: IOHIDServiceClient, _ entries: [KeyMappingEntry]) -> Bool {
        let list = entries.map { [sourceKey: NSNumber(value: $0.source), targetKey: NSNumber(value: $0.target)] }
        return IOHIDServiceClientSetProperty(service, key, list as CFArray)
    }

    /// Saves the original values; an empty set removes the file.
    private static func saveState() -> String? {
        do {
            if applied.isEmpty {
                if FileManager.default.fileExists(atPath: statePath) { try FileManager.default.removeItem(atPath: statePath) }
            } else {
                let list = applied.keys.sorted().map { SavedMapping(service: $0, original: applied[$0]!) }
                try SavedMapping.encode(list).write(to: URL(fileURLWithPath: statePath), options: .atomic)
            }
            return nil
        } catch {
            return "UserKeyMapping state \(statePath) not written: \(error.localizedDescription)"
        }
    }

    static var isApplied: Bool { !applied.isEmpty }

    /// For --check: how many keyboards, how many have a readable value, and how many have F18 set.
    static var status: String {
        guard let list = keyboards() else { return "HID service list not obtained" }
        let values = list.map { read($0.service) }
        let pending = FileManager.default.fileExists(atPath: statePath) ? "; saved state pending restore" : ""
        return "keyboards \(values.count), readable \(values.compactMap { $0 }.count), Caps Lock → F18 on \(values.filter { $0?.contains(CapsLockRemap.entry) == true }.count)\(pending)"
    }

    /// Sets F18 on keyboards that do not have it yet (including ones connected later); returns errors.
    /// The original value is saved to disk before F18 is written.
    static func applyMissing() -> [String] {
        if stateCorrupt { return ["UserKeyMapping state \(statePath) is corrupt or unreadable; Caps Lock is not remapped until the file is removed"] }
        guard let list = keyboards() else { return ["HID service list not obtained; Caps Lock not remapped"] }
        var errors: [String] = []
        var touched = false
        for (id, service) in list where applied[id] == nil {
            guard let original = read(service) else {
                errors.append("UserKeyMapping of \"\(name(service))\" cannot be parsed; Caps Lock not remapped on it")
                continue
            }
            touched = true
            applied[id] = original
            if let error = saveState() {
                applied[id] = nil
                errors.append(error + "; Caps Lock not remapped")
                break
            }
            if !write(service, CapsLockRemap.applied(original)) {
                applied[id] = nil
                errors.append("UserKeyMapping of \"\(name(service))\" not written; Caps Lock not remapped on it")
            }
        }
        if touched, let error = saveState() { errors.append(error) }
        return errors
    }

    /// Returns errors and the keyboards whose restore failed: they stay tracked until the next attempt.
    /// A disconnected keyboard takes the mapping with it and an externally changed value is left alone; both are untracked.
    private static func restore(_ originals: [UInt64: [KeyMappingEntry]]) -> (errors: [String], failed: [UInt64: [KeyMappingEntry]]) {
        var errors: [String] = []
        var failed: [UInt64: [KeyMappingEntry]] = [:]
        guard let list = keyboards() else { return (["HID service list not obtained; Caps Lock not restored"], originals) }
        let present = Dictionary(list.map { ($0.id, $0.service) }, uniquingKeysWith: { first, _ in first })
        for (id, original) in originals {
            guard let service = present[id] else { continue }
            guard let current = read(service) else {
                errors.append("UserKeyMapping of \"\(name(service))\" cannot be parsed; not restored")
                failed[id] = original
                continue
            }
            guard let restored = CapsLockRemap.restored(current: current, original: original) else {
                errors.append("UserKeyMapping of \"\(name(service))\" was changed externally; left as is")
                continue
            }
            if !write(service, restored) {
                errors.append("UserKeyMapping of \"\(name(service))\" not written; not restored")
                failed[id] = original
            }
        }
        return (errors, failed)
    }

    /// Restores the original Caps Lock mappings, keeping external changes.
    static func restoreAll() -> [String] {
        let result = restore(applied)
        var errors = result.errors
        applied = result.failed
        if let error = saveState() { errors.append(error) }
        return errors
    }

    /// Restores from the state left by a crashed previous run; nil means there was no state.
    static func recover() -> [String]? {
        guard FileManager.default.fileExists(atPath: statePath) else { return nil }
        guard let data = FileManager.default.contents(atPath: statePath), let saved = try? SavedMapping.decode(data) else {
            stateCorrupt = true
            return ["UserKeyMapping state \(statePath) is corrupt or unreadable; cannot restore, file kept"]
        }
        let result = restore(Dictionary(saved.map { ($0.service, $0.original) }, uniquingKeysWith: { first, _ in first }))
        var errors = result.errors
        applied = result.failed
        if let error = saveState() { errors.append(error) }
        return errors
    }
}

/// Keyboard arrival: the handler runs immediately and again one second later, while the HID service appears.
enum KeyboardArrivals {
    private static var manager: IOHIDManager?
    fileprivate static var onArrival: () -> Void = {}

    static func watch(_ handler: @escaping () -> Void) {
        onArrival = handler
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(hid, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                                            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(hid, keyboardArrived, nil)
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        manager = hid
    }
}

private let keyboardArrived: IOHIDDeviceCallback = { _, _, _, _ in
    KeyboardArrivals.onArrival()
    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1)) { KeyboardArrivals.onArrival() }
}

/// Devices from mouse rules. The button state is read from HID at the time of the CGEvent,
/// because a CGEvent does not carry the source VID/PID.
enum MouseDevices {
    private static var manager: IOHIDManager?

    /// Needs Input Monitoring; returns the number of HID interfaces found, nil if the devices cannot be opened.
    static func open(_ rules: [MouseRule]) -> Int? {
        if let old = manager {
            IOHIDManagerClose(old, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
        if rules.isEmpty { return 0 }
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = rules.map { [kIOHIDVendorIDKey: $0.vendorID, kIOHIDProductIDKey: $0.productID] }
        IOHIDManagerSetDeviceMatchingMultiple(hid, matching as CFArray)
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        guard IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        manager = hid
        return devices().count
    }

    private static func devices() -> [IOHIDDevice] {
        guard let manager = manager, let set = IOHIDManagerCopyDevices(manager) else { return [] }
        return (set as NSSet).allObjects.map { $0 as! IOHIDDevice }
    }

    private static func intProperty(_ device: IOHIDDevice, _ key: String) -> Int? {
        IOHIDDeviceGetProperty(device, key as CFString) as? Int
    }

    static func isPressed(_ rule: MouseRule) -> Bool {
        let value = UnsafeMutablePointer<Unmanaged<IOHIDValue>>.allocate(capacity: 1)
        defer { value.deallocate() }
        let match = [kIOHIDElementUsagePageKey: kHIDPage_Button, kIOHIDElementUsageKey: rule.from] as CFDictionary
        for device in devices()
        where intProperty(device, kIOHIDVendorIDKey) == rule.vendorID && intProperty(device, kIOHIDProductIDKey) == rule.productID {
            guard let elements = IOHIDDeviceCopyMatchingElements(device, match, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] else { continue }
            for element in elements where IOHIDDeviceGetValue(device, element, value) == kIOReturnSuccess {
                if IOHIDValueGetIntegerValue(value.pointee.takeUnretainedValue()) != 0 { return true }
            }
        }
        return false
    }
}
