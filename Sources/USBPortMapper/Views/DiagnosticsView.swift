import SwiftUI
import USBMapCore

/// Passo 1: controller rilevati, stato dei kext USB e test preliminari.
struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel

    private var allPorts: [USBPort] { model.project.controllers.flatMap(\.ports) }
    private var tested2: Bool { allPorts.contains { $0.seenSpeeds.contains { !$0.isSuperSpeed } } }
    private var tested3: Bool { allPorts.contains { $0.seenSpeeds.contains { $0.isSuperSpeed } } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Button(L("Assistente USB")) { model.step = .assistant }
                    .buttonStyle(.borderedProminent)

                if model.project.controllers.isEmpty {
                    Card(title: L("Nessun controller USB XHCI trovato"), symbol: "exclamationmark.triangle") {
                        Text(L("Può succedere in una macchina virtuale o se il controller non è riconosciuto. Puoi provare l'interfaccia con dati dimostrativi."))
                            .foregroundStyle(.secondary)
                        Button(L("Avvia modalità demo")) { model.enterDemo() }
                    }
                }

                Card(title: L("Controller USB"), symbol: "cpu") {
                    ForEach(model.project.controllers) { c in
                        controllerRow(c)
                        if c.id != model.project.controllers.last?.id { Divider() }
                    }
                }

                Card(title: L("Stato del sistema"), symbol: "gearshape.2") {
                    StatusRow(state: .info, title: L("Modello SMBIOS: %@", model.diagnostics.smbiosModel.isEmpty ? L("sconosciuto") : model.diagnostics.smbiosModel),
                              detail: L("Con USBMap.kext la mappa vale solo per questo modello: se cambi SMBIOS dovrai rigenerarla."))
                    StatusRow(state: .info, title: "macOS \(model.diagnostics.macOSVersion)")
                    Text(L("Rilevati nel sistema: %@", model.runtime.names.isEmpty ? "—" : model.runtime.names.joined(separator: ", ")))
                    ForEach(model.runtime.conflicts, id: \.self) { Text($0).foregroundStyle(.orange) }
                    ForEach(model.diagnostics.unsupportedControllers, id: \.self) { name in
                        StatusRow(state: .error, title: L("%@: controller XHCI senza driver macOS", name),
                                  detail: L("Aggiungi XHCI-unsupported.kext (Intel serie 400/500/600 desktop non nativi) oppure usa USBToolBox + UTBMap. Le sue porte compariranno solo dopo."))
                    }
                    if model.rawScan.contains(where: { $0.ports.count >= USBLimits.maxPortsPerController }) {
                        Text(L("Limite raggiunto. Potrebbero esserci altre porte.")).foregroundStyle(.orange)
                    }
                }

                Card(title: L("Test preliminari"), symbol: "checklist") {
                    StatusRow(state: tested2 ? .ok : .warning,
                              title: tested2 ? L("Dispositivo USB 2.0 testato") : L("Collega un dispositivo USB 2.0 a ogni presa"),
                              detail: L("Mouse, tastiera o chiavetta 2.0: attiva le porte HS (High‑Speed)."))
                    StatusRow(state: tested3 ? .ok : .warning,
                              title: tested3 ? L("Dispositivo USB 3.x testato") : L("Collega un dispositivo USB 3.x a ogni presa"),
                              detail: L("Chiavetta o disco USB 3: attiva le porte SS (SuperSpeed)."))
                    StatusRow(state: .info, title: L("Prese USB‑C: prova entrambi i versi del connettore"),
                              detail: L("Se il verso cambia la porta SS attiva, la presa è “senza switch” (Type 10)."))
                    HStack {
                        Button {
                            model.step = .mapping
                        } label: { Label(L("Inizia la mappatura live"), systemImage: "arrow.right.circle.fill") }
                        .buttonStyle(.borderedProminent)
                        Button(L("Azzera i test della sessione")) { model.resetSessionTests() }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Rilevamento e diagnostica")).font(.largeTitle.bold())
            Text(L("L'app legge controller e porte dall'IORegistry di macOS (sola lettura, nessun privilegio di amministratore)."))
                .foregroundStyle(.secondary)
        }
    }

    private func controllerRow(_ c: USBController) -> some View {
        let hs = c.ports.filter { $0.bus == .usb2 }.count
        let ss = c.ports.filter { $0.bus == .usb3 }.count
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: c.hasNativeDriver ? "memorychip" : "memorychip.fill")
                .font(.title2).foregroundStyle(c.hasNativeDriver ? Color.accentColor : .orange)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(c.id).font(.title3.monospaced().bold())
                    Text(c.className).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Text(L("PCI %@ · %@ porte HS · %@ porte SS · %@ totali", c.pciIDLabel, hs, ss, c.ports.count))
                    .font(.caption).foregroundStyle(.secondary)
                if let path = c.pciPath {
                    Text(path).font(.caption2.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
                }
            }
            Spacer()
            LimitGauge(count: c.activeEndpointCount)
        }
    }
}
