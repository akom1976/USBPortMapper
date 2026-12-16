import Foundation

// MARK: - Tipo di connettore (valore `UsbConnector` scritto nel kext)

/// Tipo fisico della presa, come lo intende macOS (`UsbConnector` in ACPI / nel kext).
/// Solo i valori utili su un Hackintosh desktop/portatile sono esposti all'utente.
public enum ConnectorType: Int, Codable, CaseIterable, Identifiable, Sendable {
    case usb2TypeA     = 0    // Presa Type‑A USB 2.0
    case usb3TypeA     = 3    // Presa Type‑A USB 3.x
    case typeCSwitch   = 9    // Type‑C, stesse porte HS/SS in entrambi i versi (switch)
    case typeCNoSwitch = 10   // Type‑C, ogni verso usa una porta SS diversa
    case `internal`    = 255  // Interna: Bluetooth, webcam, touch screen, lettori…

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .usb2TypeA:     return "USB 2.0"
        case .usb3TypeA:     return "USB 3.x"
        case .typeCSwitch:   return L("USB‑C con switch")
        case .typeCNoSwitch: return L("USB‑C senza switch")
        case .internal:      return L("Interna")
        }
    }

    public var shortCode: String { "Type \(rawValue)" }

    /// Spiegazione breve mostrata nei tooltip.
    public var help: String {
        switch self {
        case .usb2TypeA:
            return L("Presa Type‑A collegata solo al bus USB 2.0 (o porta HS di una presa usata solo a 480 Mb/s).")
        case .usb3TypeA:
            return L("Presa Type‑A USB 3.x. Imposta questo tipo sia sulla porta SS sia sulla sua companion HS.")
        case .typeCSwitch:
            return L("USB‑C che usa le stesse porte in entrambi i versi del connettore (switch/mux sulla scheda).")
        case .typeCNoSwitch:
            return L("USB‑C che usa una porta SS diversa a seconda del verso: mappa entrambe le porte SS.")
        case .internal:
            return L("Dispositivo interno sempre collegato (Bluetooth, webcam, hub RGB…). Evita problemi di sleep e il Bluetooth che scompare.")
        }
    }

    /// Nome di un simbolo SF Symbols adatto.
    public var symbol: String {
        switch self {
        case .usb2TypeA, .usb3TypeA:     return "cable.connector"
        case .typeCSwitch, .typeCNoSwitch: return "cable.connector.horizontal"
        case .internal:                  return "cpu"
        }
    }

    /// Tipo suggerito da un valore UsbConnector letto dall'ACPI/IORegistry.
    public init?(acpiValue: Int) {
        self.init(rawValue: acpiValue)
    }
}

// MARK: - Bus della porta

/// Bus logico della porta: le prese USB 3 espongono DUE porte (HSxx per 2.0, SSxx per 3.x).
public enum PortBus: String, Codable, Sendable {
    case usb2    // High‑Speed (HSxx / AppleUSB20XHCIPort)
    case usb3    // SuperSpeed (SSxx / AppleUSB30XHCIPort)
    case unknown

    public var title: String {
        switch self {
        case .usb2: return "USB 2.0 (HS)"
        case .usb3: return "USB 3.x (SS)"
        case .unknown: return L("Sconosciuto")
        }
    }

    /// Deduce il bus dal nome della classe IOKit o, in mancanza, dal nome ACPI.
    public static func infer(className: String, portName: String) -> PortBus {
        if className.contains("20") { return .usb2 }
        if className.contains("30") { return .usb3 }
        let upper = portName.uppercased()
        if upper.hasPrefix("HS") || upper.hasPrefix("USR") { return .usb2 }
        if upper.hasPrefix("SS") { return .usb3 }
        return .unknown
    }
}

// MARK: - Velocità negoziata

/// Codici Device Speed salvati nei progetti.
public enum USBSpeed: Int, Codable, CaseIterable, Comparable, Sendable {
    case low = 0, full = 1, high = 2, superSpeed = 3, superSpeedPlus = 4, superSpeedPlus2x2 = 5

    public var title: String {
        switch self {
        case .low:               return "Low Speed (1,5 Mb/s)"
        case .full:              return "Full Speed (12 Mb/s)"
        case .high:              return "High Speed (480 Mb/s)"
        case .superSpeed:        return "SuperSpeed (5 Gb/s)"
        case .superSpeedPlus:    return "SuperSpeed+ (10 Gb/s)"
        case .superSpeedPlus2x2: return "SuperSpeed+ 2x2 (20 Gb/s)"
        }
    }

