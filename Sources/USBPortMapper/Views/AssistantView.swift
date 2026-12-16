import SwiftUI
import USBMapCore

struct AssistantView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(L("Assistente USB")).font(.largeTitle.bold())
                    Spacer()
                    Button(L("Riscansiona")) { model.rescan(); model.refreshDrivers() }
                }
                if model.isDemo {
                    Text(L("Esci dalla demo per usare l’hardware e la sessione salvata."))
                } else {
                    sessionCard
                    inventory
                    if let pending = model.session?.pending { verification(pending) }
                    ForEach(model.rawScan.filter(\.hasNativeDriver), id: \.acpiName) { c in
                        DiscoveryCard(controller: c)
                    }
                    Card(title: L("Mappa definitiva"), symbol: "checkmark.seal") {
                        Text(L("Controlla i tipi, escludi le porte inutilizzate e rispetta il limite di 15 per controller. Dopo l’esportazione sostituisci il dummy e riavvia per la verifica."))
                        HStack {
                            Button(L("3 · Tipi e limite")) { model.step = .assignment }
                            Button(L("4 · Esporta kext")) { model.step = .export }
                        }
                    }
                }
            }.padding(20)
        }
    }

    private var sessionCard: some View {
        Card(title: L("Scoperta in più fasi"), symbol: "externaldrive.badge.checkmark") {
            if let error = model.recoveryError {
                Text(error).foregroundStyle(.red)
                Button(L("Riprova")) { model.persist() }
            }
            if model.bootID.isEmpty { Text(L("Identificativo di avvio indisponibile. Verifica sospesa.")).foregroundStyle(.orange) }
            if let session = model.session {
                Text(L("Fase %@ · Recupero automatico attivo", session.round)).bold()
                Button(L("Archivia e termina sessione")) { model.finishAssistant() }.disabled(model.recoveryError != nil)
                Text(AssistantSession.url.path).font(.caption.monospaced()).textSelection(.enabled)
            } else {
                Button(L("Avvia e salva la sessione")) { _ = model.beginAssistant() }.buttonStyle(.borderedProminent)
                if model.canResume { Button(L("Riprendi la sessione salvata")) { model.resumeSession() } }
            }
            Text(L("Prova ogni presa visibile con USB 2 e USB 3, anche nei due versi USB-C. Lascia collegati tastiera e mouse. Conserva una EFI di soccorso prima di cambiare mappa."))
            Button(L("2 · Mappatura live")) { model.step = .mapping }
        }
    }

    private var inventory: some View {
        Card(title: L("Driver e conflitti"), symbol: "puzzlepiece.extension") {
            let runtime = model.runtime
            Text(L("Rilevati nel sistema: %@", runtime.names.isEmpty ? "—" : runtime.names.joined(separator: ", ")))
            if model.loadedDrivers == nil { Text(L("Elenco kmutil non disponibile. Controllo parziale.")).foregroundStyle(.orange) }
            ForEach(model.rawScan.filter { $0.hasPortTable && $0.mapName == nil }, id: \.acpiName) { c in
                Text(L("%@ · tabella porte presente, origine non identificata. Controlla il config.", c.acpiName))
            }
            ForEach(runtime.conflicts, id: \.self) { Text($0).foregroundStyle(.orange) }
            HStack {
                Button(L("Analizza config.plist…")) { model.readConfig() }
                if model.selectedConfig != nil && model.session?.pending != nil {
                    Button(L("Prepara copia del config…")) { model.saveConfigCopy() }
                }
            }
            if let config = model.selectedConfig {
                Text(model.configPath).font(.caption.monospaced()).textSelection(.enabled)
                Text(L("Voci USB abilitate nel file: %@", config.inventory.names.joined(separator: ", ")))
                ForEach(config.inventory.conflicts, id: \.self) { Text($0).foregroundStyle(.orange) }
                Text(L("La copia disabilita le mappe note e XhciPortLimit, aggiunge il kext esportato e mantiene USBToolBox solo per UTBMap. Verifica le voci personalizzate e i limiti di versione.")).font(.caption)
            }
        }
    }

    private func verification(_ pending: BootCheck) -> some View {
        let changes = pending.differences(scan: model.rawScan, model: model.diagnostics.smbiosModel, boot: model.bootID)
        return Card(title: L("Controllo dopo il riavvio · %@.kext", pending.expected.bundleName), symbol: "arrow.clockwise") {
            if pending.boot == model.bootID || model.bootID.isEmpty {
                Text(L("Copia il bundle in EFI/OC/Kexts. Controlla la copia del config, rinominala config.plist e installala in EFI/OC. Riavvia e riapri l’app."))
                Button(L("Copia voce per config.plist")) {
                    model.copyToPasteboard(KextGenerator.configPlistSnippet(for: pending.expected))
                }
            } else if changes.isEmpty {
                if pending.temporary {
                    Text(L("Fase applicata. Prova le prese ora visibili prima di concludere la fase.")).foregroundStyle(.green)
                    ForEach(pending.expected.controllers.filter { $0.id == model.session?.target }) { c in
                        let visible = model.rawScan.first { $0.acpiName == c.id }?.ports.map(\.address) ?? []
                        let missing = c.includedPorts.map(\.address).filter { !visible.contains($0) }
                        if !missing.isEmpty { Text(L("Indirizzi richiesti ma non pubblicati: %@", numbers(missing))) }
                    }
                    Button(L("Test completati · passa alla fase successiva")) { model.completeRound() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text(L("Mappa esportata confermata in IORegistry. Ripeti i test fisici delle prese.")).foregroundStyle(.green)
                }
            } else {
                ForEach(Array(changes.enumerated()), id: \.offset) { item in
                    Text(item.element).foregroundStyle(.orange)
                }
            }
            if pending.temporary {
                Button(L("Annulla fase e ripianifica")) { model.session?.pending = nil }
            }
        }
    }
}

