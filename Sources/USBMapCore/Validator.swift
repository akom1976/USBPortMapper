import Foundation

public struct ValidationIssue: Identifiable, Hashable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case info = 0, warning = 1, error = 2
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }
    public let id = UUID()
    public var severity: Severity
    public var message: String
    public var controllerID: String?
    public var portID: String?

    public init(_ severity: Severity, _ message: String, controllerID: String? = nil, portID: String? = nil) {
        self.severity = severity; self.message = message
        self.controllerID = controllerID; self.portID = portID
    }
}

/// Controlli eseguiti prima dell'esportazione (e mostrati in tempo reale).
public enum Validator {

    static func structureError(_ project: MappingProject) -> String? {
        guard project.formatVersion == MappingProject.currentFormatVersion else {
            return L("Versione del progetto non supportata.")
        }
        var ids = Set<String>()
        for c in project.controllers {
            guard !c.id.isEmpty, !c.id.contains("/"), ids.insert(c.id).inserted else {
                return L("Identificativo controller non valido o duplicato.")
            }
            var ports = [String: USBPort]()
            for p in c.ports {
                guard !p.name.isEmpty, !p.name.contains("/"), p.controllerID == c.id,
                      p.id == "\(c.id)/\(p.name)", ports[p.id] == nil else {
                    return L("Identificativo porta non valido o duplicato.")
                }
                ports[p.id] = p
            }
            for p in c.ports {
                guard let id = p.companionID else { continue }
                guard let q = ports[id], q.companionID == p.id, q.bus != p.bus,
                      q.bus != .unknown, p.bus != .unknown else {
                    return L("Abbinamento HS/SS non valido.")
                }
            }
        }
        return nil
    }

    /// - Parameter presentPortIDs: porte viste nell'ultima scansione di questo computer. Se indicato,
    ///   segnala le porte incluse che non esistono qui (progetto aperto su un'altra macchina o dopo
    ///   un cambio di BIOS/hardware).
    public static func validate(_ project: MappingProject, presentPortIDs: Set<String>? = nil) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if let error = structureError(project) { return [.init(.error, error)] }
        let max = USBLimits.maxPortsPerController

        if project.controllers.isEmpty {
            issues.append(.init(.error, L("Nessun controller USB rilevato. Esegui una scansione o apri un progetto salvato.")))
        }
        let total = project.controllers.reduce(0) { $0 + $1.activeEndpointCount }
        if total == 0, !project.controllers.isEmpty {
            issues.append(.init(.error, L("Nessuna porta inclusa: il kext non mapperebbe nulla e perderesti tutte le USB.")))
        }

        // Test preliminari: almeno un dispositivo USB 2.0 e uno USB 3.0 visti.
        let allPorts = project.controllers.flatMap(\.ports)
        let seen = allPorts.flatMap(\.seenSpeeds)
        if !seen.contains(where: { !$0.isSuperSpeed }) {
            issues.append(.init(.warning, L("Non hai ancora testato le prese con un dispositivo USB 2.0: le porte HS non sono verificate.")))
        }
        if allPorts.contains(where: { $0.bus == .usb3 }), !seen.contains(where: { $0.isSuperSpeed }) {
            issues.append(.init(.warning, L("Non hai ancora testato le prese con un dispositivo USB 3.x: le porte SS non sono verificate.")))
        }

