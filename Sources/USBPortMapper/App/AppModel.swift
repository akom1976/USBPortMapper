import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import USBMapCore

/// Passi del flusso guidato (navigabili liberamente dalla barra laterale).
enum WorkflowStep: String, CaseIterable, Identifiable {
    case diagnostics, assistant, mapping, assignment, export, guide
    var id: String { rawValue }

    var title: String {
        switch self {
        case .assistant: return L("Assistente USB")
        case .diagnostics: return L("1 · Rilevamento")
        case .mapping:     return L("2 · Mappatura live")
        case .assignment:  return L("3 · Tipi e limite")
        case .export:      return L("4 · Esporta kext")
        case .guide:       return L("Guida rapida")
        }
    }

    var symbol: String {
        switch self {
        case .assistant: return "arrow.triangle.2.circlepath"
        case .diagnostics: return "stethoscope"
        case .mapping:     return "dot.radiowaves.left.and.right"
        case .assignment:  return "slider.horizontal.3"
        case .export:      return "shippingbox"
        case .guide:       return "questionmark.circle"
        }
    }
}

/// Stato centrale dell'app (pattern MVVM: le viste osservano questo oggetto).
@MainActor
final class AppModel: ObservableObject {

    // MARK: Stato pubblicato

    @Published var session: AssistantSession? { didSet { persist() } }
    @Published var canResume = FileManager.default.fileExists(atPath: AssistantSession.url.path)
    @Published var recoveryError: String?
    @Published var rawScan: [DetectedController] = []
    @Published var loadedDrivers: [String]?
    @Published var selectedConfig: OpenCoreUSB?
    @Published var configPath = ""
    let bootID = SystemDiagnostics.bootID

    @Published var project = MappingProject() {
        didSet {
            persist()
            if oldValue.bundleName != project.bundleName || oldValue.matchModel != project.matchModel ||
                oldValue.smbiosModel != project.smbiosModel || oldValue.kextFlavor != project.kextFlavor {
                hasUnsavedChanges = true
            }
        }
    }
    @Published var step: WorkflowStep = .diagnostics
    @Published var diagnostics = SystemDiagnostics()
    /// Porte con un dispositivo collegato ora (portID → nome dispositivo).
    @Published private(set) var occupied: [String: String] = [:]
    /// Porte da evidenziare (appena attivate) con la data dell'evento.
    @Published private(set) var highlighted: [String: Date] = [:]
    @Published private(set) var events: [PortActivityEvent] = []
    /// Porte viste nell'ultima scansione: serve a segnalare porte del progetto che qui non esistono.
    @Published private(set) var detectedPortIDs: Set<String> = []
    @Published var liveMonitoring = true {
        didSet {
            if liveMonitoring { startMonitoring() } else { monitor.stop() }
        }
    }

    private func startMonitoring() {
        guard monitor.start() else {
            liveMonitoring = false
            alertMessage = L("Monitoraggio USB non disponibile. Usa la scansione manuale.")
            return
        }
        rescan()
    }
    @Published var isDemo = false
    @Published var projectURL: URL?
    @Published var hasUnsavedChanges = false
    @Published var alertMessage: String?

    /// Abbinamento guidato delle companion: l'utente inserisce un dispositivo USB 2 e uno USB 3
    /// nella stessa presa e l'app collega automaticamente le due porte.
    @Published var pairingActive = false
    @Published private(set) var pairingFirstPortID: String?

    @Published var selectedPortID: String?

    /// Lingua dell'interfaccia ("" = lingua di sistema). Salvata nelle preferenze.
    @Published var language: String = UserDefaults.standard.string(forKey: AppModel.languageKey) ?? "" {
        didSet {
            UserDefaults.standard.set(language, forKey: Self.languageKey)
            Loc.languageOverride = language.isEmpty ? nil : language
        }
    }

    // MARK: Localizzazione

    nonisolated static let languageKey = "appLanguage"