    public static func fromRegistry(deviceSpeed: Int?, usbSpeed: Int?) -> USBSpeed? {
        // IOUSBHostConnectionSpeed e Device Speed hanno codifiche distinte.
        switch usbSpeed {
        case 1: return .full
        case 2: return .low
        case 3: return .high
        case 4: return .superSpeed
        case 5: return .superSpeedPlus
        case 6: return .superSpeedPlus2x2
        default: return deviceSpeed.flatMap(Self.init(rawValue:))
        }
    }

    /// true se la velocità è USB 3.x.
    public var isSuperSpeed: Bool { self >= .superSpeed }

    public static func < (a: USBSpeed, b: USBSpeed) -> Bool { a.rawValue < b.rawValue }
}

// MARK: - Porta

public struct USBPort: Codable, Identifiable, Hashable, Sendable {
    /// Identificativo stabile: "<controller>/<nome porta>", es. "XHC/HS01".
    public var id: String
    /// Nome ACPI della porta (HS01, SS03, PRT1…). Diventa la chiave nel dizionario `ports` del kext.
    public var name: String
    /// Indirizzo della porta sul controller (proprietà `port`, 1…26 tipicamente).
    public var address: Int
    public var bus: PortBus
    public var controllerID: String
    /// `UsbConnector` già presente nell'ACPI (se esiste). Utile come suggerimento.
    public var acpiConnector: Int?

    // — Scelte dell'utente —
    /// Tipo di connettore assegnato. `nil` = porta esclusa dal kext.
    public var connector: ConnectorType?
    /// Descrizione libera della presa fisica (es. "Frontale sx alta").
    public var comment: String
    /// ID della porta companion (HS ↔ SS della stessa presa fisica).
    public var companionID: String?
    /// true quando l'utente ha modificato a mano tipo/inclusione: non sovrascrivere automaticamente.
    public var userEdited: Bool

    // — Dati raccolti durante i test —
    /// Velocità osservate su questa porta durante la sessione di mappatura.
    public var seenSpeeds: Set<USBSpeed>
    /// Ultimo dispositivo visto sulla porta.
    public var lastDeviceName: String?

    public init(name: String, address: Int, bus: PortBus, controllerID: String,
                acpiConnector: Int? = nil, connector: ConnectorType? = nil,
                comment: String = "", companionID: String? = nil, userEdited: Bool = false,
                seenSpeeds: Set<USBSpeed> = [], lastDeviceName: String? = nil) {
        self.id = "\(controllerID)/\(name)"
        self.name = name
        self.address = address
        self.bus = bus
        self.controllerID = controllerID
        self.acpiConnector = acpiConnector
        self.connector = connector
        self.comment = comment
        self.companionID = companionID
        self.userEdited = userEdited
        self.seenSpeeds = seenSpeeds
        self.lastDeviceName = lastDeviceName
    }

    public var isIncluded: Bool { connector != nil }
    public var wasTested: Bool { !seenSpeeds.isEmpty }
    /// Etichetta "Port 01".
    public var addressLabel: String { String(format: "Port %02d", address) }

    /// Tipo di connettore più probabile, dedotto da bus, ACPI e dispositivi visti.
    public var suggestedConnector: ConnectorType {
        // 1. Dispositivi tipicamente interni (prioritari: l'ACPI spesso li dichiara come Type‑A).
        if let dev = lastDeviceName?.lowercased(),
           ["bluetooth", "camera", "webcam", "facetime", "aura", "rgb", "fingerprint", "touch", "card reader"]
            .contains(where: { dev.contains($0) }) {
            return .internal
        }
        // 2. Valore UsbConnector già presente in ACPI, se coerente con il bus.
        //    (Una porta SS non può essere "USB 2.0".)
        if let acpi = acpiConnector, let t = ConnectorType(acpiValue: acpi),
           !(t == .usb2TypeA && bus == .usb3) {
            return t
        }
        if bus == .usb3 || seenSpeeds.contains(where: { $0.isSuperSpeed }) { return .usb3TypeA }
        return .usb2TypeA
    }
}

// MARK: - Controller

public struct USBController: Codable, Identifiable, Hashable, Sendable {
    /// Nome ACPI del controller (XHC, XHC1, PTXH…). Usato anche come ID.
    public var id: String
    /// Classe del driver (AppleUSBXHCISPTLP, AppleUSBXHCIPCI…) oppure "IOPCIDevice" se senza driver.
    public var className: String
    /// Percorso IOService del dispositivo PCI (per IOPathMatch).
    public var pciPath: String?
    public var vendorID: UInt16?
    public var deviceID: UInt16?
    /// true se macOS ha caricato un driver XHCI nativo per questo controller.
    public var hasNativeDriver: Bool
    public var ports: [USBPort]
    /// Nome ACPI reale (per IONameMatch). Diverso da `id` solo quando due controller hanno
    /// lo stesso nome e l'app aggiunge un suffisso (es. "XHC_2"). `nil` nei progetti vecchi = `id`.
    public var matchName: String?
    /// Percorso IOService del driver XHCI (per IOPathMatch quando i nomi ACPI sono duplicati).
    public var driverPath: String?

