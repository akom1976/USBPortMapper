import Foundation

/// A snapshot of a port in IORegistry.
public struct DetectedPort: Hashable, Sendable {
    public var name: String
    public var address: Int
    public var className: String
    public var acpiConnector: Int?
    /// The connected device name, or nil when the port is empty.
    public var deviceName: String?
    public var deviceSpeed: USBSpeed?

    public init(name: String, address: Int, className: String, acpiConnector: Int? = nil,
                deviceName: String? = nil, deviceSpeed: USBSpeed? = nil) {
        self.name = name; self.address = address; self.className = className
        self.acpiConnector = acpiConnector; self.deviceName = deviceName; self.deviceSpeed = deviceSpeed
    }
}

/// A controller snapshot from the current scan.
public struct DetectedController: Hashable, Sendable {
    public var acpiName: String
    public var className: String
    public var pciPath: String?
    public var vendorID: UInt16?
    public var deviceID: UInt16?
    public var hasNativeDriver: Bool
    public var ports: [DetectedPort]
    /// Original ACPI name before any suffix added to distinguish duplicate names.
    public var matchName: String?
    /// IOService path of the XHCI driver.
    public var driverPath: String?
    public var declaredCount: Int?
    public var mapToken: String?
    public var mapName: String?
    public var hasPortTable = false

    public init(acpiName: String, className: String, pciPath: String? = nil,
                vendorID: UInt16? = nil, deviceID: UInt16? = nil,
                hasNativeDriver: Bool = true, ports: [DetectedPort] = [],
                matchName: String? = nil, driverPath: String? = nil) {
        self.matchName = matchName; self.driverPath = driverPath
        self.acpiName = acpiName; self.className = className; self.pciPath = pciPath
        self.vendorID = vendorID; self.deviceID = deviceID
        self.hasNativeDriver = hasNativeDriver; self.ports = ports
    }
}

/// A connection change detected between consecutive scans.
public struct PortActivityEvent: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case connected, disconnected }
    public let id = UUID()
    public var kind: Kind
    public var portID: String
    public var portName: String
    public var controllerID: String
    public var deviceName: String
    public var speed: USBSpeed?
    public var date: Date
}

/// Merges hardware observations with the user’s mapping choices.
public enum MappingEngine {

    /// Merges a new scan into the project.
    /// - Adds newly detected controllers and ports while preserving existing assignments.
    /// - Records the speeds observed during testing.
    /// - Automatically includes ports where a device was detected unless
    ///   the user already changed the assignment manually.
    /// - Returns: Connection changes relative to the previous scan and the current occupied ports.
    @discardableResult
    public static func merge(scan: [DetectedController],
                             into project: inout MappingProject,
                             previouslyOccupied: [String: String],
                             now: Date = Date()) -> (events: [PortActivityEvent], occupied: [String: String]) {
        var occupied: [String: String] = [:]   // portID → nome dispositivo
        var events: [PortActivityEvent] = []

        for dc in scan {
            var controller = project.controllers.first(where: { $0.id == dc.acpiName })
                ?? USBController(id: dc.acpiName, className: dc.className)
            controller.className = dc.className
            controller.pciPath = dc.pciPath ?? controller.pciPath
            controller.vendorID = dc.vendorID ?? controller.vendorID
            controller.deviceID = dc.deviceID ?? controller.deviceID
            controller.hasNativeDriver = dc.hasNativeDriver
            controller.matchName = dc.matchName ?? controller.matchName
            controller.driverPath = dc.driverPath ?? controller.driverPath

            for dp in dc.ports {
                let bus = PortBus.infer(className: dp.className, portName: dp.name)
                let id = "\(dc.acpiName)/\(dp.name)"
                var port = controller.ports.first(where: { $0.id == id })
                    ?? USBPort(name: dp.name, address: dp.address, bus: bus,
                               controllerID: dc.acpiName, acpiConnector: dp.acpiConnector)
                port.address = dp.address
                port.bus = bus
                port.acpiConnector = dp.acpiConnector

                if let device = dp.deviceName {
                    occupied[id] = device
                    port.lastDeviceName = device
                    if let s = dp.deviceSpeed { port.seenSpeeds.insert(s) }
                    // Auto‑inclusione: una porta su cui è stato visto un dispositivo è reale.
                    if !port.userEdited && port.connector == nil {
                        port.connector = port.suggestedConnector
                    }
                    if previouslyOccupied[id] != device {
                        if let previous = previouslyOccupied[id] {
                            events.append(PortActivityEvent(kind: .disconnected, portID: id, portName: dp.name,
                                                            controllerID: dc.acpiName, deviceName: previous,
                                                            speed: nil, date: now))
                        }
                        events.append(PortActivityEvent(kind: .connected, portID: id, portName: dp.name,
                                                        controllerID: dc.acpiName, deviceName: device,
                                                        speed: dp.deviceSpeed, date: now))
                    }
                }

                if let idx = controller.ports.firstIndex(where: { $0.id == id }) {
                    controller.ports[idx] = port
                } else {
                    controller.ports.append(port)
                }
            }
            controller.ports.sort { ($0.bus.rawValue, $0.address) < ($1.bus.rawValue, $1.address) }

            if let idx = project.controllers.firstIndex(where: { $0.id == controller.id }) {
                project.controllers[idx] = controller
            } else {
                project.controllers.append(controller)
            }
        }

        for (id, device) in previouslyOccupied where occupied[id] == nil {
            let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
            events.append(PortActivityEvent(kind: .disconnected, portID: id,
                                            portName: parts.last ?? id, controllerID: parts.first ?? "",
                                            deviceName: device, speed: nil, date: now))
        }
        return (events, occupied)
    }

