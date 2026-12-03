import Foundation
import CoreGraphics

struct NodeContext: Sendable {
    let nodeID: UUID
    let inputs: [String: String]   // keyed by input port name
    let config: [String: String]
}

enum AdapterError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let m): return m }
    }
}

/// Every integration (AI provider, GitHub, Unity, REST...) is one NodeAdapter.
/// Return only the output ports that should "fire": ports you omit emit nothing,
/// and downstream nodes that receive nothing are skipped. This is how conditions work.
protocol NodeAdapter: Sendable {
    var typeID: String { get }
    var displayName: String { get }
    var category: String { get }
    var isMock: Bool { get }
    var requiresConfirmation: Bool { get }
    var inputPorts: [String] { get }
    var outputPorts: [String] { get }
    var defaultConfig: [String: String] { get }
    func execute(_ ctx: NodeContext) async throws -> [String: String]
}

extension NodeAdapter {
    var category: String { "General" }
    var isMock: Bool { false }
    var requiresConfirmation: Bool { false }
    var defaultConfig: [String: String] { [:] }

    func makeNode(at p: CGPoint) -> WorkflowNode {
        WorkflowNode(type: typeID, title: displayName, position: p,
                     config: defaultConfig,
                     inputs: inputPorts.map { Port(name: $0) },
                     outputs: outputPorts.map { Port(name: $0) })
    }
}

@MainActor
final class AdapterRegistry {
    static let shared = AdapterRegistry()
    private var table: [String: any NodeAdapter] = [:]

    private init() {
        // Built-ins. Third-party plugins call register(_:) the same way.
        [ManualInputAdapter(), TemplateAdapter(), ConditionAdapter(),
         DelayAdapter(), HTTPRequestAdapter(), MockAIAdapter(), LogOutputAdapter()]
            .forEach { register($0) }
    }

    func register(_ adapter: any NodeAdapter) { table[adapter.typeID] = adapter }
    func unregister(_ typeID: String) { table[typeID] = nil }
    func adapter(for typeID: String) -> (any NodeAdapter)? { table[typeID] }
    var all: [any NodeAdapter] {
        table.values.sorted { ($0.category, $0.displayName) < ($1.category, $1.displayName) }
    }
}

// MARK: - Built-in adapters

struct ManualInputAdapter: NodeAdapter {
    let typeID = "core.input"
    let displayName = "Manual Input"
    let category = "Core"
    let inputPorts: [String] = []
    let outputPorts = ["text"]
    var defaultConfig: [String: String] { ["text": "Write a Swift function that spawns NPCs"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        ["text": ctx.config["text"] ?? ""]
    }
}

struct TemplateAdapter: NodeAdapter {
    let typeID = "core.template"
    let displayName = "Template"
    let category = "Core"
    let inputPorts = ["input"]
    let outputPorts = ["text"]
    var defaultConfig: [String: String] { ["template": "Review this:\n{{input}}"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        let t = ctx.config["template"] ?? "{{input}}"
        return ["text": t.replacingOccurrences(of: "{{input}}", with: ctx.inputs["input"] ?? "")]
    }
}

/// Conditional execution: routes input to "true" or "false"; the other branch is skipped.
struct ConditionAdapter: NodeAdapter {
    let typeID = "core.condition"
    let displayName = "Condition"
    let category = "Core"
    let inputPorts = ["input"]
    let outputPorts = ["true", "false"]
    var defaultConfig: [String: String] { ["contains": "func"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        let value = ctx.inputs["input"] ?? ""
        let needle = ctx.config["contains"] ?? ""
        let hit = needle.isEmpty || value.localizedCaseInsensitiveContains(needle)
        return [hit ? "true" : "false": value]
    }
}

struct DelayAdapter: NodeAdapter {
    let typeID = "core.delay"
    let displayName = "Delay"
    let category = "Core"
    let inputPorts = ["input"]
    let outputPorts = ["output"]
    var defaultConfig: [String: String] { ["seconds": "1"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        let s = Double(ctx.config["seconds"] ?? "1") ?? 1
        try await Task.sleep(nanoseconds: UInt64(max(0, s) * 1_000_000_000))
        return ["output": ctx.inputs["input"] ?? ""]
    }
}

/// REAL integration: generic HTTPS request. Marked sensitive, so the user must confirm.
/// (API keys should be added via Keychain-backed credentials, never in config.)
struct HTTPRequestAdapter: NodeAdapter {
    let typeID = "net.http"
    let displayName = "HTTP Request"
    let category = "Network"
    let requiresConfirmation = true
    let inputPorts = ["body"]
    let outputPorts = ["response", "status"]
    var defaultConfig: [String: String] { ["url": "https://example.com", "method": "GET"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        guard let url = URL(string: ctx.config["url"] ?? ""), url.scheme == "https" else {
            throw AdapterError.invalid("URL must be a valid https:// address")
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = (ctx.config["method"] ?? "GET").uppercased()
        if let body = ctx.inputs["body"], req.httpMethod != "GET" {
            req.httpBody = Data(body.utf8)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw AdapterError.invalid("HTTP \(code)") }
        return ["response": String(decoding: data, as: UTF8.self), "status": String(code)]
    }
}

/// MOCK: stands in for Claude / ChatGPT / Gemini until a real provider adapter is added.
struct MockAIAdapter: NodeAdapter {
    let typeID = "mock.ai"
    let displayName = "AI (Mock)"
    let category = "AI"
    let isMock = true
    let inputPorts = ["prompt"]
    let outputPorts = ["text"]
    var defaultConfig: [String: String] { ["provider": "mock"] }
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        try await Task.sleep(nanoseconds: 600_000_000)
        let p = ctx.inputs["prompt"] ?? ""
        return ["text": "[MOCK] func generated() { /* from: \(p.prefix(40)) */ }"]
    }
}

struct LogOutputAdapter: NodeAdapter {
    let typeID = "core.log"
    let displayName = "Output"
    let category = "Core"
    let inputPorts = ["input"]
    let outputPorts: [String] = []
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        [:]
    }
}
