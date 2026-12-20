import AppKit

/// Finder's color numbers are not in the order used by its tag picker.
enum MarkerColor: String, CaseIterable, Codable, Sendable {
    case red, orange, yellow, green, blue, purple, gray

    var title: String {
        switch self {
        case .red: return "红色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .gray: return "灰色"
        }
    }

    var labelNumber: Int {
        switch self {
        case .red: return 6
        case .orange: return 7
        case .yellow: return 5
        case .green: return 2
        case .blue: return 4
        case .purple: return 3
        case .gray: return 1
        }
    }

    // A progress bar can draw many markers on every refresh.
    private static let palette = NSWorkspace.shared.fileLabelColors

    var color: NSColor {
        if Self.palette.indices.contains(labelNumber) { return Self.palette[labelNumber] }
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }

    private var finderName: String {
        let labels = NSWorkspace.shared.fileLabels
        guard labels.indices.contains(labelNumber), !labels[labelNumber].isEmpty,
              !labels[labelNumber].contains("\n") else { return title }
        return labels[labelNumber]
    }

    // Finder stores a binary plist of “name\nnumber” strings. Setting labelNumber
    // alone leaves this list empty. Setting tagNames alone can create an uncolored
    // tag on Macs where the application and Finder use different languages.
    private static let tagKey = "com.apple.metadata:_kMDItemUserTags"

    private static func storedTags(_ path: String) throws -> [String]? {
        let size = getxattr(path, tagKey, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 {
            if errno == ENOATTR { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes {
            getxattr(path, tagKey, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        guard count >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard count == size, let tags = try PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        ) as? [String] else { throw CocoaError(.fileReadCorruptFile) }
        return tags
    }

    /// Only called on a finished clip, before it is moved to the final filename.
    func apply(to url: URL) throws {
        guard url.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
        var target = URL(fileURLWithPath: url.path)
        let values = try target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                                                         .labelNumberKey, .tagNamesKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileWriteInvalidFileName)
        }

        let name = finderName
        let tag = "\(name)\n\(labelNumber)"
        // Preserve tags including custom color numbers, even if not known to this Mac.
        var tags = try Self.storedTags(target.path) ?? (values.tagNames ?? []).map {
            "\($0)\n\(values.labelNumber ?? 0)"
        }
        tags.removeAll { $0 == name || $0.hasPrefix(name + "\n") }
        tags.append(tag)
        let data = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        let result = data.withUnsafeBytes {
            setxattr(target.path, Self.tagKey, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        var label = URLResourceValues()
        label.labelNumber = labelNumber
        try target.setResourceValues(label)
        target.removeAllCachedResourceValues()
        let saved = try target.resourceValues(forKeys: [.labelNumberKey, .tagNamesKey])
        guard saved.labelNumber == labelNumber, saved.tagNames?.contains(name) == true,
              try Self.storedTags(target.path)?.contains(tag) == true else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
