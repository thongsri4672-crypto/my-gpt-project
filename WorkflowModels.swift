import Foundation
import CoreGraphics

enum NodeStatus: String, Codable, Sendable {
    case idle, running, succeeded, failed, skipped, disabled
}

struct Port: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
}

struct LogEntry: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var date = Date()
    var message: String
}

struct WorkflowNode: Codable, Identifiable, Sendable {
    var id = UUID()
    var type: String                 // NodeAdapter.typeID
    var title: String
    var position: CGPoint            // top-left, canvas coordinates
    var config: [String: String] = [:]
    var inputs: [Port] = []
    var outputs: [Port] = []
    var isEnabled = true
    var maxRetries = 0
    var executionOrder: Int? = nil   // manual order within the same layer
    var status: NodeStatus = .idle
    var logs: [LogEntry] = []
    var lastError: String? = nil
}

struct Edge: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var fromNode: UUID
    var fromPort: UUID
    var toNode: UUID
    var toPort: UUID
}

struct Workflow: Codable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var nodes: [WorkflowNode] = []
    var edges: [Edge] = []
    var updatedAt = Date()

    mutating func resetRuntime() {
        for i in nodes.indices {
            nodes[i].status = nodes[i].isEnabled ? .idle : .disabled
            nodes[i].logs = []
            nodes[i].lastError = nil
        }
    }

    /// Connect by port NAME (used for building samples).
    mutating func connect(_ a: WorkflowNode, _ out: String, _ b: WorkflowNode, _ inp: String) {
        guard let from = a.outputs.first(where: { $0.name == out }),
              let to = b.inputs.first(where: { $0.name == inp }) else { return }
        edges.append(Edge(fromNode: a.id, fromPort: from.id, toNode: b.id, toPort: to.id))
    }
}

/// Shared by the canvas and the view model so wires and hit-testing line up exactly.
enum Geometry {
    static let nodeWidth: CGFloat = 180
    static let headerHeight: CGFloat = 36
    static let rowHeight: CGFloat = 26
    static let footer: CGFloat = 8

    static func rows(_ n: WorkflowNode) -> Int { max(n.inputs.count, n.outputs.count, 1) }

    static func height(_ n: WorkflowNode) -> CGFloat {
        headerHeight + CGFloat(rows(n)) * rowHeight + footer
    }

    static func portPoint(_ n: WorkflowNode, index: Int, output: Bool) -> CGPoint {
        CGPoint(x: n.position.x + (output ? nodeWidth : 0),
                y: n.position.y + headerHeight + rowHeight * (CGFloat(index) + 0.5))
    }
}
