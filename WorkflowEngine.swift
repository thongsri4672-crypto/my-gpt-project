import Foundation

enum ExecutionMode: String, CaseIterable, Sendable {
    case sequential, parallel
}

enum EngineEvent {
    case started
    case status(UUID, NodeStatus)
    case log(UUID, String)
    case error(UUID, String)
    case finished(success: Bool, message: String)
}

enum EngineError: LocalizedError {
    case cycle
    var errorDescription: String? { "The workflow contains a cycle." }
}

/// Runs a workflow in dependency order.
/// - Sequential: one node at a time (ordered by `executionOrder`, then title).
/// - Parallel: all independent nodes of a layer run concurrently.
/// - Conditional: a node whose connected inputs received no value is skipped.
/// - Pause/Resume: takes effect between nodes/layers.
/// - Retry: per-node `maxRetries` with linear backoff.
@MainActor
final class WorkflowEngine {
    var mode: ExecutionMode = .parallel
    var onEvent: (EngineEvent) -> Void = { _ in }
    var confirm: (WorkflowNode) async -> Bool = { _ in true }

    private(set) var outputs: [UUID: [String: String]] = [:]
    private var isPaused = false
    private var stopRequested = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var succeeded = 0, failed = 0, skipped = 0

    func pause() { isPaused = true }
    func resume() {
        isPaused = false
        let w = waiters; waiters = []
        w.forEach { $0.resume() }
    }
    func stop() { stopRequested = true; resume() }

    private func waitIfPaused() async {
        while isPaused {
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    // MARK: Full run

    func run(_ wf: Workflow, registry: AdapterRegistry) async {
        outputs = [:]; isPaused = false; stopRequested = false
        succeeded = 0; failed = 0; skipped = 0
        onEvent(.started)

        let layers: [[WorkflowNode]]
        do { layers = try plan(wf) } catch {
            onEvent(.finished(success: false, message: error.localizedDescription)); return
        }

        outer: for layer in layers {
            if mode == .parallel {
                await waitIfPaused()
                if stopRequested { break outer }
                await withTaskGroup(of: Void.self) { group in
                    for node in layer {
                        group.addTask { await self.runNode(node, in: wf, registry: registry) }
                    }
                }
            } else {
                for node in layer {
                    await waitIfPaused()
                    if stopRequested { break outer }
                    await runNode(node, in: wf, registry: registry)
                }
            }
        }

        let summary = "\(succeeded) succeeded, \(failed) failed, \(skipped) skipped"
        onEvent(.finished(success: failed == 0 && !stopRequested,
                          message: stopRequested ? "Stopped. \(summary)" : "Done. \(summary)"))
    }

    /// Manual execution of one node, using outputs from earlier runs as its inputs.
    func runSingle(_ node: WorkflowNode, in wf: Workflow, registry: AdapterRegistry) async {
        stopRequested = false
        await runNode(node, in: wf, registry: registry, force: true)
        onEvent(.finished(success: failed == 0, message: "Manual run finished"))
    }

    // MARK: Planning (Kahn's algorithm, grouped into layers)

    private func plan(_ wf: Workflow) throws -> [[WorkflowNode]] {
        let ids = Set(wf.nodes.map(\.id))
        let edges = wf.edges.filter { ids.contains($0.fromNode) && ids.contains($0.toNode) }
        var indegree = [UUID: Int](uniqueKeysWithValues: wf.nodes.map { ($0.id, 0) })
        for e in edges { indegree[e.toNode, default: 0] += 1 }

        var remaining = wf.nodes
        var layers: [[WorkflowNode]] = []
        while !remaining.isEmpty {
            let ready = remaining.filter { indegree[$0.id] == 0 }
            if ready.isEmpty { throw EngineError.cycle }
            layers.append(ready.sorted {
                ($0.executionOrder ?? Int.max, $0.title) < ($1.executionOrder ?? Int.max, $1.title)
            })
            let readyIDs = Set(ready.map(\.id))
            for e in edges where readyIDs.contains(e.fromNode) { indegree[e.toNode, default: 0] -= 1 }
            remaining.removeAll { readyIDs.contains($0.id) }
        }
        return layers
    }

    // MARK: One node

    private func runNode(_ node: WorkflowNode, in wf: Workflow,
                         registry: AdapterRegistry, force: Bool = false) async {
        let id = node.id
        guard node.isEnabled else { onEvent(.status(id, .disabled)); return }

        // Gather inputs from upstream outputs.
        let incoming = wf.edges.filter { $0.toNode == id }
        var inputs: [String: String] = [:]
        var gotValue = false
        for e in incoming {
            guard let src = wf.nodes.first(where: { $0.id == e.fromNode }),
                  let outName = src.outputs.first(where: { $0.id == e.fromPort })?.name,
                  let inName = node.inputs.first(where: { $0.id == e.toPort })?.name,
                  let value = outputs[e.fromNode]?[outName] else { continue }
            inputs[inName] = inputs[inName].map { $0 + "\n" + value } ?? value
            gotValue = true
        }
        if !force && !incoming.isEmpty && !gotValue {
            skipped += 1
            onEvent(.log(id, "Skipped: no upstream data"))
            onEvent(.status(id, .skipped))
            return
        }

        guard let adapter = registry.adapter(for: node.type) else {
            fail(id, "No adapter registered for type '\(node.type)'")
            return
        }
        if adapter.requiresConfirmation {
            onEvent(.log(id, "Waiting for confirmation"))
            guard await confirm(node) else { fail(id, "Denied by user"); return }
        }

        onEvent(.status(id, .running))
        let ctx = NodeContext(nodeID: id, inputs: inputs, config: node.config)
        var attempt = 0
        while true {
            do {
                let out = try await adapter.execute(ctx)
                outputs[id] = out
                let preview = (out.isEmpty ? inputs : out).values.joined(separator: " | ").prefix(120)
                onEvent(.log(id, "OK: \(preview)"))
                onEvent(.status(id, .succeeded))
                succeeded += 1
                return
            } catch {
                if attempt < node.maxRetries && !stopRequested {
                    attempt += 1
                    onEvent(.log(id, "Failed (\(error.localizedDescription)). Retry \(attempt)/\(node.maxRetries)"))
                    try? await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
                    continue
                }
                fail(id, error.localizedDescription)
                return
            }
        }
    }

    private func fail(_ id: UUID, _ message: String) {
        failed += 1
        onEvent(.error(id, message))
        onEvent(.log(id, "Error: \(message)"))
        onEvent(.status(id, .failed))
    }
}
