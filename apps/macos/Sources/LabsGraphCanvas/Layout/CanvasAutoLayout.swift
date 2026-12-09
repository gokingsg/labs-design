import Foundation

/// 只处理画布坐标，不依赖视图、节点类型或文档状态。
public enum CanvasAutoLayout {
    public struct Options: Equatable, Sendable {
        public var columnGap: CGFloat
        public var rowGap: CGFloat
        public var origin: CGPoint?

        public init(columnGap: CGFloat, rowGap: CGFloat, origin: CGPoint? = nil) {
            self.columnGap = columnGap
            self.rowGap = rowGap
            self.origin = origin
        }
    }

    /// 返回发生变化的节点左上角；忽略不在 frames 中的端点。
    public static func layered(frames: [String: CGRect], edges: [(String, String)], options: Options) -> [String: CGPoint] {
        let ids = frames.keys.filter { id in
            guard let f = frames[id] else { return false }
            return !f.isNull && [f.minX, f.minY, f.maxX, f.maxY].allSatisfy(\.isFinite)
        }.sorted { a, b in
            let ay = frames[a]!.minY, by = frames[b]!.minY
            return ay == by ? a < b : ay < by
        }
        guard !ids.isEmpty else { return [:] }
        let boxes = ids.map { frames[$0]! }
        let index = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        var outgoing = [[Int]](repeating: [], count: ids.count)
        var connected = [Bool](repeating: false, count: ids.count)
        var roots: [Int] = []
        for (source, target) in edges {
            guard let a = index[source], let b = index[target] else { continue }
            if outgoing[a].isEmpty { roots.append(a) }
            outgoing[a].append(b)
            connected[a] = true; connected[b] = true
        }

        // 按边的输入次序走深度优先搜索；只丢弃指向当前路径的回边。
        // 逆完成次序是断环后的拓扑序。显式栈避免长链递归。
        var active = [Bool](repeating: false, count: ids.count)
        var visited = active
        var finished: [Int] = []
        var dag = [[Int]](repeating: [], count: ids.count)
        for root in roots where !visited[root] {
            var stack = [(node: root, next: 0)]
            visited[root] = true; active[root] = true
            while let top = stack.last {
                if top.next == outgoing[top.node].count {
                    finished.append(top.node); active[top.node] = false
                    stack.removeLast()
                    continue
                }
                stack[stack.count - 1].next += 1
                let target = outgoing[top.node][top.next]
                guard !active[target] else { continue }
                dag[top.node].append(target)
                if !visited[target] {
                    visited[target] = true; active[target] = true
                    stack.append((target, 0))
                }
            }
        }
        var layer = [Int](repeating: 0, count: ids.count)
        for a in finished.reversed() {
            for b in dag[a] { layer[b] = max(layer[b], layer[a] + 1) }
        }
        let isolatedLayer = connected.contains(true) ? (layer.max() ?? 0) + 1 : 0
        for i in ids.indices where !connected[i] { layer[i] = isolatedLayer }
        var columns = [[Int]](repeating: [], count: (layer.max() ?? 0) + 1)
        var above = [[Int]](repeating: [], count: ids.count), below = above
        for a in ids.indices {
            columns[layer[a]].append(a)
            for b in dag[a] where layer[b] == layer[a] + 1 {
                below[a].append(b); above[b].append(a)
            }
        }

        var rank = layer
        for column in columns { for (r, i) in column.enumerated() { rank[i] = r } }
        for pass in 0..<4 {
            let forward = pass.isMultiple(of: 2)
            for step in columns.indices {
                let col = forward ? step : columns.count - 1 - step
                let scored = columns[col].map { i -> (id: Int, center: Double) in
                    let neighbors = forward ? above[i] : below[i]
                    let center = neighbors.isEmpty ? Double(rank[i]) : Double(neighbors.reduce(0) { $0 + rank[$1] }) / Double(neighbors.count)
                    return (i, center)
                }
                columns[col] = scored.sorted {
                    $0.center == $1.center ? rank[$0.id] < rank[$1.id] : $0.center < $1.center
                }.map(\.id)
                for (r, i) in columns[col].enumerated() { rank[i] = r }
            }
        }

        let nominal = options.origin ?? CGPoint(x: boxes.map(\.minX).min()!, y: boxes.map(\.minY).min()!)
        let rowGap = max(0, options.rowGap), columnGap = max(0, options.columnGap)
        func rowPitch(_ i: Int) -> CGFloat { (boxes[i].height + rowGap).rounded(.up) }
        let heights = columns.map { column in
            column.dropLast().reduce(CGFloat.zero) { $0 + rowPitch($1) } + (column.last.map { boxes[$0].height } ?? 0)
        }
        let tallest = heights.max() ?? 0
        var x = nominal.x.rounded()
        var moved: [String: CGPoint] = [:]
        for (col, column) in columns.enumerated() {
            var y = (nominal.y + (tallest - heights[col]) / 2).rounded()
            for i in column {
                let point = CGPoint(x: x, y: y)
                if point != boxes[i].origin { moved[ids[i]] = point }
                y += rowPitch(i)
            }
            x += ((column.map { boxes[$0].width }.max() ?? 0) + columnGap).rounded(.up)
        }
        return moved
    }
}
