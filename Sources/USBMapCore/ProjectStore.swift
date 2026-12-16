import Foundation

/// Salvataggio e caricamento dei progetti di mappatura (`.usbmap`, JSON leggibile).
public enum ProjectStore {

    public static func encode(_ project: MappingProject) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(project)
    }

    public static func decode(_ data: Data) throws -> MappingProject {
        try decodeMigrating(data).project
    }

    /// Decodifica e aggiorna i progetti in formato vecchio.
    /// - Returns: `migrated` = true se i risultati dei test sono stati azzerati.
    public static func decodeMigrating(_ data: Data) throws -> (project: MappingProject, migrated: Bool) {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        var project = try dec.decode(MappingProject.self, from: data)
        var migrated = false
        if project.formatVersion == 1 {
            // Il formato 1 poteva salvare velocità errate (USBSpeed letto con la codifica sbagliata):
            // i test vanno ripetuti, le scelte dell'utente restano.
            for ci in project.controllers.indices {
                for pi in project.controllers[ci].ports.indices {
                    project.controllers[ci].ports[pi].seenSpeeds = []
                }
            }
            project.formatVersion = MappingProject.currentFormatVersion
            migrated = true
        }
        if let message = Validator.structureError(project) {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: message))
        }
        return (project, migrated)
    }

    public static func save(_ project: MappingProject, to url: URL) throws {
        var p = project
        p.modifiedAt = Date()
        try encode(p).write(to: url, options: .atomic)
    }

    public static func load(from url: URL) throws -> MappingProject {
        try decode(Data(contentsOf: url))
    }

    public static func loadMigrating(from url: URL) throws -> (project: MappingProject, migrated: Bool) {
        try decodeMigrating(Data(contentsOf: url))
    }
}

/// Dati dimostrativi: permettono di provare l'interfaccia su una macchina senza XHCI
/// (es. una VM) o di vedere un esempio di mappatura completa.
public enum DemoData {
    public static func controllers() -> [DetectedController] {
        var ports: [DetectedPort] = []
        for i in 1...14 {
            ports.append(DetectedPort(name: String(format: "HS%02d", i), address: i, className: "AppleUSB20XHCIPort",
                                      acpiConnector: 3))
        }
        for i in 1...10 {
            ports.append(DetectedPort(name: String(format: "SS%02d", i), address: 16 + i, className: "AppleUSB30XHCIPort",
                                      acpiConnector: 3))
        }
        ports.append(DetectedPort(name: "USR1", address: 15, className: "AppleUSB20XHCIPort", acpiConnector: 3))
        // Bluetooth interno sempre collegato.
        if let i = ports.firstIndex(where: { $0.name == "HS14" }) {
            ports[i].deviceName = "Bluetooth USB Host Controller"
            ports[i].deviceSpeed = .full
        }
        let xhc = DetectedController(acpiName: "XHC", className: "AppleUSBXHCICMP",
                                     pciPath: "IOService:/AppleACPIPlatformExpert/PCI0@0/AppleACPIPCI/XHC@14",
                                     vendorID: 0x8086, deviceID: 0xA36D, ports: ports)
        let asm = DetectedController(acpiName: "XHC2", className: "AppleUSBXHCIPCI",
                                     pciPath: "IOService:/AppleACPIPlatformExpert/PCI0@0/AppleACPIPCI/RP05@1C,4/IOPP/PXSX@0",
                                     vendorID: 0x1B21, deviceID: 0x2142,
                                     ports: [
                                        DetectedPort(name: "HS01", address: 1, className: "AppleUSB20XHCIPort"),
                                        DetectedPort(name: "HS02", address: 2, className: "AppleUSB20XHCIPort"),
                                        DetectedPort(name: "SS01", address: 3, className: "AppleUSB30XHCIPort"),
                                        DetectedPort(name: "SS02", address: 4, className: "AppleUSB30XHCIPort")
                                     ])
        return [xhc, asm]
    }
}
