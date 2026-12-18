import Foundation

/// A HID UserKeyMapping entry: source and target usages as (page << 32) | usage.
struct KeyMappingEntry: Equatable {
    let source: UInt64
    let target: UInt64
}

/// Caps Lock → F18 on top of the keyboard's other mappings.
enum CapsLockRemap {
    static let entry = KeyMappingEntry(source: 0x7_0000_0039, target: 0x7_0000_006D)

    /// While running: the original mappings without Caps Lock, plus ours.
    static func applied(_ original: [KeyMappingEntry]) -> [KeyMappingEntry] {
        original.filter { $0.source != entry.source } + [entry]
    }

    /// After running: the current value without our entry, plus the original Caps Lock mappings.
    /// nil means our entry is gone: the value was changed externally and must not be touched.
    static func restored(current: [KeyMappingEntry], original: [KeyMappingEntry]) -> [KeyMappingEntry]? {
        guard current.contains(entry) else { return nil }
        return current.filter { $0 != entry } + original.filter { $0.source == entry.source }
    }
}

extension KeyMappingEntry: Codable {}

/// Original keyboard mappings saved to disk while F18 is set: after a crash the next start restores them.
struct SavedMapping: Codable, Equatable {
    let service: UInt64
    let original: [KeyMappingEntry]

    static func encode(_ list: [SavedMapping]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(list)
    }

    static func decode(_ data: Data) throws -> [SavedMapping] {
        try JSONDecoder().decode([SavedMapping].self, from: data)
    }
}
