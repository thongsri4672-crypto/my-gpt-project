import Foundation
import CoreGraphics
import SwiftUI

@MainActor
final class WorkflowEditorViewModel: ObservableObject {
    struct PendingWire { var fromNode: UUID; var fromPort: UUID; var current: CGPoint }
    struct ConfirmRequest: Identifiable {
        let id = UUID()
        let message: String
        let resolve: (Bool) -> Void
    }

    @Published var workflow: Workflow
    @Published var pendingWire: PendingWire?
    @Published var inspectedID: UUID?
    @Published var isRunning = false
    @Published var isPaused = false
    @Published var statusMessage = "Ready"
    @Published var confirmations: [ConfirmRequest] = []
    @Published var mode: ExecutionMode = .parallel {
        didSet { engine.mode = mode }
    }

    private let engine = WorkflowEngine()
    private let store: WorkflowStore
    private var dragOrigins: [UUID: CGPoint] = [:]

    init(workflow: Workflow, store: WorkflowStore) {
        var w = workflow
        w.resetRuntime()
        self.workflow = w
        self.store = store
        engine.onEvent = { [weak self] event in self?.apply(event) }
        engine.confirm = { [weak self] node in
            guard let self else { return false }
            return await self.requestConfirmation(node)
        }
    }

    // MARK: Graph editing

    func addNode(_ adapter: any NodeAdapter) {
        let n = workflow.nodes.count
        let p = CGPoint(x: 80 + CGFloat(n % 6) * 36, y: 80 + CGFloat(n % 6) * 36 + CGFloat(n / 6) * 200)
        workflow.nodes.append(adapter.makeNode(at: p))
        save()
    }

    func deleteNode(_ id: UUID) {
        workflow.nodes.removeAll { $0.id == id }
        workflow.edges.removeAll { $0.fromNode == id || $0.toNode == id }
        inspectedID = nil
        save()
    }

    func removeEdge(_ id: UUID) {
        workflow.edges.removeAll { $0.id == id }
        save()
    }

    func toggleEnabled(_ id: UUID) {
        mutate(id) { $0.isEnabled.toggle(); $0.status = $0.isEnabled ? .idle : .disabled }
        save()
    }

    func drag(_ id: UUID, by t: CGSize) {
        guard let i = workflow.nodes.firstIndex(where: { $0.id == id }) else { return }
        let origin = dragOrigins[id] ?? workflow.nodes[i].position
        dragOrigins[id] = origin
        workflow.nodes[i].position = CGPoint(x: max(0, origin.x + t.width), y: max(0, origin.y + t.height))
    }

    func endDrag(_ id: UUID) {
        dragOrigins[id] = nil
        save()
    }

    // MARK: Wiring

    func beginWire(from node: UUID, port: UUID, at p: CGPoint) {
        pendingWire = PendingWire(fromNode: node, fromPort: port, current: p)
    }

    func updateWire(to p: CGPoint) { pendingWire?.current = p }

    func endWire(at p: CGPoint) {
        defer { pendingWire = nil }
        guard let w = pendingWire else { return }
        for n in workflow.nodes {
            for (i, port) in n.inputs.enumerated() {
                let pt = Geometry.portPoint(n, index: i, output: false)
                if hypot(pt.x - p.x, pt.y - p.y) < 26 {
                    connect(fromNode: w.fromNode, fromPort: w.fromPort, toNode: n.id, toPort: port.id)
                    return
                }
            }
        }
    }

    @discardableResult
    func connect(fromNode: UUID, fromPort: UUID, toNode: UUID, toPort: UUID) -> Bool {
        guard fromNode != toNode else { return false }
        let duplicate = workflow.edges.contains {
            $0.fromPort == fromPort && $0.toPort == toPort
        }
        guard !duplicate, !reaches(from: toNode, to: fromNode) else { return false }
        workflow.edges.append(Edge(fromNode: fromNode, fromPort: fromPort, toNode: toNode, toPort: toPort))
        save()
        return true
    }

    /// True if `target` is reachable from `start` (adding target->start edge would form a cycle).
    private func reaches(from start: UUID, to target: UUID) -> Bool {
        var seen = Set<UUID>(), stack = [start]
        while let cur = stack.popLast() {
            if cur == target { return true }
            if !seen.insert(cur).inserted { continue }
            stack += workflow.edges.filter { $0.fromNode == cur }.map(\.toNode)
        }
        return false
    }

    func point(node: UUID, port: UUID, output: Bool) -> CGPoint? {
        guard let n = workflow.nodes.first(where: { $0.id == node }) else { return nil }
        let ports = output ? n.outputs : n.inputs
        guard let i = ports.firstIndex(where: { $0.id == port }) else { return nil }
        return Geometry.portPoint(n, index: i, output: output)
    }

    // MARK: Execution

    func run() {
        guard !isRunning else { return }
        isRunning = true
        isPaused = false
        save()
        let wf = workflow
        Task { await engine.run(wf, registry: AdapterRegistry.shared) }
    }

    func runSingle(_ id: UUID) {
        guard let node = workflow.nodes.first(where: { $0.id == id }) else { return }
        let wf = workflow
        Task { await engine.runSingle(node, in: wf, registry: AdapterRegistry.shared) }
    }

    func pause() { engine.pause(); isPaused = true; statusMessage = "Paused" }
    func resume() { engine.resume(); isPaused = false; statusMessage = "Running..." }
    func stop() { engine.stop(); isPaused = false }

    func answer(_ allow: Bool) {
        guard !confirmations.isEmpty else { return }
        confirmations.removeFirst().resolve(allow)
    }

    private func requestConfirmation(_ node: WorkflowNode) async -> Bool {
        await withCheckedContinuation { cont in
            confirmations.append(ConfirmRequest(
                message: "\"\(node.title)\" wants to perform a sensitive action. Allow it?",
                resolve: { cont.resume(returning: $0) }))
        }
    }

    private func apply(_ event: EngineEvent) {
        switch event {
        case .started:
            workflow.resetRuntime()
            isRunning = true
            statusMessage = "Running..."
        case .status(let id, let s):
            mutate(id) { $0.status = s }
        case .log(let id, let m):
            mutate(id) { $0.logs.append(LogEntry(message: m)) }
        case .error(let id, let m):
            mutate(id) { $0.lastError = m }
        case .finished(_, let message):
            isRunning = false
            isPaused = false
            statusMessage = message
        }
    }

    // MARK: Helpers

    private func mutate(_ id: UUID, _ change: (inout WorkflowNode) -> Void) {
        guard let i = workflow.nodes.firstIndex(where: { $0.id == id }) else { return }
        change(&workflow.nodes[i])
    }

    func save() { store.save(workflow) }
}
