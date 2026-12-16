import SwiftUI
import USBMapCore

/// Passo 2: griglia live delle porte. Quando colleghi un dispositivo, la porta si illumina.
struct MappingView: View {
    @EnvironmentObject var model: AppModel
    @State private var showOnlyTested = false

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 10)]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(model.project.controllers) { c in
                            controllerSection(c)
                        }
                    }
                    .padding(16)
                }
            }
            Divider()
            PortInspector()
                .frame(width: 300)
        }
    }

    // MARK: Barra superiore con istruzioni e ultimo evento

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Mappatura interattiva")).font(.title2.bold())
                    Text(L("Inserisci una chiavetta USB 2.0 e poi una USB 3.0 in ogni presa fisica: la porta corrispondente si evidenzia."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(L("Solo porte testate"), isOn: $showOnlyTested).toggleStyle(.switch).controlSize(.small)
                Button {
                    model.togglePairing()
                } label: {
                    Label(model.pairingActive ? L("Abbinamento attivo…") : L("Abbina presa (HS ↔ SS)"),
                          systemImage: model.pairingActive ? "link.circle.fill" : "link")
                }
                .buttonStyle(.bordered)
                .tint(model.pairingActive ? Color.orange : nil)
                .help(L("Attiva, poi inserisci nella STESSA presa un dispositivo USB 2.0 e uno USB 3.0: le due porte verranno collegate come companion."))
            }
            if model.pairingActive {
                Label(model.pairingFirstPortID == nil
                      ? L("Abbinamento: inserisci il primo dispositivo nella presa da abbinare.")
                      : L("Prima porta: %@. Ora inserisci nella stessa presa un dispositivo dell'altro tipo (2.0 ↔ 3.x).", model.pairingFirstPortID!),
                      systemImage: "hand.point.right.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            if let e = model.events.first {
                HStack(spacing: 8) {
                    Image(systemName: e.kind == .connected ? "bolt.horizontal.circle.fill" : "minus.circle")
                        .foregroundStyle(e.kind == .connected ? Color.green : Color.secondary)
                    Text(e.kind == .connected ? L("Collegato") : L("Scollegato")).bold()
                    Text(L("“%@” su %@ %@", e.deviceName, e.controllerID, e.portName))
                    if let s = e.speed { Text("· \(s.title)").foregroundStyle(.secondary) }
                    Spacer()
                    Text(e.date, style: .time).font(.caption).foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(e.kind == .connected ? 0.12 : 0.04)))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(16)
        .animation(.easeInOut, value: model.events.first?.id)
    }

    // MARK: Sezione per controller

    private func controllerSection(_ c: USBController) -> some View {
        let ports = showOnlyTested ? c.ports.filter { $0.wasTested || model.isOccupied($0.id) } : c.ports
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(c.id).font(.title3.monospaced().bold())
                Text(c.className).font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                LimitGauge(count: c.activeEndpointCount)
            }
            if ports.isEmpty {
                Text(c.hasNativeDriver ? L("Nessuna porta da mostrare.") : L("Controller senza driver: le porte non sono visibili finché non carichi XHCI-unsupported o USBToolBox."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(ports) { p in
                    PortCard(port: p)
                        .onTapGesture { model.selectedPortID = p.id }
                }
            }
        }
    }
}

// MARK: - Scheda porta

struct PortCard: View {
    @EnvironmentObject var model: AppModel
    let port: USBPort

