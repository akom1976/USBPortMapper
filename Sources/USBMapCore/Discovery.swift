import Foundation

/// A snapshot of the exported map, kept separate from the editable project.
public struct BootCheck: Codable, Sendable {
    public let boot: String
    public let token: String
    public let expected: MappingProject
    public let temporary: Bool
    public let protectedAddresses: [String: Set<Int>]?

    public init(boot: String, expected: MappingProject, temporary: Bool, live: [DetectedController] = []) {
        self.boot = boot
        self.expected = expected
        self.temporary = temporary
        token = UUID().uuidString
        var required = [String: Set<Int>]()
        for c in expected.controllers {
            guard let source = live.first(where: { Discovery.sameHardware(c, $0) }) else { continue }
            required[c.id] = Set(c.includedPorts.map(\.address)).intersection(source.ports.map(\.address))
        }
        protectedAddresses = required
    }

    public func differences(scan: [DetectedController], model: String, boot current: String) -> [String] {
        guard !current.isEmpty, !boot.isEmpty, current != boot else {
            return [L("Riavvio non ancora rilevato.")]
        }
        var result = [String]()
        if expected.matchModel && expected.smbiosModel != model {
            result.append(L("SMBIOS diverso da %@", expected.smbiosModel))
        }
        for c in expected.controllers where c.activeEndpointCount > 0 {
            guard let actual = scan.first(where: { Discovery.sameHardware(c, $0) }) else {
                result.append(L("%@ assente o diverso", c.id))
                continue
            }
            if actual.mapToken != token {
                result.append(L("%@ · firma della mappa non rilevata", c.id))
            }
            if temporary && actual.ports.isEmpty {
                result.append(L("%@ · nessuna porta pubblicata", c.id))
            }
            let wanted = Set(c.includedPorts.map(\.address))
            for p in c.includedPorts {
                let key = "\(c.id) · \(p.name) [\(p.address)]"
                guard let port = actual.ports.first(where: { $0.address == p.address }) else {
                    if !temporary || protectedAddresses?[c.id]?.contains(p.address) == true {
                        result.append(L("%@ assente", key))
                    }
                    continue
                }
                if port.name != p.name { result.append(L("%@ rilevata come %@", key, port.name)) }
                if !temporary {
                    if p.connector?.rawValue != port.acpiConnector {
                        result.append(L("%@ · UsbConnector diverso o assente", key))
                    }
                    if p.bus != .unknown && PortBus.infer(className: port.className, portName: port.name) != p.bus {
                        result.append(L("%@ · bus diverso", key))
                    }
                }
            }
            for p in actual.ports where !wanted.contains(p.address) {
                result.append(L("%@ · porta inattesa %@ [%@]", c.id, p.name, p.address))
            }
            if Set(actual.ports.map(\.address)).count != actual.ports.count {
                result.append(L("%@ · indirizzi duplicati", c.id))
            }
        }
        return result
    }
}

public enum Discovery {
    public static let dummyName = "USBMapDummy"

    public static func sameHardware(_ c: USBController, _ scan: DetectedController) -> Bool {
        c.id == scan.acpiName && c.pciPath == scan.pciPath &&
        c.vendorID == scan.vendorID && c.deviceID == scan.deviceID
    }

    public static func maximum(_ c: DetectedController) -> Int {
        let highest = c.ports.map(\.address).filter { (1...255).contains($0) }.max() ?? 1
        let declared = c.declaredCount.flatMap { (1...255).contains($0) ? $0 : nil } ?? 0
        return max(highest, declared)
    }

    public static func candidates(_ c: DetectedController, through upper: Int,
                                  attempted: Set<Int> = []) -> [Int] {
        let excluded = attempted.union(c.ports.map(\.address))
        return (1...min(255, max(1, upper))).filter { !excluded.contains($0) }
    }

    /// Keep a controller's current names when a dummy UKxx represents an already known address.
    public static func reconcile(_ scan: [DetectedController], with project: MappingProject) -> [DetectedController] {
        scan.map { live in
            guard let saved = project.controllers.first(where: { sameHardware($0, live) }) else { return live }
            var result = live
            for i in live.ports.indices where live.ports[i].name.hasPrefix("UK") {
                if let original = saved.ports.first(where: { $0.address == live.ports[i].address }) {
                    result.ports[i].name = original.name
                }
            }
            return result
        }
    }

    public static func dummy(scan: [DetectedController], model: String, target: String,
                             through upper: Int, attempted: Set<Int>, pinned: Set<Int>) throws -> MappingProject {
        func invalid(_ reason: String) -> KextGenerator.GeneratorError { .serialization(reason) }
        guard let selected = scan.first(where: { $0.acpiName == target && $0.hasNativeDriver }),
              (1...255).contains(upper), !model.isEmpty else {
            throw invalid(L("Controller nativo, intervallo o SMBIOS non disponibile."))
        }
        let limit = USBLimits.maxPortsPerController
        let keep = pinned.union(selected.ports.filter { $0.deviceName != nil }.map(\.address))
        guard keep.isSubset(of: Set(selected.ports.map(\.address))), keep.count < limit else {
            throw invalid(L("Libera almeno una porta e controlla quelle da mantenere."))
        }
        let next = candidates(selected, through: upper, attempted: attempted).prefix(limit - keep.count)
        guard !next.isEmpty else { throw invalid(L("Nessun nuovo indirizzo da provare.")) }
        var result = MappingProject(smbiosModel: model)
        result.bundleName = dummyName
        for live in scan where live.hasNativeDriver {
            let addresses = live.ports.map(\.address)
            guard addresses.allSatisfy({ (1...255).contains($0) }), Set(addresses).count == addresses.count else {
                throw invalid(L("%@ · indirizzi assenti o ambigui", live.acpiName))
            }
            let probing = live.acpiName == target
            let chosen = probing ? keep.union(next).sorted() : addresses
            guard chosen.count <= limit else { throw invalid(L("%@ supera il limite di 15 porte.", live.acpiName)) }
            var controller = USBController(id: live.acpiName, className: live.className, pciPath: live.pciPath,
                                           vendorID: live.vendorID, deviceID: live.deviceID,
                                           matchName: live.matchName, driverPath: live.driverPath)
            for address in chosen {
                let port = live.ports.first { $0.address == address }
                let name = probing ? String(format: "UK%02d", address) : (port?.name ?? "")
                let type = port?.acpiConnector.flatMap { ConnectorType(rawValue: $0) } ?? .usb3TypeA
                controller.ports.append(USBPort(name: name, address: address, bus: .unknown,
                                                controllerID: controller.id, connector: type))
            }
            result.controllers.append(controller)
        }
        if let error = Validator.validate(result).first(where: { $0.severity == .error }) {
            throw invalid(error.message)
        }
        return result
    }
}
