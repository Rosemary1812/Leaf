import AppKit
import QuickLookUI

@objc(BloodslidePreviewController)
final class PreviewController: NSViewController, QLPreviewingController {
    private let preview = MarkdownPreview(frame: NSRect(x: 0, y: 0, width: 720, height: 560))

    override func loadView() {
        view = preview
        preferredContentSize = preview.frame.size
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        preview.load(url, completion: handler)
    }
}
