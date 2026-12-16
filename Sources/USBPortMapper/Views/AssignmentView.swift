import SwiftUI
import USBMapCore

/// Passo 3: assegnazione rapida del tipo di presa e controllo del limite di 15 porte.
struct AssignmentView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Tutte", included = "Incluse", tested = "Testate", untested = "Mai testate"
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Tipi di porta e limite")).font(.largeTitle.bold())
                        Text(L("Scegli il connettore di ogni porta. Le porte HS e SS della stessa presa devono avere lo stesso tipo."))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker(L("Mostra"), selection: $filter) {
                        ForEach(Filter.allCases) { Text(L($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented).frame(width: 340)
                }

                legend

                ForEach(model.project.controllers) { c in
                    controllerBlock(c)
                }

                HStack {
                    Spacer()
                    Button { model.step = .export } label: {
                        Label(L("Vai all'esportazione"), systemImage: "arrow.right.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach(ConnectorType.allCases) { ConnectorBadge(type: $0) }
            ConnectorBadge(type: nil)
        }
    }

    private func filtered(_ ports: [USBPort]) -> [USBPort] {
        switch filter {
        case .all: return ports
        case .included: return ports.filter(\.isIncluded)
        case .tested: return ports.filter(\.wasTested)
        case .untested: return ports.filter { !$0.wasTested }
        }
    }

    private func controllerBlock(_ c: USBController) -> some View {
        Card(title: "\(c.id)  ·  \(c.className)", symbol: "memorychip") {
            HStack {
                LimitGauge(count: c.activeEndpointCount)
                Spacer()
                let hs = c.includedPorts.filter { $0.bus == .usb2 }.count
                let ss = c.includedPorts.filter { $0.bus == .usb3 }.count
                Text(L("%@ HS + %@ SS incluse · port-count %@", hs, ss, c.portCount))
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            let suggestions = MappingEngine.limitSuggestions(for: c)
            if c.isOverLimit {
                VStack(alignment: .leading, spacing: 6) {
                    Label(L("Devi escludere almeno %@ porte. Suggerimenti:", c.activeEndpointCount - USBLimits.maxPortsPerController),
                          systemImage: "lightbulb.fill")
                        .font(.callout.bold()).foregroundStyle(.orange)
                    ForEach(suggestions.prefix(8)) { s in
                        HStack(alignment: .firstTextBaseline) {
                            Text(s.portName).font(.callout.monospaced().bold()).frame(width: 52, alignment: .leading)
                            Text(s.reason).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L("Escludi")) { model.setConnector(nil, for: s.portID) }.controlSize(.small)
                        }
                    }
                    if !suggestions.isEmpty {
                        Button(L("Applica i suggerimenti automaticamente")) { model.applyLimitSuggestions(controllerID: c.id) }
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
            }

            // Intestazione colonne
            HStack {
                Text("").frame(width: 12)
                Text(L("Porta")).frame(width: 64, alignment: .leading)
                Text(L("Indirizzo")).frame(width: 64, alignment: .leading)
                Text(L("Bus")).frame(width: 70, alignment: .leading)
                Text(L("Test")).frame(width: 90, alignment: .leading)
                Text(L("Tipo")).frame(width: 170, alignment: .leading)
                Text(L("Companion")).frame(width: 110, alignment: .leading)
                Text(L("Presa fisica / nota"))
            }
            .font(.caption.bold()).foregroundStyle(.secondary)

            ForEach(filtered(c.ports)) { p in
                PortRow(port: p, controller: c)
                Divider().opacity(0.4)
            }
        }
    }
}

private struct PortRow: View {
    @EnvironmentObject var model: AppModel
    let port: USBPort
    let controller: USBController

    var body: some View {
        HStack {
            LiveDot(active: model.isOccupied(port.id)).frame(width: 12)
            Text(port.name).font(.body.monospaced().bold()).frame(width: 64, alignment: .leading)
            Text(port.addressLabel).font(.caption.monospaced()).frame(width: 64, alignment: .leading)
            BusBadge(bus: port.bus).frame(width: 70, alignment: .leading)
            TestedBadges(port: port).frame(width: 90, alignment: .leading)
            ConnectorMenu(port: port).frame(width: 170, alignment: .leading)
            companionMenu.frame(width: 110, alignment: .leading)
            TextField(L("es. Frontale sinistra"), text: Binding(get: { port.comment },
                                                             set: { model.setComment($0, for: port.id) }))
                .textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 2)
        .background(model.isHighlighted(port.id) ? Color.green.opacity(0.15) : Color.clear)
        .help(port.lastDeviceName.map { L("Ultimo dispositivo: %@", $0) } ?? L("Nessun dispositivo visto su questa porta"))
    }

    private var companionMenu: some View {
        let suggestion = MappingEngine.suggestedCompanion(for: port, in: controller)
        return Menu {
            Button(L("Nessuna")) { model.link(port.id, with: nil) }
            if let s = suggestion, port.companionID == nil {
                Button(L("Suggerita: %@", s.name)) { model.link(port.id, with: s.id) }
                Divider()
            }
            ForEach(controller.ports.filter { port.bus != .unknown && $0.bus != .unknown && $0.bus != port.bus }) { o in
                Button(o.name) { model.link(port.id, with: o.id) }
            }
        } label: {
            if let cid = port.companionID {
                Label(cid.split(separator: "/").last.map(String.init) ?? cid, systemImage: "link")
            } else {
                Text(suggestion.map { "(\($0.name)?)" } ?? "—").foregroundStyle(.secondary)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("Companion: l'altra porta (HS ↔ SS) della stessa presa fisica"))
    }
}
