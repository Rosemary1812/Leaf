import AppKit

// Test both hosts with the real sample. A valid PNG alone cannot distinguish
// readable lines from text drawn repeatedly over the same vertical range.
@MainActor func verifyExampleLayout(_ view: MarkdownPreview) {
    let text = view.textView
    let manager = text.layoutManager!
    let container = text.textContainer!
    manager.ensureLayout(for: container)
    var bottom: CGFloat = 0
    var lines = 0
    manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) {
        frame, _, _, _, _ in
        precondition(frame.minY >= bottom - 1 && frame.height > 0,
                     "Line \(lines) starts at \(frame.minY) after \(bottom)")
        bottom = frame.maxY
        lines += 1
    }
    precondition(lines > 18 && bottom > view.contentSize.height && text.frame.height >= bottom - 1,
                 "Lines \(lines), bottom \(bottom), text \(text.frame), clip \(view.contentSize)")
}