    /// Indica a `Loc` dove trovare le cartelle `.lproj` e applica la lingua salvata.
    /// • In "USB Port Mapper.app" le traduzioni sono in Contents/Resources (Bundle.main).
    /// • Avviando da Xcode / `swift run` stanno nel bundle di risorse SwiftPM accanto all'eseguibile.
    nonisolated static func configureLocalization() {
        let saved = UserDefaults.standard.string(forKey: languageKey) ?? ""
        Loc.languageOverride = saved.isEmpty ? nil : saved
        if Bundle.main.bundleURL.pathExtension == "app" {
            Loc.resourceBundle = Bundle.main
        } else if let exeDir = Bundle.main.executableURL?.deletingLastPathComponent(),
                  let bundle = Bundle(url: exeDir.appendingPathComponent("USBPortMapper_USBPortMapper.bundle")) {
            Loc.resourceBundle = bundle
        }
    }

    // MARK: Servizi

    private let scanner = IORegistryScanner()
    private let monitor = USBHotplugMonitor()
    private var demoOverlay: [String: (String, USBSpeed)] = [:]

    init() {
        monitor.onChange = { [weak self] in
            Task { @MainActor in if self?.liveMonitoring == true { self?.rescan() } }
        }
        refreshDrivers()
        startMonitoring()
        if !liveMonitoring { rescan() }
        if project.smbiosModel.isEmpty { project.smbiosModel = diagnostics.smbiosModel }
        project.macOSVersion = diagnostics.macOSVersion
        hasUnsavedChanges = false
        if canResume { resumeSession() }
    }

    // MARK: Scansione