private func numbers(_ addresses: [Int]) -> String {
    addresses.sorted().map(String.init).joined(separator: ", ")
}

private struct DiscoveryCard: View {
    @EnvironmentObject var model: AppModel
    let controller: DetectedController
    private var id: String { controller.acpiName }
    private var upper: Int { model.session?.maxima[id] ?? Discovery.maximum(controller) }
    private var keep: Set<Int> { model.session?.pinned[id] ?? [] }
    private var occupied: Set<Int> { Set(controller.ports.filter { $0.deviceName != nil }.map(\.address)) }
    private var attempted: Set<Int> { model.session?.attempted[id] ?? [] }

    var body: some View {
        let candidates = Discovery.candidates(controller, through: upper, attempted: attempted)
        let available = max(0, USBLimits.maxPortsPerController - keep.union(occupied).count)
        return Card(title: "\(id) · \(controller.ports.count) / 15", symbol: "cpu") {
            Text(L("Indirizzo massimo dichiarato: %@", controller.declaredCount.map(String.init) ?? "—"))
            if controller.ports.count >= 15 {
                Text(L("Limite raggiunto. Potrebbero esserci altre porte.")).foregroundStyle(.orange)
            }
            if model.session != nil {
                Stepper(L("Esplora fino all’indirizzo %@", upper),
                        value: Binding(get: { upper }, set: { model.session?.maxima[id] = $0 }), in: 1...255)
                Text(L("Mantieni attive le porte essenziali. Le porte occupate sono protette automaticamente."))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165))], alignment: .leading) {
                    ForEach(controller.ports, id: \.name) { p in
                        Toggle(isOn: pin(p.address)) {
                            Text("\(p.name) [\(p.address)]").monospaced()
                            if let device = p.deviceName { Text(device).font(.caption).lineLimit(1) }
                        }.disabled(p.deviceName != nil)
                    }
                }
            }
            if candidates.isEmpty {
                Text(L("Nessun nuovo indirizzo nell’intervallo. Aumenta il massimo se sospetti porte mancanti."))
            } else {
                Text(L("Possibili porte nascoste: %@", numbers(candidates))).textSelection(.enabled)
                if model.session != nil {
                    if available == 0 { Text(L("Libera almeno una porta e controlla quelle da mantenere.")).foregroundStyle(.orange) }
                    Text(L("Prossimo gruppo: %@", numbers(Array(candidates.prefix(available))))).bold()
                    Text(L("Le altre porte non protette di questo controller saranno temporaneamente escluse. Gli indirizzi candidati possono non esistere."))
                    Button(L("Genera USBMapDummy.kext…")) { model.exportDummy(controller) }
                        .disabled(available == 0 || model.session?.pending?.temporary == true ||
                                  model.bootID.isEmpty || model.recoveryError != nil)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func pin(_ address: Int) -> Binding<Bool> {
        Binding(get: { keep.contains(address) || occupied.contains(address) }, set: { on in
            var pins = keep
            if on { pins.insert(address) } else { pins.remove(address) }
            model.session?.pinned[id] = pins
        })
    }
}
