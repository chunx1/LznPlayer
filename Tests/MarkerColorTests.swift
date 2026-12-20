import AppKit

@main struct MarkerColorTests {
    private static let key = "com.apple.metadata:_kMDItemUserTags"

    // Read the actual on-disk color independently of URL's legacy label cache.
    private static func encodedTags(at url: URL) throws -> [String] {
        var data = [UInt8](repeating: 0, count: 4096)
        let n = getxattr(url.path, key, &data, data.count, 0, XATTR_NOFOLLOW)
        precondition(n > 0)
        let list = try PropertyListSerialization.propertyList(from: Data(data.prefix(n)), options: [], format: nil)
        return list as! [String]
    }

    static func main() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }

        let original = Data("clip payload".utf8)
        let labels = NSWorkspace.shared.fileLabels
        let colors = NSWorkspace.shared.fileLabelColors
        precondition(MarkerColor.allCases.map(\.title) == ["红色", "橙色", "黄色", "绿色", "蓝色", "紫色", "灰色"])
        precondition(MarkerColor.allCases.map(\.labelNumber) == [6, 7, 5, 2, 4, 3, 1])
        for marker in MarkerColor.allCases {
            let number = marker.labelNumber
            let name = labels[number]
            precondition(marker.color == colors[number])
            let clip = root.appendingPathComponent(".export.mp4")
            let saved = root.appendingPathComponent("\(marker.title) 素材.mp4")
            try original.write(to: clip, options: .withoutOverwriting)
            try marker.apply(to: clip)
            try marker.apply(to: clip)
            try manager.moveItem(at: clip, to: saved)
            let actual = try saved.resourceValues(forKeys: [.labelNumberKey, .tagNamesKey, .labelColorKey])
            precondition(actual.labelNumber == number && actual.tagNames == [name] && actual.labelColor == colors[number])
            let tags = try encodedTags(at: saved)
            precondition(tags == ["\(name)\n\(number)"])
            let payload = try Data(contentsOf: saved)
            precondition(payload == original)
            print(marker.title, name, number, "OK")
        }

        let legacy = root.appendingPathComponent("legacy.mp4")
        try original.write(to: legacy)
        try (legacy as NSURL).setResourceValue(1, forKey: .labelNumberKey)
        try MarkerColor.blue.apply(to: legacy)
        let migrated = try encodedTags(at: legacy)
        precondition(migrated == [labels[1] + "\n1", labels[4] + "\n4"])

        let custom = root.appendingPathComponent("existing.mp4")
        try original.write(to: custom)
        let other = "LznPlayer Test\n4"
        let preset = try PropertyListSerialization.data(fromPropertyList: [other], format: .binary, options: 0)
        let result = preset.withUnsafeBytes {
            setxattr(custom.path, key, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        precondition(result == 0)
        try MarkerColor.red.apply(to: custom)
        try MarkerColor.green.apply(to: custom)
        let tags = try encodedTags(at: custom)
        precondition(tags == [other, labels[6] + "\n6", labels[2] + "\n2"])
        let missing = root.appendingPathComponent("missing.mp4")
        let alias = root.appendingPathComponent("link.mp4")
        try manager.createSymbolicLink(at: alias, withDestinationURL: custom)
        for invalid in [root, missing, alias] {
            do {
                try MarkerColor.purple.apply(to: invalid)
                preconditionFailure("Applied a tag to an invalid destination")
            } catch {}
        }
        let unchanged = try encodedTags(at: custom)
        precondition(unchanged == tags)
        print("Finder tags, color numbers, repeated writes, existing tags and invalid targets passed")
    }
}
