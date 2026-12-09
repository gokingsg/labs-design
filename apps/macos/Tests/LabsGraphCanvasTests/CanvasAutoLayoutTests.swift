import Foundation
import XCTest
import LabsGraphCanvas

final class CanvasAutoLayoutTests: XCTestCase {
    private let options = CanvasAutoLayout.Options(columnGap: 40, rowGap: 16)

    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 80, _ height: CGFloat = 40) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    private func positions(_ frames: [String: CGRect], _ edges: [(String, String)]) -> [String: CGPoint] {
        frames.mapValues(\.origin).merging(CanvasAutoLayout.layered(frames: frames, edges: edges, options: options)) { _, new in new }
    }

    func testChainAndIsolatedColumn() {
        let frames = ["a": box(220, 100), "b": box(0, 90, 120), "c": box(90, 80), "d": box(150, 40)]
        let result = positions(frames, [("a", "b"), ("b", "c"), ("missing", "d")])
        XCTAssertEqual(result, ["a": CGPoint(x: 0, y: 40), "b": CGPoint(x: 120, y: 40),
                                "c": CGPoint(x: 280, y: 40), "d": CGPoint(x: 400, y: 40)])
    }

    func testForkAndJoinRespectLongestPathAndVariableHeights() throws {
        let frames = ["a": box(0, 0), "b": box(20, 20, 65, 67), "c": box(20, 100, 100, 27), "d": box(0, 240)]
        let result = positions(frames, [("a", "b"), ("a", "c"), ("b", "d"), ("c", "d"), ("a", "d")])
        let a = try XCTUnwrap(result["a"]), b = try XCTUnwrap(result["b"])
        let c = try XCTUnwrap(result["c"]), d = try XCTUnwrap(result["d"])
        XCTAssertEqual(a.x, 0)
        XCTAssertEqual(b.x, 120)
        XCTAssertEqual(b.x, c.x)
        XCTAssertEqual(d.x, 260)
        XCTAssertEqual(c.y - b.y - 67, options.rowGap)
        XCTAssertEqual(a.y, 35)
        XCTAssertEqual(d.y, a.y)
    }

    func testCycleCutsBackEdgeInInputOrderAndKeepsAllNodes() {
        let frames = ["a": box(5, 200), "b": box(20, 300), "c": box(2, 400)]
        let edges = [("b", "c"), ("c", "a"), ("a", "b"), ("a", "a")]
        let layout = CanvasAutoLayout.Options(columnGap: 40, rowGap: 16, origin: CGPoint(x: 10, y: 10))
        let first = CanvasAutoLayout.layered(frames: frames, edges: edges, options: layout)
        XCTAssertEqual(first, ["b": CGPoint(x: 10, y: 10), "c": CGPoint(x: 130, y: 10), "a": CGPoint(x: 250, y: 10)])
        XCTAssertEqual(CanvasAutoLayout.layered(frames: frames, edges: edges, options: layout), first)
    }

    func testReordersAnObviousCrossingAndLeavesCanonicalPositionsUnchanged() throws {
        let frames = ["a": box(0, 0), "b": box(0, 56), "c": box(120, 0), "d": box(120, 56)]
        let edges = [("a", "d"), ("b", "c")]
        let changed = CanvasAutoLayout.layered(frames: frames, edges: edges, options: options)
        XCTAssertEqual(changed, ["c": CGPoint(x: 120, y: 56), "d": CGPoint(x: 120, y: 0)])
        let tidy = frames.map { id, frame in (id, CGRect(origin: changed[id] ?? frame.origin, size: frame.size)) }
        XCTAssertTrue(CanvasAutoLayout.layered(frames: Dictionary(uniqueKeysWithValues: tidy), edges: edges, options: options).isEmpty)
    }

    func testFractionalSizesSnapWithoutOverlap() throws {
        let frames = ["a": box(90.3, 90.1, 200.1, 1.1), "b": box(1, 1, 200.1, 1.1), "c": box(50, 50, 200.1, 1.1)]
        let result = CanvasAutoLayout.layered(frames: frames, edges: [("b", "c"), ("a", "c")],
            options: .init(columnGap: 0, rowGap: 0, origin: CGPoint(x: 12.3, y: 10.4)))
        XCTAssertEqual(result["b"], CGPoint(x: 12, y: 10))
        XCTAssertEqual(result["a"], CGPoint(x: 12, y: 12))
        XCTAssertEqual(result["c"], CGPoint(x: 213, y: 11))
    }

    func testPerformance100Nodes150Edges() {
        var frames: [String: CGRect] = [:]
        var edges: [(String, String)] = []
        for i in 0..<100 {
            let x = i * 47 % 1000, y = i * 73 % 500
            frames[String(i)] = box(CGFloat(x), CGFloat(y), 208, CGFloat(100 + i))
            if i < 90 { edges.append((String(i), String(i + 10))) }
            if i < 60 { edges.append((String(i), String(i + 11))) }
        }
        let clock = ContinuousClock()
        let start = clock.now
        let result = CanvasAutoLayout.layered(frames: frames, edges: edges, options: options)
        let elapsed = start.duration(to: clock.now)
        print("PC14 100 节点、150 连线：\(elapsed)")
        XCTAssertFalse(result.isEmpty)
        XCTAssertLessThan(elapsed, .milliseconds(50))
    }
}