    func rescan() {
        var detected: [DetectedController]
        if isDemo {
            detected = DemoData.controllers()
            // Nella demo i collegamenti sono simulati con `simulatePlug`.
            for ci in detected.indices {
                for pi in detected[ci].ports.indices {
                    let id = "\(detected[ci].acpiName)/\(detected[ci].ports[pi].name)"
                    if let sim = demoOverlay[id] {
                        detected[ci].ports[pi].deviceName = sim.0
                        detected[ci].ports[pi].deviceSpeed = sim.1
                    }
                }
            }
            diagnostics = SystemDiagnostics.collect(controllers: detected)
        } else {
            let r = scanner.scan()
            detected = r.controllers
            diagnostics = r.diagnostics
        }

        rawScan = detected
        detected = Discovery.reconcile(detected, with: project)
        let before = project.controllers
        detectedPortIDs = Set(detected.flatMap { c in c.ports.map { "\(c.acpiName)/\($0.name)" } })
        let result = MappingEngine.merge(scan: detected, into: &project, previouslyOccupied: occupied)
        occupied = result.occupied
        if project.controllers != before { hasUnsavedChanges = true }

        let now = Date()
        for e in result.events {
            events.insert(e, at: 0)
            if e.kind == .connected {
                highlighted[e.portID] = now
                selectedPortID = e.portID
                handlePairing(e)
            }
        }
        events = Array(events.prefix(50))
        // Rimuove l'evidenziazione dopo qualche secondo.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.highlighted = self.highlighted.filter { Date().timeIntervalSince($0.value) < 3.9 }
        }
    }

    func isOccupied(_ portID: String) -> Bool { occupied[portID] != nil }
    func isHighlighted(_ portID: String) -> Bool { highlighted[portID] != nil }

    // MARK: Demo

    func confirmDiscard() -> Bool {
        guard hasUnsavedChanges, session == nil || recoveryError != nil else { return true }
        let alert = NSAlert()
        alert.messageText = L("Ci sono modifiche non salvate.")
        alert.addButton(withTitle: L("Salva"))
        alert.addButton(withTitle: L("Annulla"))
        alert.addButton(withTitle: L("Scarta modifiche"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            saveProject()
            return !hasUnsavedChanges
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func startSession(_ value: MappingProject, url: URL? = nil, demo: Bool = false) {
        session = nil
        recoveryError = nil
        project = value
        projectURL = url
        isDemo = demo
        pairingActive = false
        pairingFirstPortID = nil
        selectedPortID = nil
        highlighted = [:]
        occupied = [:]
        events = []
        demoOverlay = [:]
        hasUnsavedChanges = false
        rescan()
        if url == nil { hasUnsavedChanges = false }
    }

    func enterDemo() {
        guard confirmDiscard() else { return }
        startSession(MappingProject(smbiosModel: "iMac19,1", macOSVersion: diagnostics.macOSVersion), demo: true)
    }

    func exitDemo() { newProject() }

    func simulatePlug(portID: String, speed: USBSpeed) {
        if demoOverlay[portID] != nil {
            demoOverlay[portID] = nil
        } else {
            demoOverlay[portID] = (speed.isSuperSpeed ? L("Chiavetta USB 3.0") : L("Chiavetta USB 2.0"), speed)
        }
        rescan()
    }

    // MARK: Modifiche dell'utente

    func setConnector(_ type: ConnectorType?, for portID: String) {
        MappingEngine.setConnector(type, for: portID, in: &project)
        hasUnsavedChanges = true
    }

    func setComment(_ text: String, for portID: String) {
        project.updatePort(portID) { $0.comment = text }
        if let c = project.port(withID: portID)?.companionID {
            project.updatePort(c) { $0.comment = text }
        }
        hasUnsavedChanges = true
    }

    func link(_ portID: String, with other: String?) {
        MappingEngine.link(portID, with: other, in: &project)
        hasUnsavedChanges = true
    }

    /// Applica i suggerimenti per rientrare nel limite di 15 porte su un controller.
    func applyLimitSuggestions(controllerID: String) {
        guard let c = project.controllers.first(where: { $0.id == controllerID }) else { return }
        let excess = c.activeEndpointCount - USBLimits.maxPortsPerController
        for s in MappingEngine.limitSuggestions(for: c).prefix(max(0, excess)) {
            setConnector(nil, for: s.portID)
        }
    }

    func resetSessionTests() {
        for c in project.controllers {
            for p in c.ports { project.updatePort(p.id) { $0.seenSpeeds = []; $0.lastDeviceName = nil } }
        }
        events = []
        hasUnsavedChanges = true
    }

    // MARK: Abbinamento companion guidato

    func togglePairing() {
        pairingActive.toggle()
        pairingFirstPortID = nil
    }

    private func handlePairing(_ e: PortActivityEvent) {
        guard pairingActive, let port = project.port(withID: e.portID), port.bus != .unknown else { return }
        guard let firstID = pairingFirstPortID, let first = project.port(withID: firstID) else {
            pairingFirstPortID = e.portID
            return
        }
        // Serve una porta dell'altro bus sullo stesso controller.
        guard first.bus != port.bus, first.controllerID == port.controllerID else {
            pairingFirstPortID = e.portID
            return
        }
        let ss = port.bus == .usb3 ? port : first
        let hs = port.bus == .usb3 ? first : port
        MappingEngine.link(ss.id, with: hs.id, in: &project)
        hasUnsavedChanges = true
        pairingFirstPortID = nil
        alertMessage = L("Presa abbinata: %@ (USB 2.0) ↔ %@ (USB 3.x).", hs.name, ss.name)
    }

    // MARK: Progetto (.usbmap)

    private var openTypes: [UTType] { [UTType(filenameExtension: MappingProject.fileExtension) ?? .json, .json] }

    func saveProject(saveAs: Bool = false) {
        var url = projectURL
        if url == nil || saveAs {
            let panel = NSSavePanel()
            panel.allowedContentTypes = openTypes
            panel.nameFieldStringValue = "Mappa-\(project.smbiosModel.isEmpty ? "USB" : project.smbiosModel).\(MappingProject.fileExtension)"
            panel.message = L("Salva il progetto di mappatura per riaprirlo in futuro.")
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        guard let url else { return }
        do {
            try ProjectStore.save(project, to: url)
            projectURL = url
            hasUnsavedChanges = false
        } catch {
            alertMessage = L("Salvataggio non riuscito: %@", error.localizedDescription)
        }
    }

    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = openTypes
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard confirmDiscard() else { return }
            let loaded = try ProjectStore.loadMigrating(from: url)
            startSession(loaded.project, url: url)
            if loaded.migrated {
                hasUnsavedChanges = true
                alertMessage = L("Il progetto è stato creato con una versione precedente che poteva registrare velocità errate: i risultati dei test sono stati azzerati. Ripeti le prove USB 2.0 e USB 3.0 e ricontrolla i tipi già assegnati.")
            }
        } catch {
            alertMessage = L("Impossibile aprire il progetto: %@", error.localizedDescription)
        }
    }

    func newProject() {
        guard confirmDiscard() else { return }
        startSession(MappingProject(smbiosModel: diagnostics.smbiosModel, macOSVersion: diagnostics.macOSVersion))
    }

    func exportKext(revealInFinder: Bool = true) {
        if session?.pending?.temporary == true {
            step = .assistant
            alertMessage = L("Concludi o annulla la fase di prova prima di esportare la mappa definitiva.")
            return
        }
        if project.bundleName.caseInsensitiveCompare(Discovery.dummyName) == .orderedSame {
            alertMessage = L("USBMapDummy è riservato alle fasi di rilevamento.")
            return
        }
        if let issue = Validator.validate(project).first(where: { $0.severity == .error }) {
            alertMessage = issue.message
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L("Esporta qui")
        panel.message = L("Scegli dove salvare %@.kext (ad esempio EFI/OC/Kexts sulla partizione EFI montata).", project.bundleName)
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        write(to: dir, revealInFinder: revealInFinder, overwrite: false)
    }

    func write(to dir: URL, revealInFinder: Bool, overwrite: Bool,
               temporary: MappingProject? = nil, target: String? = nil) {
        if let temporary {
            rescan()
            for c in rawScan where c.hasNativeDriver {
                guard let mapped = temporary.controllers.first(where: { Discovery.sameHardware($0, c) }),
                      Set(c.ports.filter { $0.deviceName != nil }.map(\.address))
                        .isSubset(of: Set(mapped.includedPorts.map(\.address))) else {
                    alertMessage = L("Le porte sono cambiate. Ricontrolla la fase prima di esportare.")
                    return
                }
            }
        }
        let output = temporary ?? project
        let tracked = !isDemo
        if tracked && !beginAssistant() {
            if let recoveryError { alertMessage = recoveryError }
            return
        }
        let check = BootCheck(boot: bootID, expected: output, temporary: temporary != nil, live: rawScan)
        do {
            let kext = try KextGenerator.writeKext(for: output, to: dir, overwrite: overwrite,
                                                  token: tracked ? check.token : nil)
            if tracked {
                var state = session ?? AssistantSession()
                state.pending = check
                state.target = target
                session = state
                step = .assistant
            }
            if let recoveryError, tracked {
                alertMessage = L("Kext creato, ma recupero non salvato. Prima di riavviare riprova il salvataggio: %@", recoveryError)
                return
            }
            if revealInFinder { NSWorkspace.shared.activateFileViewerSelecting([kext]) }
            if temporary != nil {
                alertMessage = L("USBMapDummy creato. Prepara la copia del config nell’assistente e verifica le porte protette prima del riavvio.")
                return
            }
            alertMessage = L("Creato %@ in %@.", kext.lastPathComponent, dir.path) + "\n\n"
                + (project.kextFlavor == .utbMap
                   ? L("Copia il kext in EFI/OC/Kexts se non l'hai già fatto, aggiungilo in config.plist ▸ Kernel ▸ Add DOPO USBToolBox.kext (o con OC Snapshot in ProperTree/OCAT), poi disattiva USBInjectAll/XhciPortLimit e riavvia.")
                   : L("Copia il kext in EFI/OC/Kexts se non l'hai già fatto, aggiungilo in config.plist ▸ Kernel ▸ Add (o con OC Snapshot in ProperTree/OCAT), poi disattiva USBInjectAll/XhciPortLimit e riavvia."))
        } catch KextGenerator.GeneratorError.destinationExists(let url) {
            let alert = NSAlert()
            alert.messageText = L("%@ esiste già", url.lastPathComponent)
            alert.informativeText = L("Vuoi sostituirlo? Il kext esistente verrà eliminato.")
            alert.addButton(withTitle: L("Sostituisci"))
            alert.addButton(withTitle: L("Annulla"))
            if alert.runModal() == .alertFirstButtonReturn {
                write(to: dir, revealInFinder: revealInFinder, overwrite: true, temporary: temporary, target: target)
            }
        } catch {
            alertMessage = L("Esportazione non riuscita: %@", error.localizedDescription)
        }
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
