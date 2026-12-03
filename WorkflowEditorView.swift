import SwiftUI

// MARK: - Entry point (drop this into the "Workflow Editor" tab)

struct WorkflowHubView: View {
    @StateObject private var store = WorkflowStore()

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.workflows) { wf in
                    NavigationLink(value: wf.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wf.name).font(.headline)
                            Text("\(wf.nodes.count) nodes · \(wf.edges.count) wires")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { store.workflows[$0].id }.forEach(store.delete) }
            }
            .navigationTitle("Workflows")
            .navigationDestination(for: UUID.self) { id in
                if let wf = store.workflows.first(where: { $0.id == id }) {
                    WorkflowEditorView(workflow: wf, store: store)
                }
            }
            .toolbar {
                Button { _ = store.create(name: "New Workflow \(store.workflows.count + 1)") } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Editor

struct WorkflowEditorView: View {
    @StateObject private var vm: WorkflowEditorViewModel

    init(workflow: Workflow, store: WorkflowStore) {
        _vm = StateObject(wrappedValue: WorkflowEditorViewModel(workflow: workflow, store: store))
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            canvas.frame(width: 3000, height: 3000, alignment: .topLeading)
        }
        .background(Color(red: 0.04, green: 0.05, blue: 0.09))
        .navigationTitle(vm.workflow.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) {
            Text(vm.statusMessage)
                .font(.footnote.monospaced())
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.ultraThinMaterial)
        }
        .sheet(isPresented: Binding(
            get: { vm.inspectedID != nil },
            set: { if !$0 { vm.inspectedID = nil; vm.save() } })
        ) {
            NodeInspectorView(vm: vm)
                .presentationDetents([.medium, .large])
        }
        .alert("Confirm action",
               isPresented: Binding(get: { !vm.confirmations.isEmpty }, set: { _ in })) {
            Button("Allow") { vm.answer(true) }
            Button("Deny", role: .cancel) { vm.answer(false) }
        } message: {
            Text(vm.confirmations.first?.message ?? "")
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Menu {
                ForEach(AdapterRegistry.shared.all, id: \.typeID) { a in
                    Button("\(a.category) · \(a.displayName)\(a.isMock ? " (mock)" : "")") {
                        vm.addNode(a)
                    }
                }
            } label: { Image(systemName: "plus.square.on.square") }

            Menu {
                Picker("Mode", selection: $vm.mode) {
                    ForEach(ExecutionMode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
            } label: { Image(systemName: "slider.horizontal.3") }

            if vm.isRunning {
                Button { vm.isPaused ? vm.resume() : vm.pause() } label: {
                    Image(systemName: vm.isPaused ? "play.fill" : "pause.fill")
                }
                Button { vm.stop() } label: { Image(systemName: "stop.fill") }
            } else {
                Button { vm.run() } label: { Image(systemName: "play.circle.fill") }
            }
        }
    }

    // MARK: Canvas

    private var canvas: some View {
        ZStack(alignment: .topLeading) {
            GridBackground()

            ForEach(vm.workflow.edges) { edge in
                if let a = vm.point(node: edge.fromNode, port: edge.fromPort, output: true),
                   let b = vm.point(node: edge.toNode, port: edge.toPort, output: false) {
                    WireShape(from: a, to: b)
                        .stroke(Color.cyan.opacity(0.8), lineWidth: 2)
                        .allowsHitTesting(false)
                    Button { vm.removeEdge(edge.id) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.75), .black.opacity(0.6))
                    }
                    .offset(x: (a.x + b.x) / 2 - 10, y: (a.y + b.y) / 2 - 10)
                }
            }

            if let w = vm.pendingWire,
               let a = vm.point(node: w.fromNode, port: w.fromPort, output: true) {
                WireShape(from: a, to: w.current)
                    .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .allowsHitTesting(false)
            }

            ForEach(vm.workflow.nodes) { node in
                NodeCardView(
                    node: node,
                    isMock: AdapterRegistry.shared.adapter(for: node.type)?.isMock ?? false,
                    selected: vm.inspectedID == node.id,
                    onTap: { vm.inspectedID = node.id },
                    onDrag: { vm.drag(node.id, by: $0) },
                    onDragEnd: { vm.endDrag(node.id) })
                .offset(x: node.position.x, y: node.position.y)
            }

            ForEach(vm.workflow.nodes) { node in
                ForEach(Array(node.inputs.enumerated()), id: \.element.id) { i, _ in
                    portDot(at: Geometry.portPoint(node, index: i, output: false), color: .orange)
                }
                ForEach(Array(node.outputs.enumerated()), id: \.element.id) { i, port in
                    portDot(at: Geometry.portPoint(node, index: i, output: true), color: .cyan)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
                                .onChanged { g in
                                    if vm.pendingWire == nil {
                                        vm.beginWire(from: node.id, port: port.id, at: g.location)
                                    }
                                    vm.updateWire(to: g.location)
                                }
                                .onEnded { vm.endWire(at: $0.location) })
                }
            }
        }
        .coordinateSpace(name: "canvas")
    }

    private func portDot(at p: CGPoint, color: Color) -> some View {
        Circle().fill(color)
            .frame(width: 14, height: 14)
            .overlay(Circle().stroke(.black.opacity(0.5), lineWidth: 1))
            .padding(10)                       // larger touch target
            .contentShape(Rectangle())
            .offset(x: p.x - 17, y: p.y - 17)
    }
}