    public init(id: String, className: String, pciPath: String? = nil,
                vendorID: UInt16? = nil, deviceID: UInt16? = nil,
                hasNativeDriver: Bool = true, ports: [USBPort] = [],
                matchName: String? = nil, driverPath: String? = nil) {
        self.matchName = matchName
        self.driverPath = driverPath
        self.id = id
        self.className = className
        self.pciPath = pciPath
        self.vendorID = vendorID
        self.deviceID = deviceID
        self.hasNativeDriver = hasNativeDriver
        self.ports = ports
    }

    /// Nome usato per IONameMatch nel kext.
    public var nameForMatching: String { matchName ?? id }

    public var includedPorts: [USBPort] { ports.filter(\.isIncluded) }
    /// Porte che contano nel limite di 15 endpoint di macOS.
    public var activeEndpointCount: Int { includedPorts.count }
    /// Numero di porta più alto incluso → `port-count` del kext.
    public var portCount: Int { includedPorts.map(\.address).max() ?? 0 }
    public var isOverLimit: Bool { activeEndpointCount > USBLimits.maxPortsPerController }

    /// Valore `IOPCIPrimaryMatch`, es. "0xa36d8086" (device<<16 | vendor).
    public var pciPrimaryMatch: String? {
        guard let v = vendorID, let d = deviceID else { return nil }
        return String(format: "0x%04x%04x", d, v)
    }

    public var pciIDLabel: String {
        guard let v = vendorID, let d = deviceID else { return L("ID PCI sconosciuto") }
        return String(format: "%04X:%04X", v, d)
    }
}

public enum USBLimits {
    /// macOS (da 10.11 in poi) gestisce al massimo 15 porte per controller XHCI.
    public static let maxPortsPerController = 15
}

// MARK: - Formato del kext

public enum KextFlavor: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Kext "codeless" che usa la classe Apple AppleUSBHostMergeProperties. Nessuna dipendenza.
    case usbMap
    /// Kext per USBToolBox (richiede USBToolBox.kext caricato prima). Funziona anche con
    /// controller non supportati nativamente e senza dipendere dallo SMBIOS.
    case utbMap

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .usbMap: return L("USBMap.kext (nativo)")
        case .utbMap: return "UTBMap.kext (USBToolBox)"
        }
    }

    public var defaultBundleName: String {
        switch self {
        case .usbMap: return "USBMap"
        case .utbMap: return "UTBMap"
        }
    }

    public var help: String {
        switch self {
        case .usbMap:
            return L("Kext senza codice basato su AppleUSBHostMergeProperties. Funziona solo con controller già gestiti da macOS ed è legato al modello SMBIOS: se cambi SMBIOS va rigenerato.")
        case .utbMap:
            return L("Da usare insieme a USBToolBox.kext (caricato prima in config.plist). Indicato per controller non nativi, AMD/ASMedia, o se cambi spesso SMBIOS.")
        }
    }
}

// MARK: - Progetto di mappatura (file .usbmap)

public struct MappingProject: Codable, Sendable {
    public static let fileExtension = "usbmap"
    /// 2: le velocità dei test sono lette con la codifica corretta di IOUSBHostConnectionSpeed.
    ///    I progetti in formato 1 vengono migrati azzerando i risultati dei test.
    public static let currentFormatVersion = 2

    public var formatVersion: Int
    public var smbiosModel: String
    public var macOSVersion: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var kextFlavor: KextFlavor
    public var bundleName: String
    /// Se true, aggiunge la chiave `model` alle personality (consigliato con USBMap).
    public var matchModel: Bool
    public var controllers: [USBController]

    public init(smbiosModel: String = "", macOSVersion: String = "",
                kextFlavor: KextFlavor = .usbMap, controllers: [USBController] = []) {
        self.formatVersion = Self.currentFormatVersion
        self.smbiosModel = smbiosModel
        self.macOSVersion = macOSVersion
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.kextFlavor = kextFlavor
        self.bundleName = kextFlavor.defaultBundleName
        self.matchModel = true
        self.controllers = controllers
    }

    /// Trova (in lettura) una porta dato il suo ID.
    public func port(withID id: String) -> USBPort? {
        for c in controllers { if let p = c.ports.first(where: { $0.id == id }) { return p } }
        return nil
    }

    /// Modifica una porta in place dato il suo ID.
    public mutating func updatePort(_ id: String, _ change: (inout USBPort) -> Void) {
        for ci in controllers.indices {
            if let pi = controllers[ci].ports.firstIndex(where: { $0.id == id }) {
                change(&controllers[ci].ports[pi])
                modifiedAt = Date()
                return
            }
        }
    }
}