        if project.matchModel && project.smbiosModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(.error, L("Modello SMBIOS mancante: USBMap.kext lo usa per il matching (chiave `model`).")))
        }
        if project.bundleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(.error, L("Il nome del kext è vuoto.")))
        } else if project.bundleName.utf8.count > 250 ||
                    project.bundleName.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9 -]*/#) == nil ||
                    project.bundleName.hasSuffix(" ") {
            issues.append(.init(.error, L("Nome kext non valido. Usa lettere ASCII, cifre, spazi interni e trattini.")))
        }

        for c in project.controllers {
            let active = c.activeEndpointCount
            if active > max {
                issues.append(.init(.error,
                    L("%@: %@ porte attive, oltre il limite di %@. Escludi almeno %@ porte.", c.id, active, max, active - max),
                    controllerID: c.id))
            } else if active == max {
                issues.append(.init(.info, L("%@: esattamente %@ porte, al limite massimo.", c.id, max), controllerID: c.id))
            }

            if project.kextFlavor == .usbMap, active > 0, c.driverPath == nil,
               let other = project.controllers.first(where: {
                   $0.id != c.id && $0.activeEndpointCount > 0 && $0.nameForMatching == c.nameForMatching }) {
                issues.append(.init(.error,
                    L("%@ e %@ hanno lo stesso nome ACPI ma manca il percorso IORegistry per distinguerli: riscansiona su questo computer prima di esportare.", c.id, other.id),
                    controllerID: c.id))
            }

            if let present = presentPortIDs {
                for p in c.includedPorts where !present.contains(p.id) {
                    issues.append(.init(.warning,
                        L("%@ %@: inclusa nel progetto ma non presente nella scansione attuale. Verifica che il progetto appartenga a questo computer.", c.id, p.name),
                        controllerID: c.id, portID: p.id))
                }
            }

            if !c.hasNativeDriver && active > 0 {
                if project.kextFlavor == .usbMap {
                    issues.append(.init(.error,
                        L("%@ non ha un driver XHCI nativo: USBMap.kext non può funzionare. Usa UTBMap + USBToolBox.kext oppure aggiungi XHCI-unsupported.kext.", c.id),
                        controllerID: c.id))
                } else {
                    issues.append(.init(.warning,
                        L("%@ non è supportato nativamente: assicurati di caricare USBToolBox.kext (e, se serve, XHCI-unsupported.kext).", c.id),
                        controllerID: c.id))
                }
            }
            if project.kextFlavor == .utbMap && c.pciPrimaryMatch == nil && active > 0 {
                issues.append(.init(.error, L("%@: ID PCI sconosciuto, impossibile creare IOPCIPrimaryMatch per UTBMap.", c.id),
                                    controllerID: c.id))
            }

            var addresses = Set<Int>()
            for p in c.includedPorts {
                if !p.wasTested && p.connector != .internal {
                    issues.append(.init(.warning, L("%@ %@: inclusa ma mai testata con un dispositivo.", c.id, p.name),
                                        controllerID: c.id, portID: p.id))
                }
                if p.bus == .usb3 && p.connector == .usb2TypeA {
                    issues.append(.init(.warning, L("%@ %@: porta SuperSpeed con tipo USB 2.0. Usa USB 3.x o USB‑C.", c.id, p.name),
                                        controllerID: c.id, portID: p.id))
                }
                if p.address < 1 || UInt32(exactly: p.address) == nil || !addresses.insert(p.address).inserted {
                    issues.append(.init(.error, L("%@ %@: indirizzo di porta non valido (%@).", c.id, p.name, p.address),
                                        controllerID: c.id, portID: p.id))
                }
                // Presa USB 3 con la sola porta SS: i dispositivi 2.0 non funzioneranno lì.
                if p.bus == .usb3, p.connector != .internal,
                   let cid = p.companionID, let comp = c.ports.first(where: { $0.id == cid }), !comp.isIncluded {
                    issues.append(.init(.info,
                        L("%@ %@: la companion %@ è esclusa, su questa presa funzioneranno solo dispositivi USB 3.", c.id, p.name, comp.name),
                        controllerID: c.id, portID: p.id))
                }
            }

            // Porte con dispositivi interni rilevati ma non marcate Internal.
            for p in c.includedPorts where p.suggestedConnector == .internal && p.connector != .internal {
                issues.append(.init(.warning,
                    L("%@ %@: sembra un dispositivo interno (%@). Impostala come Interna.", c.id, p.name, p.lastDeviceName ?? "?"),
                    controllerID: c.id, portID: p.id))
            }
        }

        let hasInternalBT = allPorts.contains {
            $0.isIncluded && ($0.lastDeviceName?.localizedCaseInsensitiveContains("bluetooth") ?? false)
        }
        let btSeenButExcluded = allPorts.contains {
            !$0.isIncluded && ($0.lastDeviceName?.localizedCaseInsensitiveContains("bluetooth") ?? false)
        }
        if btSeenButExcluded && !hasInternalBT {
            issues.append(.init(.warning, L("Il Bluetooth interno è stato rilevato ma la sua porta è esclusa: dopo il riavvio sparirà.")))
        }

        return issues.sorted { $0.severity > $1.severity }
    }

    public static func hasBlockingErrors(_ project: MappingProject) -> Bool {
        validate(project).contains { $0.severity == .error }
    }
}
