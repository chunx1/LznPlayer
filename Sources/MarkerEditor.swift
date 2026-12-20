import AppKit

@MainActor final class MarkerEditor: NSObject, NSTextFieldDelegate {
    static func present(_ point: ClipMarker, duration: Double, on window: NSWindow,
                        completion: @escaping (ClipMarker) -> Void) {
        guard window.attachedSheet == nil else { return }
        let editor = MarkerEditor(point, duration: duration)
        window.beginSheet(editor.sheet) { response in
            if response == .OK, let result = editor.result { completion(result) }
        }
    }

    private let point: ClipMarker
    private let duration: Double
    private var result: ClipMarker?
    private var useExactTail = false
    private let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 424, height: 270),
                                 styleMask: .titled, backing: .buffered, defer: true)
    private let name = NSTextField()
    private let start = NSTextField()
    private let end = NSTextField()
    private let color = NSPopUpButton(frame: .zero, pullsDown: false)
    private let status = NSTextField(labelWithString: "")

    private init(_ point: ClipMarker, duration: Double) {
        self.point = point
        self.duration = duration
        super.init()
        sheet.isReleasedWhenClosed = false
        sheet.title = "编辑标记"
        sheet.titleVisibility = .hidden
        sheet.titlebarAppearsTransparent = true
        let view = sheet.contentView!
        func add(_ control: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            control.frame = NSRect(x: x, y: y, width: w, height: h)
            view.addSubview(control)
        }
        let heading = NSTextField(labelWithString: sheet.title)
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        add(heading, 22, 227, 160, 23)
        let length = NSTextField(labelWithString: "片长  " + MarkerTime.text(duration))
        length.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        length.textColor = .secondaryLabelColor
        length.alignment = .right
        add(length, 185, 228, 217, 18)

        for (field, label, y) in [(name, "名称", 187), (start, "起点", 149), (end, "终点", 111)] {
            add(NSTextField(labelWithString: label), 22, CGFloat(y + 4), 40, 18)
            field.setAccessibilityLabel(label)
            field.usesSingleLineMode = true
            field.lineBreakMode = .byClipping
            field.delegate = self
            if field !== name { field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular) }
            add(field, 68, CGFloat(y), 218, 25)
        }
        name.placeholderString = "可选，便于查找素材"
        name.stringValue = point.title
        start.stringValue = MarkerTime.text(point.time)
        end.stringValue = point.end.map(MarkerTime.text) ?? ""
        end.placeholderString = point.end == nil ? "留空可稍后标记终点" : "请输入终点"
        color.setAccessibilityLabel("标记颜色")
        for option in MarkerColor.allCases {
            color.addItem(withTitle: option.title)
            color.lastItem?.image = option.dot()
        }
        color.selectItem(withTitle: point.color.title)
        add(color, 294, 184, 110, 30)
        add(NSButton(title: "到片尾", target: self, action: #selector(toEnd)), 292, 106, 114, 32)
        let hint = NSTextField(labelWithString: "可输入秒数或时间码，如 90.5、01:30.500、1:02:03.500")
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        add(hint, 22, 82, 380, 18)
        status.font = .systemFont(ofSize: 12, weight: .medium)
        add(status, 22, 58, 380, 18)

        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelEdit))
        cancel.keyEquivalent = "\u{1b}"
        add(cancel, 221, 12, 92, 32)
        let save = NSButton(title: "保存", target: self, action: #selector(saveEdit))
        save.keyEquivalent = "\r"
        add(save, 314, 12, 92, 32)
        sheet.initialFirstResponder = name
        refresh()
    }

    func controlTextDidChange(_ obj: Notification) {
        if obj.object as? NSTextField === end { useExactTail = false }
        refresh()
    }

    @objc private func toEnd() {
        useExactTail = true
        end.stringValue = MarkerTime.text(duration)
        refresh()
    }

    @objc private func cancelEdit() { sheet.sheetParent?.endSheet(sheet, returnCode: .cancel) }

    @objc private func saveEdit() {
        guard let changed = refresh(focusError: true) else { return }
        result = changed
        sheet.sheetParent?.endSheet(sheet, returnCode: .OK)
    }

    @discardableResult
    private func refresh(focusError: Bool = false) -> ClipMarker? {
        func reject(_ field: NSTextField, _ message: String) -> ClipMarker? {
            status.textColor = .systemRed
            status.stringValue = message
            if focusError { field.selectText(nil) }
            return nil
        }
        var changed = point
        changed.title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let option = MarkerColor.allCases.first(where: { $0.title == color.titleOfSelectedItem }) {
            changed.color = option
        }
        // Preserve the source's sub-millisecond precision when only renaming a clip.
        let first = start.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = end.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if first != MarkerTime.text(point.time) {
            guard let time = MarkerTime.parse(first) else { return reject(start, "请输入有效的起点时间") }
            changed.time = time
        }
        if last.isEmpty {
            if point.end != nil { return reject(end, "已完成的片段需要填写终点") }
        } else if last == MarkerTime.text(duration) && (useExactTail || last != point.end.map(MarkerTime.text)) {
            changed.end = duration
        } else if last != point.end.map(MarkerTime.text) {
            guard let time = MarkerTime.parse(last) else { return reject(end, "请输入有效的终点时间") }
            changed.end = time
        }

        var timeline = MarkerTimeline(duration: duration)
        do {
            try timeline.save(changed)
        } catch {
            let field = (error as? MarkerTimeline.Problem) == .outside ? start : end
            return reject(field, error.localizedDescription)
        }
        status.textColor = .secondaryLabelColor
        status.stringValue = changed.length.map { "片段时长  " + MarkerTime.text($0) } ?? "再次点击标记按钮即可结束片段"
        return changed
    }
}
