import SwiftUI
import USBMapCore

/// Finestra principale: barra laterale con i passi del flusso + area di dettaglio.
struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            Group {
                switch model.step {
                case .diagnostics: DiagnosticsView()
                case .assistant:   AssistantView()
                case .mapping:     MappingView()
                case .assignment:  AssignmentView()
                case .export:      ExportView()
                case .guide:       QuickGuideView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .navigationTitle(windowTitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.isDemo {
                    Text("DEMO").font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.25)))
                }
                Toggle(isOn: $model.liveMonitoring) {
                    Label(L("Live"), systemImage: model.liveMonitoring ? "dot.radiowaves.left.and.right" : "pause.circle")
                }
                .help(L("Aggiorna automaticamente quando colleghi o scolleghi un dispositivo"))
                Button { model.rescan() } label: { Label(L("Riscansiona"), systemImage: "arrow.clockwise") }
                    .help(L("Rilegge ora porte e dispositivi dall'IORegistry"))
                Button { model.openProject() } label: { Label(L("Apri"), systemImage: "folder") }
                    .help(L("Apri un progetto .usbmap salvato"))
                Button { model.saveProject() } label: { Label(L("Salva"), systemImage: "square.and.arrow.down") }
                    .help(L("Salva il progetto di mappatura (.usbmap)"))
            }
        }
        .alert("USB Port Mapper", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    private var windowTitle: String {
        let name = model.projectURL?.deletingPathExtension().lastPathComponent ?? L("Nuova mappatura")
        return model.hasUnsavedChanges ? L("%@ — modificato", name) : name
    }
}

private struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            List(selection: Binding<WorkflowStep?>(get: { model.step }, set: { if let s = $0 { model.step = s } })) {
                Section(L("Flusso guidato")) {
                    ForEach(WorkflowStep.allCases.filter { $0 != .guide }) { step in
                        Label(step.title, systemImage: step.symbol).tag(step)
                    }
                }
                Section(L("Aiuto")) {
                    Label(WorkflowStep.guide.title, systemImage: WorkflowStep.guide.symbol).tag(WorkflowStep.guide)
                }
            }
            .listStyle(.sidebar)

            // Riepilogo live del limite per ogni controller, sempre visibile.
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Porte attive per controller")).font(.caption).foregroundStyle(.secondary)
                ForEach(model.project.controllers) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.id).font(.caption.monospaced().bold())
                            if !c.hasNativeDriver {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                    .help(L("Controller senza driver nativo"))
                            }
                        }
                        LimitGauge(count: c.activeEndpointCount).scaleEffect(0.85, anchor: .leading)
                    }
                }
                if model.project.controllers.isEmpty {
                    Text(L("Nessun controller")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)

            Divider()
            Picker(selection: $model.language) {
                Text(L("Lingua di sistema")).tag("")
                Divider()
                ForEach(Loc.supportedLanguages) { lang in
                    Text(lang.name).tag(lang.code)
                }
            } label: {
                Image(systemName: "globe")
            }
            .help(L("Lingua"))
            .padding(10)
        }
    }
}
