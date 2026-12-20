import AppKit

/// Both the About and Help menus open this panel. Links only act on a user click.
final class AboutPanel: NSWindowController {
    static let author = "chunx1"
    static let support = "lznsupport@comprehensiveworld.store"

    // Build the same draft for everyone using this release. Never include the
    // current media, system configuration, local paths or logs in the URL.
    static let feedbackURL: URL = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
        var url = URLComponents()
        url.scheme = "https"
        url.host = "github.com"
        url.path = "/\(author)/LznPlayer/issues/new"
        url.queryItems = [URLQueryItem(name: "body", value: """
        <!-- 请勿附上私人视频、完整文件路径、账号或敏感信息。 -->
        **问题或建议**


        **复现步骤或使用场景**


        **期望的结果**


        LznPlayer \(version)
        """)]
        return url.url!
    }()
    static let feedbackHint = "打开 LznPlayer 的新建 Issue 页面。提交内容公开可见，请勿包含私人信息。也可以通过邮件反馈。"

    init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 382, height: 348),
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
        icon.frame = NSRect(x: 143, y: 230, width: 96, height: 96)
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
                if destination == Self.feedbackURL { field.toolTip = Self.feedbackHint }
                else if destination.lastPathComponent == "DISTRIBUTION.md" { field.toolTip = "在 GitHub 查看源码和许可说明" }
                else { field.toolTip = destination.scheme == "mailto" ? "点击写邮件，或选中地址复制" : "在 GitHub 查看作者" }
            }
            field.sizeToFit()
            field.setFrameOrigin(NSPoint(x: round((root.bounds.width - field.frame.width) / 2), y: y))
            root.addSubview(field)
        }

        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "开发版"
        let build = info["CFBundleVersion"] as? String
        label(playerName, y: 199, font: .systemFont(ofSize: 24, weight: .semibold), color: .labelColor)
        label(version + (build.map { " (\($0))" } ?? ""), y: 177,
              font: .systemFont(ofSize: 13), color: .secondaryLabelColor)

        let rule = NSBox(frame: NSRect(x: 48, y: 157, width: 286, height: 1))
        rule.boxType = .separator
        root.addSubview(rule)
        label("作者 · \(Self.author)", y: 125, font: .systemFont(ofSize: 13, weight: .medium),
              color: .labelColor, link: "https://github.com/\(Self.author)")
        label("在 GitHub 提交反馈 ↗", y: 92, font: .systemFont(ofSize: 14, weight: .medium),
              color: .labelColor, link: Self.feedbackURL.absoluteString)
        label(Self.support, y: 62, font: .systemFont(ofSize: 14),
              color: .labelColor, link: "mailto:\(Self.support)")
        label("GPLv3 · mpv · FFmpeg · 第三方许可与源码 ↗", y: 35,
              font: .systemFont(ofSize: 11), color: .secondaryLabelColor,
              link: "https://github.com/\(Self.author)/LznPlayer/blob/main/docs/DISTRIBUTION.md")
        label(info["NSHumanReadableCopyright"] as? String ?? Self.author, y: 13,
              font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        panel.initialFirstResponder = nil
    }

    required init?(coder: NSCoder) { return nil }
}