// MARK: - Pieces

struct GridBackground: View {
    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            var x: CGFloat = 0
            while x < size.width {
                var y: CGFloat = 0
                while y < size.height {
                    path.addRect(CGRect(x: x, y: y, width: 2, height: 2))
                    y += 40
                }
                x += 40
            }
            ctx.fill(path, with: .color(.white.opacity(0.08)))
        }
        .allowsHitTesting(false)
    }
}

struct WireShape: Shape {
    var from: CGPoint
    var to: CGPoint
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: from)
        let dx = max(50, abs(to.x - from.x) / 2)
        p.addCurve(to: to,
                   control1: CGPoint(x: from.x + dx, y: from.y),
                   control2: CGPoint(x: to.x - dx, y: to.y))
        return p
    }
}

struct NodeCardView: View {
    let node: WorkflowNode
    let isMock: Bool
    let selected: Bool
    var onTap: () -> Void
    var onDrag: (CGSize) -> Void
    var onDragEnd: () -> Void

    private var statusColor: Color {
        switch node.status {
        case .idle: return .gray
        case .running: return .blue
        case .succeeded: return .green
        case .failed: return .red
        case .skipped: return .orange
        case .disabled: return .gray.opacity(0.4)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(node.title).font(.caption.bold()).lineLimit(1)
                Spacer(minLength: 0)
                if isMock {
                    Text("MOCK").font(.system(size: 8, weight: .heavy))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Capsule().fill(.yellow.opacity(0.85)))
                        .foregroundStyle(.black)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: Geometry.headerHeight)
            .background(Color.white.opacity(0.08))
            .gesture(
                DragGesture()
                    .onChanged { onDrag($0.translation) }
                    .onEnded { _ in onDragEnd() })

            ForEach(0..<Geometry.rows(node), id: \.self) { i in
                HStack {
                    Text(i < node.inputs.count ? node.inputs[i].name : "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(i < node.outputs.count ? node.outputs[i].name : "")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(height: Geometry.rowHeight)
            }
            Spacer(minLength: 0)
        }
        .frame(width: Geometry.nodeWidth, height: Geometry.height(node))
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.09, green: 0.1, blue: 0.16)))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(selected ? Color.cyan : statusColor.opacity(0.6), lineWidth: selected ? 2 : 1))
        .opacity(node.isEnabled ? 1 : 0.5)
        .onTapGesture(perform: onTap)
    }
}

// MARK: - Inspector

struct NodeInspectorView: View {
    @ObservedObject var vm: WorkflowEditorViewModel

    var body: some View {
        NavigationStack {
            if let id = vm.inspectedID,
               let i = vm.workflow.nodes.firstIndex(where: { $0.id == id }) {
                let node = vm.workflow.nodes[i]
                Form {
                    Section("Node") {
                        TextField("Title", text: $vm.workflow.nodes[i].title)
                        Toggle("Enabled", isOn: $vm.workflow.nodes[i].isEnabled)
                        Stepper("Retries: \(node.maxRetries)", value: $vm.workflow.nodes[i].maxRetries, in: 0...5)
                        Stepper("Order: \(node.executionOrder.map(String.init) ?? "auto")",
                                onIncrement: { vm.workflow.nodes[i].executionOrder = (node.executionOrder ?? 0) + 1 },
                                onDecrement: {
                                    let v = (node.executionOrder ?? 1) - 1
                                    vm.workflow.nodes[i].executionOrder = v < 0 ? nil : v
                                })
                        Text("Type: \(node.type)").font(.caption).foregroundStyle(.secondary)
                    }
                    if !node.config.isEmpty {
                        Section("Settings") {
                            ForEach(node.config.keys.sorted(), id: \.self) { key in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(key).font(.caption).foregroundStyle(.secondary)
                                    TextField(key, text: $vm.workflow.nodes[i].config[key, default: ""], axis: .vertical)
                                }
                            }
                        }
                    }
                    Section("Run") {
                        Button("Run this node only") { vm.runSingle(id) }
                    }
                    if let err = node.lastError {
                        Section("Error") { Text(err).foregroundStyle(.red) }
                    }
                    Section("Logs") {
                        if node.logs.isEmpty { Text("No logs yet").foregroundStyle(.secondary) }
                        ForEach(node.logs) { Text($0.message).font(.caption.monospaced()) }
                    }
                    Section {
                        Button("Delete node", role: .destructive) { vm.deleteNode(id) }
                    }
                }
                .navigationTitle(node.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Done") { vm.inspectedID = nil; vm.save() }
                }
            } else {
                Text("Node not found").foregroundStyle(.secondary)
            }
        }
    }
}
