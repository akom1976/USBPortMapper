import SwiftUI
import USBMapCore

/// Passo 4: riepilogo, validazione, anteprima Info.plist ed esportazione del kext.
struct ExportView: View {
    @EnvironmentObject var model: AppModel
    @State private var showPlist = true

    private var issues: [ValidationIssue] { Validator.validate(model.project, presentPortIDs: model.detectedPortIDs) }
    private var hasErrors: Bool { issues.contains { $0.severity == .error } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("Anteprima ed esportazione")).font(.largeTitle.bold())

                Card(title: L("Impostazioni del kext"), symbol: "shippingbox") {
                    Picker(L("Formato"), selection: Binding(
                        get: { model.project.kextFlavor },
                        set: { new in
                            if model.project.bundleName == model.project.kextFlavor.defaultBundleName {
                                model.project.bundleName = new.defaultBundleName
                            }
                            model.project.kextFlavor = new
                            model.hasUnsavedChanges = true
                        })) {
                        ForEach(KextFlavor.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(model.project.kextFlavor.help).font(.caption).foregroundStyle(.secondary)
                    if model.project.kextFlavor == .utbMap && !model.runtime.names.contains("USBToolBox") {
                        StatusRow(state: .warning, title: L("USBToolBox.kext non risulta caricato"),
                                  detail: L("UTBMap non funziona senza USBToolBox.kext in EFI/OC/Kexts, caricato prima di UTBMap."))
                    }
                    HStack {
                        TextField(L("Nome del kext"), text: $model.project.bundleName).frame(width: 200)
                        Text(".kext").foregroundStyle(.secondary)
                        Spacer()
                        Toggle(L("Matching sul modello SMBIOS"), isOn: $model.project.matchModel)
                            .help(L("Aggiunge la chiave `model`: la mappa si applica solo con questo SMBIOS."))
                        TextField(L("es. iMac19,1"), text: $model.project.smbiosModel).frame(width: 140)
                            .disabled(!model.project.matchModel)
                    }
                }

                Card(title: L("Controlli prima dell'esportazione"), symbol: "checkmark.shield") {
                    if issues.isEmpty {
                        StatusRow(state: .ok, title: L("Nessun problema rilevato"))
                    }
                    ForEach(issues) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: i.severity.symbol).foregroundStyle(i.severity.color)
                            Text(i.message).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if let pid = i.portID {
                                Button(L("Mostra")) { model.selectedPortID = pid; model.step = .mapping }
                                    .controlSize(.small)
                            }
                        }
                    }
                }

                Card(title: L("Porte incluse"), symbol: "list.bullet.rectangle") {
                    ForEach(model.project.controllers.filter { $0.activeEndpointCount > 0 }) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(KextGenerator.personalityName(for: c, project: model.project))
                                    .font(.callout.monospaced().bold())
                                Spacer()
                                LimitGauge(count: c.activeEndpointCount)
                            }
                            FlowList(ports: c.includedPorts)
                        }
                    }
                }

                Card(title: L("Info.plist generato"), symbol: "doc.text") {
                    HStack {
                        Toggle(L("Mostra anteprima"), isOn: $showPlist)
                        Spacer()
                        Button(L("Copia Info.plist")) { model.copyToPasteboard(KextGenerator.infoPlistString(for: model.project)) }
                            .disabled(hasErrors)
                        Button(L("Copia voce per config.plist")) {
                            model.copyToPasteboard(KextGenerator.configPlistSnippet(for: model.project))
                        }
                        .disabled(hasErrors)
                        .help(L("Voce da incollare in config.plist ▸ Kernel ▸ Add"))
                    }
                    if showPlist {
                        ScrollView([.vertical, .horizontal]) {
                            Text(KextGenerator.infoPlistString(for: model.project))
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 300)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    }
                }

                Card(title: L("Esporta"), symbol: "square.and.arrow.up") {
                    HStack(spacing: 12) {
                        Button {
                            model.exportKext()
                        } label: {
                            Label(L("Esporta %@.kext…", model.project.bundleName), systemImage: "shippingbox.fill")
                                .padding(.horizontal, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(hasErrors)
                        Button(L("Salva anche il progetto (.usbmap)")) { model.saveProject() }
                    }
                    if hasErrors {
                        Text(L("Correggi gli errori indicati sopra per abilitare l'esportazione."))
                            .font(.caption).foregroundStyle(.red)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Promemoria dopo l'esportazione")).font(.callout.bold()).padding(.top, 6)
                        reminder(L("Monta la partizione EFI e copia il kext in EFI/OC/Kexts (puoi sceglierla direttamente come destinazione)."))
                        reminder(L("Aggiorna config.plist: Kernel ▸ Add (OC Snapshot in ProperTree/OCAT) con PlistPath Contents/Info.plist e ExecutablePath vuoto."))
                        if model.project.kextFlavor == .utbMap {
                            reminder(L("UTBMap.kext deve stare DOPO USBToolBox.kext nell'elenco Kernel ▸ Add."))
                        }
                        reminder(L("Disattiva USBInjectAll.kext, il quirk XhciPortLimit e le eventuali vecchie mappe (USBPorts.kext, SSDT-UIAC)."))
                        reminder(L("Tieni una copia di backup della EFI funzionante su una chiavetta, per poter avviare in caso di problemi."))
                        reminder(L("Dopo il riavvio verifica tutte le prese, lo sleep/wake e il Bluetooth."))
                    }
                }
            }
            .padding(20)
        }
    }

    private func reminder(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.square").font(.caption)
    }
}

/// Elenco compatto delle porte incluse come badge.
private struct FlowList: View {
    let ports: [USBPort]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(ports) { p in
                HStack(spacing: 4) {
                    Text(p.name).font(.caption.monospaced().bold())
                    ConnectorBadge(type: p.connector)
                }
            }
        }
    }
}
