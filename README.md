# Node-Based Workflow (Open World AI Studio)

Requires iOS 16+, Swift 5.9+. These files have not been compiled yet. Please build them in Xcode and send me any errors.

## Install
1. In Xcode create an iOS App (SwiftUI) project.
2. Drag the 6 `.swift` files into the project.
3. In your `@main` App: `WindowGroup { WorkflowHubView() }`
   (or put `WorkflowHubView()` in the "Workflow Editor" tab of your main navigation).

## Files
| File | Role |
|---|---|
| WorkflowModels.swift | Node, Port, Edge, Workflow (Codable), canvas geometry |
| NodeAdapter.swift | `NodeAdapter` protocol, `AdapterRegistry`, built-in adapters |
| WorkflowEngine.swift | Topological planner, sequential/parallel run, conditions, pause/resume/stop, retry, confirmation |
| WorkflowStore.swift | JSON persistence (Documents/Workflows), sample workflow |
| WorkflowEditorViewModel.swift | Editing, wiring rules (no cycles/duplicates), run control |
| WorkflowEditorView.swift | Canvas, draggable nodes, wires, inspector, workflow list |

## Using the editor
- Plus-square menu: add a node. Drag a node by its header. Tap a node: inspector (title, enable, retries, order, settings, logs, delete).
- Drag from a cyan output dot to an orange input dot to connect. Tap the x on a wire to disconnect.
- Slider menu: Sequential or Parallel. Play/Pause/Stop run the whole workflow.

## Add a new integration (e.g. Claude, GitHub, Unity)
```swift
struct ClaudeAdapter: NodeAdapter {
    let typeID = "ai.claude"
    let displayName = "Claude"
    let category = "AI"
    let requiresConfirmation = true
    let inputPorts = ["prompt"]
    let outputPorts = ["text"]
    func execute(_ ctx: NodeContext) async throws -> [String: String] {
        // read the API key from Keychain, call your backend over HTTPS
        return ["text": "..."]
    }
}
// at startup:
AdapterRegistry.shared.register(ClaudeAdapter())
```
Return only the output ports that should fire. Omitted ports emit nothing and downstream nodes are skipped (this is how the Condition node branches).

## Real vs mock
| Adapter | Status |
|---|---|
| Manual Input, Template, Condition, Delay, Output | Real |
| HTTP Request (https only, asks for confirmation) | Real |
| AI (Mock) | MOCK, returns fake text, shows a MOCK badge |

## Known limits / next steps
- A disabled or failed node causes its downstream nodes to be skipped.
- Pause takes effect between nodes, not mid-request.
- Keychain credential store and a per-adapter connection-validation step are not included here yet.
- Several confirmations at the same moment (parallel sensitive nodes) may need a queue-aware alert.
