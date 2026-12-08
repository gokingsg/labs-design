import AppKit
import LabsGraphCore

struct CanvasGuide: Equatable {
    let start: CGPoint
    let end: CGPoint
}

struct CanvasMoveDrag {
    let anchor: String
    let start: CGPoint
    let frames: [String: CGRect]
    let order: [String]
    private let horizontal: [Stop]
    private let vertical: [Stop]

    private struct Stop {
        let value: CGFloat
        let lower: CGFloat
        let upper: CGFloat
    }

    init(anchor: String, start: CGPoint, selected: Set<String>, scene: CanvasScene) {
        self.anchor = anchor
        self.start = start
        let moving = scene.nodes.filter { selected.contains($0.id) }
        order = moving.map(\.id)
        frames = Dictionary(moving.map { ($0.id, $0.frame) }, uniquingKeysWith: { _, last in last })
        let stationary = scene.nodes.filter { !selected.contains($0.id) }.map(\.frame)
        horizontal = Self.stops(stationary, vertical: false)
        vertical = Self.stops(stationary, vertical: true)
    }

    func geometry(at point: CGPoint, snap: CGFloat, tolerance: CGFloat) -> (positions: [String: CGPoint], guides: [CanvasGuide]) {
        guard let frame = frames[anchor] else { return ([:], []) }
        var dx = point.x - start.x, dy = point.y - start.y
        if point != start, snap.isFinite, snap > 0 {
            dx = ((frame.minX + dx) / snap).rounded() * snap - frame.minX
            dy = ((frame.minY + dy) / snap).rounded() * snap - frame.minY
        }
        let moved = order.compactMap { id in frames[id].map { (id, $0.offsetBy(dx: dx, dy: dy)) } }
        let rects = moved.map(\.1)
        let guides = [Self.guide(rects, against: vertical, vertical: true, tolerance: tolerance),
                      Self.guide(rects, against: horizontal, vertical: false, tolerance: tolerance)].compactMap { $0 }
        return (Dictionary(uniqueKeysWithValues: moved.map { ($0.0, $0.1.origin) }), guides)
    }

    private static func anchors(_ rect: CGRect, vertical: Bool) -> [CGFloat] {
        vertical ? [rect.minX, rect.midX, rect.maxX] : [rect.minY, rect.midY, rect.maxY]
    }

    private static func stops(_ rects: [CGRect], vertical: Bool) -> [Stop] {
        rects.flatMap { rect in
            anchors(rect, vertical: vertical).map {
                Stop(value: $0, lower: vertical ? rect.minY : rect.minX, upper: vertical ? rect.maxY : rect.maxX)
            }
        }.sorted { $0.value < $1.value }
    }

    private static func guide(_ rects: [CGRect], against stops: [Stop], vertical: Bool, tolerance: CGFloat) -> CanvasGuide? {
        var best = tolerance, guide: CanvasGuide?
        for rect in rects {
            for value in anchors(rect, vertical: vertical) {
                var low = 0, high = stops.count
                while low < high {
                    let mid = (low + high) / 2
                    if stops[mid].value < value { low = mid + 1 } else { high = mid }
                }
                for i in [low - 1, low] where stops.indices.contains(i) {
                    let stop = stops[i], distance = abs(value - stop.value)
                    guard distance <= best, guide == nil || distance < best else { continue }
                    best = distance
                    let lower = min(stop.lower, vertical ? rect.minY : rect.minX)
                    let upper = max(stop.upper, vertical ? rect.maxY : rect.maxX)
                    guide = CanvasGuide(start: vertical ? CGPoint(x: stop.value, y: lower) : CGPoint(x: lower, y: stop.value),
                                        end: vertical ? CGPoint(x: stop.value, y: upper) : CGPoint(x: upper, y: stop.value))
                }
            }
        }
        return guide
    }
}

extension GraphCanvasTheme {
    func minimumSize(of node: GraphNode, definition: NodeDefinition?) -> CGSize {
        if node.type == "lab" || node.type == "refine" { return labMinimum }
        switch node.data.defId {
        case "image.fusion": return fusionMinimum
        case "design.palette", "design.presentation", "design.slideStyle", "design.slideStyleAuto", "io.character", "io.style",
             "prompt.creative", "image.separate", "image.vectorize", "design.rationale": return wideMinimum
        case "M2", "M2.finish": return refinementMinimum
        default: break
        }
        if definition?.param?.kind == "textarea" { return textMinimum }
        var size = definition?.param?.kind == "file" ? uploadMinimum : compactMinimum
        if definition?.param?.multi == true { size.width = max(size.width, multiMinimumWidth) }
        return size
    }
}

func canvasSelectionRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}
