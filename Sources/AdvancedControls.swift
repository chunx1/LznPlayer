import AppKit

struct AdvancedSection {
    let id, title, symbol: String
    let groups: [AdvancedGroup]
    init(_ id: String, _ title: String, _ symbol: String, _ groups: [AdvancedGroup]) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.groups = groups
    }

    var initialValues: [String: Any] {
        var values: [String: Any] = [:]
        for item in groups.flatMap(\.items) {
            if let value = item.kind.initial { values[item.key] = value }
        }
        return values
    }
}

struct AdvancedGroup {
    let title: String
    let items: [AdvancedItem]
    init(_ title: String, _ items: [AdvancedItem]) {
        self.title = title
        self.items = items
    }
}

struct AdvancedItem {
    enum Kind {
        case toggle(Bool)
        case integer(Int, ClosedRange<Int>, Int, String)
        case slider(Double, ClosedRange<Double>, Double, String)
        case choice(String, [(String, String)])
        case intChoice(Int, [(Int, String)])
        case text(String, String)
        case button(String)
        case info(String)

        var initial: Any? {
            switch self {
            case .toggle(let value): return value
            case .integer(let value, _, _, _), .intChoice(let value, _): return value
            case .slider(let value, _, _, _): return value
            case .choice(let value, _), .text(let value, _): return value
            case .button, .info: return nil
            }
        }
    }
    let key, title: String
    let kind: Kind
    let detail: String
    let enabled: Bool

    init(_ key: String, _ title: String, _ kind: Kind, _ detail: String = "", enabled: Bool = true) {
        self.key = key
        self.title = title
        self.kind = kind
        self.detail = detail
        self.enabled = enabled
    }
}

private final class SteppedSlider: NSSlider {
    var step = 1.0
    var onTracking: ((Bool) -> Void)?

    var snappedValue: Double {
        let value = minValue + ((doubleValue - minValue) / step).rounded() * step
        // Discard binary rounding noise before equality checks and saving.
        return min(maxValue, max(minValue, (value * 1e8).rounded() / 1e8))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onTracking?(true)
        defer { onTracking?(false) }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled && [123, 124, 125, 126].contains(event.keyCode) else {
            super.keyDown(with: event)
            return
        }
        doubleValue += (event.keyCode == 123 || event.keyCode == 125) ? -step : step
        sendAction(action, to: target)
    }
}

private func wrappedHeight(_ label: NSTextField, width: CGFloat) -> CGFloat {
    let bounds = NSRect(x: 0, y: 0, width: max(1, width), height: .greatestFiniteMagnitude)
    return ceil(label.cell?.cellSize(forBounds: bounds).height ?? label.intrinsicContentSize.height)
}

