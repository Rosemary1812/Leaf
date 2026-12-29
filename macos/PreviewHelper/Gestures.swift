import AppKit

enum Shortcut: String, CaseIterable {
    case option = "⌥"
    case shiftOption = "⇧⌥"
    case commandOption = "⌘⌥"

    func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
        let relevant = flags.intersection([.option, .command, .shift, .control, .function])
        switch self {
        case .option: return relevant == .option
        case .shiftOption: return relevant == [.shift, .option]
        case .commandOption: return relevant == [.command, .option]
        }
    }
}

struct Gestures {
    struct Probe {
        let point: CGPoint
        let pinned: Bool
        fileprivate let revision: Int
    }

    private var revision = 0
    private var pressed: CGPoint?
    private var hover: CGPoint?
    private var deadline: TimeInterval = 0
    private(set) var pinned = false

    // The lookup can finish after a release, switch to another item or quit.
    mutating func reset() {
        revision += 1
        pressed = nil
        hover = nil
        pinned = false
    }

    mutating func beginClick(at point: CGPoint) {
        reset()
        pressed = point
    }

    mutating func finishClick(at point: CGPoint) -> Probe? {
        defer { pressed = nil }
        guard let start = pressed, Self.near(start, point) else { return nil }
        pinned = true
        return Probe(point: point, pinned: true, revision: revision)
    }

    var trackingClick: Bool { pinned || pressed != nil }

    func dragged(to point: CGPoint) -> Bool {
        guard let pressed else { return false }
        return !Self.near(pressed, point)
    }

    mutating func release() {
        if !trackingClick { reset() }
    }

    mutating func sample(at point: CGPoint, time: TimeInterval) -> Probe? {
        guard !pinned && pressed == nil else { return nil }
        if let hover, Self.near(hover, point) {
            guard time >= deadline else { return nil }
            deadline = .infinity
            return Probe(point: point, pinned: false, revision: revision)
        }
        revision += 1
        hover = point
        deadline = time + 0.18
        return nil
    }

    func accepts(_ request: Probe, at point: CGPoint) -> Bool {
        revision == request.revision && (request.pinned || Self.near(request.point, point))
    }

    private static func near(_ a: CGPoint, _ b: CGPoint) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= 4
    }
}

func previewFrame(at point: CGPoint, within screen: CGRect) -> CGRect {
    let bounds = screen.insetBy(dx: 12, dy: 12)
    let left = point.x - bounds.minX
    let right = bounds.maxX - point.x
    let width = min(708, max(left, right) - 18)
    let height = min(533, bounds.height)
    let x = right > left ? point.x + 18 : point.x - 18 - width
    let y = min(bounds.maxY - height, max(bounds.minY, point.y - height * 0.63))
    return CGRect(x: x, y: y, width: width, height: height).integral
}
