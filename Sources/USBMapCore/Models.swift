import Foundation

// MARK: - Tipo di connettore (valore `UsbConnector` scritto nel kext)

/// Physical connector type as represented by UsbConnector in ACPI or the kext.
/// The interface exposes values relevant to Hackintosh desktops and laptops.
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

    /// Short description for tooltips.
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

    /// Name of the corresponding SF Symbol.
    public var symbol: String {
        switch self {
        case .usb2TypeA, .usb3TypeA:     return "cable.connector"
        case .typeCSwitch, .typeCNoSwitch: return "cable.connector.horizontal"
        case .internal:                  return "cpu"
        }
    }

    /// Suggests a connector type from the UsbConnector value in ACPI or IORegistry.
    public init?(acpiValue: Int) {
        self.init(rawValue: acpiValue)
    }
}

// MARK: - Bus della porta

/// Logical USB bus. A USB 3 socket typically exposes an HS port for USB 2 and an SS port for USB 3.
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

    /// Infers the bus from the IOKit class name, falling back to the ACPI name.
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

/// Device Speed codes stored in project files.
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

    /// Whether the speed is USB 3.x or faster.
    public var isSuperSpeed: Bool { self >= .superSpeed }

    public static func < (a: USBSpeed, b: USBSpeed) -> Bool { a.rawValue < b.rawValue }
}

// MARK: - Porta

public struct USBPort: Codable, Identifiable, Hashable, Sendable {
    /// Stable identifier combining controller and port names, such as XHC/HS01.
    public var id: String
    /// ACPI name such as HS01, SS03, or PRT1, used as the key in the kext’s ports dictionary.
    public var name: String
    /// Controller port address from the port property, typically 1 through 26.
    public var address: Int
    public var bus: PortBus
    public var controllerID: String
    /// Existing ACPI UsbConnector value, if available, used as a hint.
    public var acpiConnector: Int?

    // — Scelte dell'utente —
    /// Assigned connector type. A nil value excludes the port from the kext.
    public var connector: ConnectorType?
    /// User description of the physical socket, such as “Upper left front”.
    public var comment: String
    /// Identifier of the HS or SS companion on the same socket.
    public var companionID: String?
    /// Whether a manual assignment should take precedence over automatic detection.
    public var userEdited: Bool

    // — Dati raccolti durante i test —
    /// Speeds observed on this port during the mapping session.
    public var seenSpeeds: Set<USBSpeed>
    /// Last device observed on this port.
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
    /// Formatted address label, such as “Port 01”.
    public var addressLabel: String { String(format: "Port %02d", address) }

    /// Likely connector type based on the bus, ACPI data, and observed devices.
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
    /// Controller identifier derived from an ACPI name such as XHC, XHC1, or PTXH.
    public var id: String
    /// Driver class such as AppleUSBXHCISPTLP or AppleUSBXHCIPCI, or IOPCIDevice if unclaimed.
    public var className: String
    /// IOService path of the PCI device for IOPathMatch.
    public var pciPath: String?
    public var vendorID: UInt16?
    public var deviceID: UInt16?
    /// Whether macOS loaded a native XHCI driver for this controller.
    public var hasNativeDriver: Bool
    public var ports: [USBPort]
    /// Actual ACPI name for IONameMatch. When multiple controllers share a name,
    /// the identifier may include a suffix such as XHC_2. Older projects fall back to the identifier.
    public var matchName: String?
    /// IOService path of the XHCI driver for IOPathMatch when ACPI names collide.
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

    /// Name to use for IONameMatch in the generated kext.
    public var nameForMatching: String { matchName ?? id }

    public var includedPorts: [USBPort] { ports.filter(\.isIncluded) }
    /// Ports that count toward the macOS limit of 15 logical ports.
    public var activeEndpointCount: Int { includedPorts.count }
    /// Highest included port address, used as the kext’s port-count value.
    public var portCount: Int { includedPorts.map(\.address).max() ?? 0 }
    public var isOverLimit: Bool { activeEndpointCount > USBLimits.maxPortsPerController }

    /// IOPCIPrimaryMatch value, such as 0xa36d8086, with the device ID above the vendor ID.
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
    /// macOS limits each XHCI controller to 15 logical ports.
    public static let maxPortsPerController = 15
}

// MARK: - Formato del kext

public enum KextFlavor: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Codeless kext using AppleUSBHostMergeProperties without an additional driver.
    case usbMap
    /// Map for USBToolBox. Load USBToolBox.kext before this bundle.
    /// Model matching is optional. Some controllers may require additional driver support.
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
    /// Format 2 uses the IOUSBHostConnectionSpeed encoding for recorded speeds.
    /// Migration from format 1 clears previous test results.
    public static let currentFormatVersion = 2

    public var formatVersion: Int
    public var smbiosModel: String
    public var macOSVersion: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var kextFlavor: KextFlavor
    public var bundleName: String
    /// Whether to add a model key to each personality for SMBIOS matching.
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

    /// Looks up a port by its identifier.
    public func port(withID id: String) -> USBPort? {
        for c in controllers { if let p = c.ports.first(where: { $0.id == id }) { return p } }
        return nil
    }

    /// Updates a port in place by its identifier.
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