private final class AdvancedRow: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }
    let item: AdvancedItem
    private let title: NSTextField
    private let detail: NSTextField
    private let input: NSControl
    private let readout = NSTextField(labelWithString: "")
    private var valueWidth: CGFloat = 0
    private let formatter = NumberFormatter()
    private let commit: (String, Any?) -> Void

    init(item: AdvancedItem, defaults: UserDefaults, commit: @escaping (String, Any?) -> Void,
         tracking: @escaping (Bool) -> Void) {
        self.item = item
        self.commit = commit
        title = NSTextField(wrappingLabelWithString: item.title)
        detail = NSTextField(wrappingLabelWithString: item.detail)
        switch item.kind {
        case .toggle:
            let toggle = NSSwitch()
            toggle.state = defaults.bool(forKey: item.key) ? .on : .off
            input = toggle
        case .choice(let initial, let options):
            let popup = NSPopUpButton()
            popup.addItems(withTitles: options.map { $0.1 })
            let value = defaults.string(forKey: item.key) ?? initial
            popup.selectItem(at: options.firstIndex { $0.0 == value } ?? 0)
            input = popup
        case .intChoice(_, let options):
            let popup = NSPopUpButton()
            popup.addItems(withTitles: options.map { $0.1 })
            let value = defaults.integer(forKey: item.key)
            popup.selectItem(at: options.firstIndex { $0.0 == value } ?? 0)
            input = popup
        case .integer, .slider:
            input = SteppedSlider()
        case .text(let initial, let placeholder):
            let text = NSTextField(string: defaults.string(forKey: item.key) ?? initial)
            text.placeholderString = placeholder
            text.bezelStyle = .roundedBezel
            text.usesSingleLineMode = true
            input = text
        case .button(let text):
            input = NSButton(title: text, target: nil, action: nil)
        case .info(let text):
            let label = NSTextField(wrappingLabelWithString: text)
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: 12)
            label.isSelectable = true
            input = label
        }

        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 13, weight: .medium)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        if !item.enabled {
            title.textColor = .disabledControlTextColor
            detail.textColor = .disabledControlTextColor
        }
        addSubview(title)
        if !item.detail.isEmpty { addSubview(detail) }
        addSubview(input)
        input.setAccessibilityLabel(item.title)
        input.isEnabled = item.enabled
        input.toolTip = item.detail.isEmpty ? nil : item.detail
        if case .info = item.kind { return }
        if let text = input as? NSTextField {
            text.delegate = self
            return
        }
        input.target = self
        input.action = #selector(updateValue)
        if let slider = input as? SteppedSlider {
            switch item.kind {
            case .integer(_, let range, let step, _):
                slider.minValue = Double(range.lowerBound)
                slider.maxValue = Double(range.upperBound)
                slider.step = Double(max(1, step))
            case .slider(_, let range, let step, _):
                slider.minValue = range.lowerBound
                slider.maxValue = range.upperBound
                slider.step = step > 0 ? step : 1
            default: break
            }
            slider.doubleValue = defaults.double(forKey: item.key)
            slider.onTracking = tracking
            slider.isContinuous = true
            slider.isEnabled = item.enabled && slider.minValue < slider.maxValue
            readout.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            readout.textColor = item.enabled ? .secondaryLabelColor : .disabledControlTextColor
            readout.alignment = .right
            addSubview(readout)
            formatter.numberStyle = .decimal
            formatter.usesGroupingSeparator = false
            formatter.maximumFractionDigits = 8
            let widest = [slider.minValue, slider.maxValue, slider.minValue + slider.step,
                          slider.maxValue - slider.step, slider.snappedValue].map { value in
                (display(value) as NSString).size(withAttributes: [.font: readout.font!]).width
            }.max() ?? 0
            valueWidth = max(60, ceil(widest) + 12)
            readout.stringValue = display(slider.snappedValue)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func display(_ value: Double) -> String {
        let unit: String
        switch item.kind {
        case .integer(_, _, _, let suffix), .slider(_, _, _, let suffix): unit = suffix
        default: return ""
        }
        let number = formatter.string(from: NSNumber(value: value)) ?? String(value)
        return number + unit
    }

    @objc private func updateValue() {
        switch item.kind {
        case .button: commit(item.key, nil)
        case .toggle: commit(item.key, (input as! NSSwitch).state == .on)
        case .choice(_, let options):
            let index = (input as! NSPopUpButton).indexOfSelectedItem
            if options.indices.contains(index) { commit(item.key, options[index].0) }
        case .intChoice(_, let options):
            let index = (input as! NSPopUpButton).indexOfSelectedItem
            if options.indices.contains(index) { commit(item.key, options[index].0) }
        case .integer, .slider:
            let slider = input as! SteppedSlider
            let value = slider.snappedValue
            slider.doubleValue = value
            readout.stringValue = display(value)
            if case .integer = item.kind { commit(item.key, Int(value)) }
            else { commit(item.key, value) }
        case .text, .info: break
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commit(item.key, input.stringValue)
    }

    /// Update only this readout. Keep active text selections, other controls
    /// and the scroll position intact, and reflow only if the text grew.
    func updateInfo(_ text: String) -> Bool {
        guard case .info = item.kind, let label = input as? NSTextField,
              label.currentEditor() == nil, label.stringValue != text else { return false }
        let wasMultiline = label.stringValue.contains("\n")
        label.stringValue = text
        return wasMultiline != text.contains("\n") || wrappedHeight(label, width: label.frame.width) != label.frame.height
    }

    /// Keep the label and explanation together. Narrow pages and long values
    /// use a second line for the control rather than cutting off either side.
    func fit(width: CGFloat, y: CGFloat) -> CGFloat {
        let inset: CGFloat = 15
        let inner = max(1, width - inset * 2)
        var control = input.intrinsicContentSize
        var stacked = false
        switch item.kind {
        case .slider, .integer: control = NSSize(width: 147 + valueWidth, height: 24)
        case .text: control = NSSize(width: 218, height: 25)
        case .choice, .intChoice:
            control = NSSize(width: max(135, control.width + 6), height: max(27, control.height))
        case .button:
            control = NSSize(width: max(88, control.width + 4), height: max(28, control.height))
        case .info:
            control.width = ceil(input.attributedStringValue.size().width) + 6
            stacked = control.width > inner * 0.48 || input.stringValue.contains("\n")
        case .toggle:
            control = NSSize(width: max(38, control.width), height: max(22, control.height))
        }
        if control.width > inner - 158 { stacked = true }
        control.width = min(inner, control.width)
        if case .info = item.kind, let label = input as? NSTextField {
            label.alignment = stacked ? .left : .right
            control.width = stacked ? inner : min(inner, control.width + 4)
            control.height = wrappedHeight(label, width: control.width)
        }
        if stacked && (input is SteppedSlider || input is NSTextField) { control.width = inner }
        let textWidth = stacked ? inner : inner - control.width - 14
        let titleHeight = wrappedHeight(title, width: textWidth)
        let detailHeight = item.detail.isEmpty ? 0 : wrappedHeight(detail, width: textWidth) + 3
        let textHeight = titleHeight + detailHeight
        let height = ceil(max(45, stacked ? textHeight + control.height + 27
                                         : max(textHeight + 20, control.height + 14)))
        let textY = stacked ? 10 : floor((height - textHeight) / 2)
        title.frame = NSRect(x: inset, y: textY, width: textWidth, height: titleHeight)
        detail.frame = NSRect(x: inset, y: textY + titleHeight + 3, width: textWidth, height: detailHeight)
        let controlY = stacked ? textY + textHeight + 7 : floor((height - control.height) / 2)
        input.frame = NSRect(x: stacked ? inset : width - inset - control.width, y: controlY,
                             width: control.width - valueWidth, height: control.height)
        if valueWidth > 0 {
            readout.frame = NSRect(x: width - inset - valueWidth, y: controlY + 3, width: valueWidth, height: 19)
        }
        frame = NSRect(x: 0, y: y, width: width, height: height)
        return height
    }
}

private final class AdvancedCard: NSView {
    override var isFlipped: Bool { true }
    var rows: [AdvancedRow] = []

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor.controlBackgroundColor.withAlphaComponent(0.8).setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 0.5
        path.stroke()
        for row in rows.dropFirst() {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 15, y: row.frame.minY))
            line.line(to: NSPoint(x: bounds.width - 15, y: row.frame.minY))
            line.lineWidth = 0.5
            line.stroke()
        }
    }
}

