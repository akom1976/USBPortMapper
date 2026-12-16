import AppKit
import USBMapCore

struct AssistantSession: Codable {
    var attempted: [String: Set<Int>] = [:]
    var pinned: [String: Set<Int>] = [:]
    var maxima: [String: Int] = [:]
    var round = 1
    var pending: BootCheck?
    var target: String?

    struct Archive: Codable {
        let session: AssistantSession
        let projectData: Data
    }

    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/USBPortMapper/Session.json")
    }

    func save(_ project: MappingProject, to url: URL = Self.url) throws {
        let record = Archive(session: self, projectData: try ProjectStore.encode(project))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
    }
}

extension AppModel {
    func refreshDrivers() {
        Task {
            let result = await Task.detached { SystemDiagnostics.loadedUSB() }.value
            loadedDrivers = result
        }
    }

    var runtime: USBInventory {
        var names = Set(loadedDrivers ?? [])
        if diagnostics.usbToolBoxLoaded { names.insert("USBToolBox") }
        if diagnostics.usbInjectAllLoaded { names.insert("USBInjectAll") }
        for c in rawScan {
            if let name = c.mapName {
                names.insert(USBInventory.identify(name) ?? (name == session?.pending?.expected.bundleName &&
                    session?.pending?.expected.kextFlavor == .utbMap ? "UTBMap" : name))
            }
        }
        // The load order is available only in the selected OpenCore file.
        let driver = names.remove("USBToolBox")
        return USBInventory(names: (driver.map { [$0] } ?? []) + names.sorted())
    }

    func persist() {
        guard let session, !isDemo else { return }
        do {
            try session.save(project)
            recoveryError = nil
            canResume = true
        } catch { recoveryError = error.localizedDescription }
    }

    func resumeSession() {
        do {
            let data = try Data(contentsOf: AssistantSession.url)
            let record = try JSONDecoder().decode(AssistantSession.Archive.self, from: data)
            let saved = try ProjectStore.decode(record.projectData)
            guard !isDemo, saved.controllers.contains(where: { $0.hasNativeDriver }),
                  saved.controllers.filter(\.hasNativeDriver).allSatisfy({ c in
                      rawScan.contains { Discovery.sameHardware(c, $0) }
                  }) else {
                alertMessage = L("Ripresa sospesa. I controller PCI non corrispondono alla sessione salvata.")
                return
            }
            guard confirmDiscard() else { return }
            startSession(saved)
            session = record.session
            step = .assistant
        } catch { alertMessage = error.localizedDescription }
    }

    func finishAssistant() {
        guard session != nil, recoveryError == nil else { return }
        do {
            let url = AssistantSession.url
            let archive = url.deletingLastPathComponent().appendingPathComponent("Session-\(UUID().uuidString).json")
            try FileManager.default.moveItem(at: url, to: archive)
            session = nil
            canResume = false
            hasUnsavedChanges = true
            alertMessage = L("Ripresa automatica disattivata. Salva il progetto .usbmap per riaprirlo.")
        } catch { alertMessage = error.localizedDescription }
    }

    func beginAssistant() -> Bool {
        guard !isDemo else { return false }
        if session == nil {
            if canResume {
                let prompt = NSAlert()
                prompt.messageText = L("Sostituire la sessione di recupero precedente?")
                prompt.addButton(withTitle: L("Annulla"))
                prompt.addButton(withTitle: L("Sostituisci"))
                guard prompt.runModal() == .alertSecondButtonReturn else { return false }
            }
            var value = AssistantSession()
            for c in rawScan {
                value.attempted[c.acpiName] = Set(c.ports.map(\.address))
                value.maxima[c.acpiName] = Discovery.maximum(c)
                value.pinned[c.acpiName] = Set(c.ports.filter { $0.deviceName != nil }.map(\.address))
            }
            session = value
        }
        persist()
        return recoveryError == nil
    }

    func exportDummy(_ controller: DetectedController) {
        guard let state = session else { return }
        do {
            let snapshot = rawScan
            let id = controller.acpiName
            let dummy = try Discovery.dummy(scan: rawScan, model: diagnostics.smbiosModel, target: id,
                through: state.maxima[id] ?? Discovery.maximum(controller),
                attempted: state.attempted[id] ?? [], pinned: state.pinned[id] ?? [])
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.message = L("Esporta USBMapDummy.kext in una cartella di lavoro. Conserva una EFI avviabile di riserva.")
            guard panel.runModal() == .OK, let dir = panel.url else { return }
            rescan()
            guard snapshot == rawScan else {
                alertMessage = L("Le porte sono cambiate. Ricontrolla la fase prima di esportare.")
                return
            }
            write(to: dir, revealInFinder: true, overwrite: false, temporary: dummy, target: id)
        } catch { alertMessage = error.localizedDescription }
    }

    func completeRound() {
        guard var state = session, let check = state.pending, check.temporary,
              check.differences(scan: rawScan, model: diagnostics.smbiosModel, boot: bootID).isEmpty,
              let id = state.target, let c = check.expected.controllers.first(where: { $0.id == id }) else { return }
        state.attempted[id, default: []].formUnion(c.includedPorts.map(\.address))
        state.round += 1
        state.pending = nil
        state.target = nil
        session = state
    }

    func readConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let config = try OpenCoreUSB(data: Data(contentsOf: url))
            selectedConfig = config
            configPath = url.path
        } catch {
            selectedConfig = nil
            alertMessage = error.localizedDescription
        }
    }

    func saveConfigCopy() {
        guard let config = selectedConfig, let pending = session?.pending else { return }
        do {
            let data = try config.prepared(for: pending.expected)
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.message = L("Scegli una cartella per la copia. Il config originale rimane invariato.")
            guard panel.runModal() == .OK, let dir = panel.url else { return }
            let url = dir.appendingPathComponent("config-\(pending.expected.bundleName).plist")
            try data.write(to: url, options: .withoutOverwriting)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { alertMessage = error.localizedDescription }
    }
}
