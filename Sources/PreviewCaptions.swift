import AppKit

/// mpv exposes the current cues, but not libass's rendered glyph bounds.
/// Sample only during timeline preview. Measure new text once per change,
/// then project the cached measurements into the current video rectangle.
struct PreviewCaptions {
    private struct Cue: Equatable {
        let text: String
        let position: CGFloat
        let lineHeight: CGFloat
        let margin: CGFloat
    }

    private struct Band {
        let cue: Cue
        let widths: [CGFloat]

        init(_ cue: Cue) {
            self.cue = cue
            let font = NSFont.systemFont(ofSize: 100)
            widths = cue.text.split(separator: "\n").map {
                (String($0) as NSString).size(withAttributes: [.font: font]).width / 100 * cue.lineHeight
            }
        }

        func frame(in video: CGRect) -> CGRect {
            let limit = max(1, video.width * 0.94)
            let lines = widths.reduce(CGFloat(0)) { $0 + max(1, ceil($1 * video.height / limit)) }
            let width = min(video.width, (widths.max() ?? 0) * video.height + 24)
            let height = min(video.height, lines * cue.lineHeight * video.height)
            let baseline = video.height * (1 - cue.position * (1 - cue.margin))
            let y = min(video.height - height, baseline)
            return CGRect(x: video.midX - width / 2, y: video.minY + y, width: width, height: height)
        }
    }

    private var bands: [Band] = []
    private var styleByTrack: [String: CGFloat] = [:]

    func frames(in video: CGRect) -> [CGRect] {
        bands.map { $0.frame(in: video) }
    }

    @discardableResult
    mutating func update(from engine: MotVideoView) -> Bool {
        func number(_ key: String, _ fallback: CGFloat) -> CGFloat {
            let value = engine.getDouble(key)
            return value.isFinite ? CGFloat(value) : fallback
        }

        var cues: [Cue] = []
        for secondary in [false, true] {
            let prefix = secondary ? "secondary-" : ""
            guard let text = engine.getString(prefix + "sub-text")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty, engine.getString(prefix + "sub-visibility") == "yes" else { continue }
            let position = min(1, max(0, number(prefix + "sub-pos", secondary ? 0 : 100) / 100))
            let track = secondary ? "sub2" : "sub"
            let codec = engine.getString("current-tracks/\(track)/codec") ?? ""
            let styled = ["ass", "ssa"].contains(codec) && engine.getString("sub-ass-override") != "force"
            let scale = number("sub-scale", 1)
            let size: CGFloat
            if styled {
                let key = prefix + (engine.getString(prefix + "sid") ?? "")
                if styleByTrack[key] == nil {
                    styleByTrack[key] = Self.assLineHeight(engine.getString(prefix + "sub-ass-extradata") ?? "")
                }
                size = styleByTrack[key] ?? 0.052
            } else {
                size = number("sub-font-size", 55) / 720
            }
            let margin = styled ? 0.012 : number("sub-margin-y", 22) / 720
            let height = min(0.3, max(0.015, size * scale))
            func add(_ lines: String, at pos: CGFloat) {
                guard !lines.isEmpty else { return }
                cues.append(Cue(text: lines, position: pos, lineHeight: height, margin: margin))
            }
            // Top-aligned signs and bottom-aligned dialogue can share an ASS track.
            if styled, let raw = engine.getString(prefix + "sub-text-ass"), raw.contains("\\an") {
                var upper: [String] = [], lower: [String] = []
                for event in raw.split(separator: "\n") {
                    let line = String(event).replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: "\\N", with: "\n")
                    if event.range(of: #"\\an[789]"#, options: .regularExpression) != nil { upper.append(line) }
                    else { lower.append(line) }
                }
                add(upper.joined(separator: "\n"), at: 0)
                add(lower.joined(separator: "\n"), at: position)
            } else {
                add(text, at: position)
            }
        }
        guard cues != bands.map(\.cue) else { return false }
        bands = cues.map(Band.init)
        return true
    }

    // ASS font sizes use the script's coordinate space. The first style
    // supplies an estimate when the active cue doesn't name its style.
    private static func assLineHeight(_ header: String) -> CGFloat {
        var resolution: Double?
        for line in header.prefix(32768).split(whereSeparator: \.isNewline) {
            if line.hasPrefix("PlayResY:") {
                resolution = Double(line.dropFirst(9).trimmingCharacters(in: .whitespaces))
            }
            if line.hasPrefix("Style:"), let resolution, resolution > 0 {
                let parts = line.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false)
                if parts.count >= 3, let size = Double(parts[2].trimmingCharacters(in: .whitespaces)),
                   size.isFinite, size > 0 { return CGFloat(size / resolution * 0.75) }
            }
        }
        return 0.052
    }
}