final class AdvancedPage: NSView {
    override var isFlipped: Bool { true }
    private var blocks: [(NSTextField, AdvancedCard)] = []

    init(section: AdvancedSection, defaults: UserDefaults, commit: @escaping (String, Any?) -> Void,
         tracking: @escaping (Bool) -> Void) {
        super.init(frame: .zero)
        for group in section.groups where !group.items.isEmpty {
            let heading = NSTextField(wrappingLabelWithString: group.title)
            heading.font = .systemFont(ofSize: 13, weight: .semibold)
            let card = AdvancedCard()
            for item in group.items {
                let row = AdvancedRow(item: item, defaults: defaults, commit: commit, tracking: tracking)
                card.rows.append(row)
                card.addSubview(row)
            }
            blocks.append((heading, card))
            addSubview(heading)
            addSubview(card)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateInfo(_ key: String, text: String) {
        for (_, card) in blocks {
            guard let row = card.rows.first(where: { $0.item.key == key }) else { continue }
            if row.updateInfo(text) { fit(width: frame.width, force: true) }
            return
        }
    }

    func fit(width: CGFloat, force: Bool = false) {
        guard width > 0, force || width != frame.width else { return }
        let gutter: CGFloat = width < 440 ? 14 : 22
        let inner = max(1, width - gutter * 2)
        var y: CGFloat = 8
        for (heading, card) in blocks {
            if !heading.stringValue.isEmpty {
                let height = wrappedHeight(heading, width: inner - 6)
                heading.frame = NSRect(x: gutter + 3, y: y, width: inner - 6, height: height)
                y += height + 7
            }
            var height: CGFloat = 0
            for row in card.rows { height += row.fit(width: inner, y: height) }
            card.frame = NSRect(x: gutter, y: y, width: inner, height: height)
            card.needsDisplay = true
            y += height + 20
        }
        frame.size = NSSize(width: width, height: y)
    }
}