    // MARK: Companion port

    /// Prefers an existing companion link, then a port on the other bus with matching
    /// digits in its name, such as HS03 and SS03. Returns nil if neither exists.
    public static func suggestedCompanion(for port: USBPort, in controller: USBController) -> USBPort? {
        if let cid = port.companionID, let c = controller.ports.first(where: { $0.id == cid }) { return c }
        guard port.bus != .unknown else { return nil }
        let digits = port.name.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return controller.ports.first {
            $0.bus != port.bus && $0.bus != .unknown && $0.name.filter(\.isNumber) == digits
                && ($0.companionID == nil || $0.companionID == port.id)
        }
    }

    /// Links two logical ports on one physical socket or removes the link if bID is nil.
    /// Shares comments and compatible connector assignments between the two ports.
    public static func link(_ aID: String, with bID: String?, in project: inout MappingProject) {
        // Scollega eventuali collegamenti precedenti.
        guard let a = project.port(withID: aID) else { return }
        if let bID {
            guard let b = project.port(withID: bID), a.controllerID == b.controllerID,
                  a.bus != .unknown, b.bus != .unknown, a.bus != b.bus else { return }
        }
        if let oldB = project.port(withID: aID)?.companionID {
            project.updatePort(oldB) { $0.companionID = nil }
        }
        guard let bID else {
            project.updatePort(aID) { $0.companionID = nil }
            return
        }
        if let oldA = project.port(withID: bID)?.companionID {
            project.updatePort(oldA) { $0.companionID = nil }
        }
        project.updatePort(aID) { $0.companionID = bID }
        project.updatePort(bID) { p in
            p.companionID = aID
            if p.comment.isEmpty { p.comment = a.comment }
            // Una presa fisica ha un solo tipo: la companion eredita il tipo della porta SS
            // (o della porta di partenza) se è inclusa.
            if let t = a.connector, t != .usb2TypeA || p.bus == .usb2 {
                p.connector = t; p.userEdited = true
            }
        }
        if let b = project.port(withID: bID), a.comment.isEmpty, !b.comment.isEmpty {
            project.updatePort(aID) { $0.comment = b.comment }
        }
    }

    /// Sets the connector type and optionally propagates it to an included companion.
    /// An HS companion on a USB 3 or USB-C socket uses the socket’s connector type.
    public static func setConnector(_ type: ConnectorType?, for portID: String,
                                    propagate: Bool = true, in project: inout MappingProject) {
        project.updatePort(portID) { $0.connector = type; $0.userEdited = true }
        guard propagate, let companion = project.port(withID: portID)?.companionID else { return }
        project.updatePort(companion) { p in
            // L'esclusione non si propaga: si può tenere solo la HS (es. presa usata a 480 Mb/s)
            // o solo la SS. Il tipo invece deve essere coerente.
            if let type, p.connector != nil {
                p.connector = (type == .usb2TypeA && p.bus == .usb3) ? .usb3TypeA : type
                p.userEdited = true
            }
        }
    }

    // MARK: Suggerimenti per il limite di 15 porte

    public struct LimitSuggestion: Identifiable, Hashable, Sendable {
        public var id: String { portID }
        public var portID: String
        public var portName: String
        public var reason: String
    }

    /// Ranks candidates for exclusion to bring the controller within the port limit.
    public static func limitSuggestions(for controller: USBController) -> [LimitSuggestion] {
        let excess = controller.activeEndpointCount - USBLimits.maxPortsPerController
        guard excess > 0 else { return [] }
        var out: [LimitSuggestion] = []
        let included = controller.includedPorts

        // 1. Porte incluse ma mai testate: probabilmente porte "fantasma".
        for p in included where !p.wasTested && p.connector != .internal {
            out.append(.init(portID: p.id, portName: p.name,
                             reason: L("Mai vista con un dispositivo durante i test: probabile porta fantasma o non cablata.")))
        }
        // 2. Porte SS la cui presa è marcata USB 2.0: la SS non serve.
        for p in included where p.bus == .usb3 && p.connector == .usb2TypeA && !out.contains(where: { $0.portID == p.id }) {
            out.append(.init(portID: p.id, portName: p.name,
                             reason: L("Porta SuperSpeed su una presa impostata come USB 2.0.")))
        }
        // 3. Companion HS di prese USB 3 (perdi solo i dispositivi USB 2.0 su quella presa).
        for p in included where p.bus == .usb2 && (p.connector == .usb3TypeA || p.connector == .typeCSwitch || p.connector == .typeCNoSwitch)
            && !out.contains(where: { $0.portID == p.id }) {
            out.append(.init(portID: p.id, portName: p.name,
                             reason: L("Companion USB 2.0 di una presa USB 3: escludendola, su quella presa funzioneranno solo dispositivi USB 3 (niente tastiere/mouse/chiavette 2.0).")))
        }
        return out
    }
}
