import Foundation
import CoreGraphics

/// Saves each workflow as a JSON file in Documents/Workflows (visible in Files app if enabled).
@MainActor
final class WorkflowStore: ObservableObject {
    @Published private(set) var workflows: [Workflow] = []
    private let dir: URL

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Workflows", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
        if workflows.isEmpty { save(SampleWorkflows.codeReview()) }
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        workflows = files.filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? Self.decoder.decode(Workflow.self, from: $0) }
            .map { var w = $0; w.resetRuntime(); return w }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ workflow: Workflow) {
        var w = workflow
        w.updatedAt = Date()
        w.resetRuntime()
        if let data = try? Self.encoder.encode(w) {
            try? data.write(to: dir.appendingPathComponent("\(w.id).json"), options: .atomic)
        }
        if let i = workflows.firstIndex(where: { $0.id == w.id }) { workflows[i] = w }
        else { workflows.insert(w, at: 0) }
    }

    func create(name: String) -> Workflow {
        let w = Workflow(name: name)
        save(w)
        return w
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(id).json"))
        workflows.removeAll { $0.id == id }
    }

    func exportJSON(_ workflow: Workflow) -> Data? { try? Self.encoder.encode(workflow) }
}

@MainActor
enum SampleWorkflows {
    /// Input -> AI (mock) -> Condition -> [true] Template -> AI review (mock) -> Output
    ///                                  -> [false] Output (rejected)
    static func codeReview() -> Workflow {
        let r = AdapterRegistry.shared
        func make(_ type: String, _ title: String, _ x: CGFloat, _ y: CGFloat) -> WorkflowNode {
            var n = r.adapter(for: type)!.makeNode(at: CGPoint(x: x, y: y))
            n.title = title
            return n
        }
        let input = make("core.input", "Prompt", 60, 80)
        let gen = make("mock.ai", "Code Generation (Mock)", 300, 80)
        let cond = make("core.condition", "Has code?", 540, 80)
        let tmpl = make("core.template", "Review Prompt", 780, 60)
        let review = make("mock.ai", "Review (Mock)", 1020, 60)
        let ok = make("core.log", "Approved", 1260, 60)
        let bad = make("core.log", "Rejected", 780, 260)

        var wf = Workflow(name: "Sample: Generate and Review",
                          nodes: [input, gen, cond, tmpl, review, ok, bad])
        wf.connect(input, "text", gen, "prompt")
        wf.connect(gen, "text", cond, "input")
        wf.connect(cond, "true", tmpl, "input")
        wf.connect(cond, "false", bad, "input")
        wf.connect(tmpl, "text", review, "prompt")
        wf.connect(review, "text", ok, "input")
        return wf
    }
}
