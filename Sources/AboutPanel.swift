import AppKit

/// Both the About and Help menus open this panel. Links only act on a user click.
final class AboutPanel: NSWindowController {
    static let author = "chunx1"
    static let support = "lznsupport@comprehensiveworld.store"

    init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 382, height: 308),
                            styleMask: [.titled, .closable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "关于 \(playerName)"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.center()
        guard let root = panel.contentView else { return }

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame = NSRect(x: 143, y: 190, width: 96, height: 96)
        root.addSubview(icon)

        func label(_ text: String, y: CGFloat, font: NSFont, color: NSColor,
                   link: String? = nil) {
            let field = NSTextField(labelWithString: text)
            field.font = font
            field.textColor = color
            if let link, let destination = URL(string: link) {
                field.isSelectable = true
                field.allowsEditingTextAttributes = true
                field.attributedStringValue = NSAttributedString(string: text, attributes: [
                    .link: destination, .font: font, .foregroundColor: NSColor.linkColor
                ])
                field.toolTip = destination.scheme == "mailto" ? "点击写邮件，或选中地址复制" : "在 GitHub 查看作者"
            }
            field.sizeToFit()
            field.setFrameOrigin(NSPoint(x: round((root.bounds.width - field.frame.width) / 2), y: y))
            root.addSubview(field)
        }

        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "开发版"
        let build = info["CFBundleVersion"] as? String
        label(playerName, y: 159, font: .systemFont(ofSize: 24, weight: .semibold), color: .labelColor)
        label(version + (build.map { " (\($0))" } ?? ""), y: 137,
              font: .systemFont(ofSize: 13), color: .secondaryLabelColor)

        let rule = NSBox(frame: NSRect(x: 48, y: 117, width: 286, height: 1))
        rule.boxType = .separator
        root.addSubview(rule)
        label("作者 · \(Self.author)", y: 85, font: .systemFont(ofSize: 13, weight: .medium),
              color: .labelColor, link: "https://github.com/\(Self.author)")
        label(Self.support, y: 58, font: .systemFont(ofSize: 14),
              color: .labelColor, link: "mailto:\(Self.support)")
        label(info["NSHumanReadableCopyright"] as? String ?? Self.author, y: 22,
              font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        panel.initialFirstResponder = nil
    }

    required init?(coder: NSCoder) { return nil }
}
