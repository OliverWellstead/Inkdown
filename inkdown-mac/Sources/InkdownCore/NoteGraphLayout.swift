import CoreGraphics
import Foundation

/// A deterministic force-directed position for one note-graph node.
public struct NoteGraphPosition: Identifiable, Equatable, Sendable {
    public let node: NoteGraphNode
    public let point: CGPoint
    public var id: UUID { node.id }

    public init(node: NoteGraphNode, point: CGPoint) {
        self.node = node
        self.point = point
    }
}

/// The note-graph layout lives in the core target so it can be benchmarked
/// without mounting SwiftUI. The view caches the result by nodes/edges/size.
public enum NoteGraphLayout {
    public static func compute(
        nodes: [NoteGraphNode],
        edges: [NoteGraphEdge],
        in size: CGSize,
        iterations: Int = 40
    ) -> [NoteGraphPosition] {
        guard !nodes.isEmpty else { return [] }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = max(80, min(size.width, size.height) * 0.34)
        var positions: [CGPoint] = []
        positions.reserveCapacity(nodes.count)
        var indexByID: [UUID: Int] = [:]
        indexByID.reserveCapacity(nodes.count)
        for (index, node) in nodes.enumerated() {
            let angle = Double(index) / Double(nodes.count) * .pi * 2
            positions.append(CGPoint(
                x: center.x + CGFloat(cos(angle)) * radius,
                y: center.y + CGFloat(sin(angle)) * radius
            ))
            indexByID[node.id] = index
        }

        // A large vault gets fewer relaxation steps; the alternative is a
        // multi-second hang on the first graph open. Array-indexed math avoids
        // a dictionary lookup for every pair and force update.
        let effectiveIterations = nodes.count > 220
            ? min(max(1, iterations), 24)
            : max(1, iterations)
        let count = nodes.count
        for _ in 0..<effectiveIterations {
            var forces = Array(repeating: CGVector.zero, count: count)
            for i in 0..<count {
                let a = positions[i]
                for j in (i + 1)..<count {
                    let b = positions[j]
                    var dx = a.x - b.x
                    var dy = a.y - b.y
                    let squared = max(64, dx * dx + dy * dy)
                    let distance = sqrt(squared)
                    dx /= distance
                    dy /= distance
                    let push = CGFloat(5200 / Double(squared))
                    forces[i].dx += dx * push
                    forces[i].dy += dy * push
                    forces[j].dx -= dx * push
                    forces[j].dy -= dy * push
                }
            }
            for edge in edges {
                guard let sourceIndex = indexByID[edge.source],
                      let targetIndex = indexByID[edge.target] else { continue }
                let a = positions[sourceIndex]
                let b = positions[targetIndex]
                var dx = b.x - a.x
                var dy = b.y - a.y
                let distance = max(10, sqrt(dx * dx + dy * dy))
                dx /= distance
                dy /= distance
                let pull = (distance - 120) * 0.012
                forces[sourceIndex].dx += dx * pull
                forces[sourceIndex].dy += dy * pull
                forces[targetIndex].dx -= dx * pull
                forces[targetIndex].dy -= dy * pull
            }
            for index in 0..<count {
                let point = positions[index]
                let force = forces[index]
                var next = CGPoint(
                    x: point.x + max(-14, min(14, force.dx)),
                    y: point.y + max(-14, min(14, force.dy))
                )
                next.x = max(70, min(size.width - 70, next.x))
                next.y = max(36, min(size.height - 36, next.y))
                positions[index] = next
            }
        }
        return nodes.indices.map { index in
            NoteGraphPosition(node: nodes[index], point: positions[index])
        }
    }
}