    private var occupied: Bool { model.isOccupied(port.id) }
    private var highlighted: Bool { model.isHighlighted(port.id) }
    private var selected: Bool { model.selectedPortID == port.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LiveDot(active: occupied)
                Text(port.name).font(.headline.monospaced())
                Spacer()
                BusBadge(bus: port.bus)
            }
            Text(port.addressLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(port.lastDeviceName ?? "—")
                .font(.caption).lineLimit(1)
                .foregroundStyle(occupied ? .primary : .secondary)
            HStack {
                TestedBadges(port: port)
                Spacer()
            }
            HStack(spacing: 4) {
                ConnectorMenu(port: port)
                if port.companionID != nil {
                    Image(systemName: "link").font(.caption).foregroundStyle(.secondary)
                        .help(L("Collegata alla companion %@", port.companionID ?? ""))
                }
            }
            if !port.comment.isEmpty {
                Text(port.comment).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(highlighted ? Color.green.opacity(0.22)
                      : (port.isIncluded ? (port.connector?.color ?? .clear).opacity(0.07) : Color(nsColor: .controlBackgroundColor)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(highlighted ? Color.green : (selected ? Color.accentColor : Color.secondary.opacity(0.2)),
                        lineWidth: highlighted || selected ? 2.5 : 1)
        )
        .opacity(port.isIncluded || occupied ? 1 : 0.7)
        .scaleEffect(highlighted ? 1.04 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: highlighted)
        .contentShape(Rectangle())
        .contextMenu {
            ForEach(ConnectorType.allCases) { t in
                Button(t.title) { model.setConnector(t, for: port.id) }
            }
            Button(L("Escludi")) { model.setConnector(nil, for: port.id) }
            if model.isDemo {
                Divider()
                Button(L("Simula dispositivo USB 2.0")) { model.simulatePlug(portID: port.id, speed: .high) }
                if port.bus == .usb3 {
                    Button(L("Simula dispositivo USB 3.0")) { model.simulatePlug(portID: port.id, speed: .superSpeed) }
                }
            }
        }
        .help("\(port.name) · \(port.addressLabel) · \(port.bus.title)")
    }
}

// MARK: - Pannello dettagli della porta selezionata

struct PortInspector: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let id = model.selectedPortID, let port = model.project.port(withID: id),
               let controller = model.project.controllers.first(where: { $0.id == port.controllerID }) {
                details(port, controller)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "cursorarrow.click.2").font(.largeTitle).foregroundStyle(.secondary)
                    Text(L("Seleziona una porta o collega un dispositivo")).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.top, 60)
            }
            Spacer(minLength: 0)
            Divider()
            eventLog
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func details(_ port: USBPort, _ c: USBController) -> some View {
        Form {
            Section {
                LabeledContent(L("Porta"), value: port.name)
                LabeledContent(L("Indirizzo"), value: port.addressLabel)
                LabeledContent(L("Controller"), value: c.id)
                LabeledContent(L("Bus"), value: port.bus.title)
                if let a = port.acpiConnector { LabeledContent("UsbConnector ACPI", value: "\(a)") }
                LabeledContent(L("Ultimo dispositivo"), value: port.lastDeviceName ?? "—")
                LabeledContent(L("Velocità viste"),
                               value: port.seenSpeeds.isEmpty ? L("nessuna") : port.seenSpeeds.sorted().map(\.title).joined(separator: ", "))
            }
            Section(L("Configurazione")) {
                Picker(L("Tipo"), selection: Binding<Int>(
                    get: { port.connector?.rawValue ?? -1 },
                    set: { model.setConnector(ConnectorType(rawValue: $0), for: port.id) })) {
                    ForEach(ConnectorType.allCases) { t in Text("\(t.title) (\(t.shortCode))").tag(t.rawValue) }
                    Divider()
                    Text(L("Esclusa")).tag(-1)
                }
                Text(port.connector?.help ?? L("La porta non sarà inclusa nel kext."))
                    .font(.caption).foregroundStyle(.secondary)
                TextField(L("Presa fisica"), text: Binding(get: { port.comment }, set: { model.setComment($0, for: port.id) }),
                          prompt: Text(L("es. Posteriore, sotto la LAN")))
                Picker(L("Companion"), selection: Binding<String>(
                    get: { port.companionID ?? "" },
                    set: { model.link(port.id, with: $0.isEmpty ? nil : $0) })) {
                    Text(L("Nessuna")).tag("")
                    ForEach(c.ports.filter { port.bus != .unknown && $0.bus != .unknown && $0.bus != port.bus }) { other in
                        Text(other.name).tag(other.id)
                    }
                }
                .help(L("Porta dell'altro bus (HS ↔ SS) che appartiene alla stessa presa fisica."))
                if port.companionID == nil, let s = MappingEngine.suggestedCompanion(for: port, in: c) {
                    Button(L("Usa companion suggerita: %@", s.name)) { model.link(port.id, with: s.id) }
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var eventLog: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Eventi recenti")).font(.caption.bold()).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(model.events.prefix(20)) { e in
                        HStack(spacing: 4) {
                            Image(systemName: e.kind == .connected ? "plus.circle.fill" : "minus.circle")
                                .foregroundStyle(e.kind == .connected ? Color.green : Color.secondary)
                            Text("\(e.controllerID) \(e.portName)").monospaced()
                            Text(e.deviceName).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .font(.caption)
                        .onTapGesture { model.selectedPortID = e.portID }
                    }
                    if model.events.isEmpty {
                        Text(L("Nessun evento. Collega un dispositivo USB.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 140)
        }
        .padding(10)
    }
}
