import Foundation

@main enum SeekPacingTests {
    static func main() {
        var motion = SeekPacing()
        motion.beginDrag(at: 0, playing: true)
        precondition(motion.resumeAfterDrag && motion.dragging)
        precondition(!motion.preview(at: 0.01, target: 30, fine: false))
        precondition(motion.preview(at: 0.04, target: 30, fine: false))
        precondition(!motion.preview(at: 0.06, target: 35, fine: false))
        precondition(!motion.preview(at: 0.11, target: 30.3, fine: false))
        precondition(motion.preview(at: 0.11, target: 30.3, fine: true))
        motion.markExact(30.3)
        precondition(!motion.preview(at: 0.4, target: 30.3, fine: true))
        precondition(motion.exactTarget == 30.3)
        motion.beginDrag(at: 1, playing: false)
        precondition(!motion.resumeAfterDrag && motion.exactTarget == nil)
        motion = SeekPacing()
        precondition(motion.nudge(at: 1) == .exact)
        precondition(motion.nudge(at: 1.01) == .wait)
        precondition(motion.nudge(at: 1.11) == .preview)
        precondition(motion.nudge(at: 1.30) == .exact)
        print("Seek pacing passed (single click, fine drag, release, burst and idle)")
    }
}
