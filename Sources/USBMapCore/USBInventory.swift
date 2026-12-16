import Foundation

public struct USBInventory {
    public static let known = ["USBMapDummy", "USBMapLegacyDummy", "USBMapLegacy", "USBMap", "USBPorts",
                               "USBInjectAll", "UTBDefault", "UTBMap", "USBToolBox", "XHCI-unsupported"]
    public var names: [String]
    public var portLimit: Bool

    public init(names: [String], portLimit: Bool = false) {
        self.names = names
        self.portLimit = portLimit
    }

    public static func identify(_ id: String) -> String? {
        let parts = id.lowercased().split(separator: ".").map(String.init)
        return known.first { parts.contains($0.lowercased()) }
    }

    public static func loaded(_ output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count > 5 else { return nil }
            return identify(String(fields[5]))
        }
    }

    public var conflicts: [String] {
        var warnings = [String]()
        let maps = names.filter { !["USBToolBox", "XHCI-unsupported"].contains($0) }
        if maps.count > 1 { warnings.append(L("Mappe o iniettori sovrapposti: %@", maps.joined(separator: ", "))) }
        if portLimit { warnings.append(L("Disattiva Kernel → Quirks → XhciPortLimit.")) }
        if let index = names.firstIndex(where: { ["UTBMap", "UTBDefault"].contains($0) }) {
            if let driver = names.firstIndex(of: "USBToolBox") {
                if driver > index { warnings.append(L("Carica USBToolBox prima della mappa UTB.")) }
            } else { warnings.append(L("Manca USBToolBox per la mappa UTB.")) }
        }
        if names.contains("USBToolBox") && maps.contains(where: { !$0.hasPrefix("UTB") }) {
            warnings.append(L("USBToolBox e un iniettore nativo possono interferire."))
        }
        return warnings
    }
}

/// Read the selected OpenCore configuration, never write back to the source file.
public struct OpenCoreUSB {
    private let root: [String: Any]
    private let entries: [[String: Any]]
    private let quirks: [String: Any]
    public init(data: Data) throws {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let kernel = root["Kernel"] as? [String: Any],
              let add = kernel["Add"] as? [[String: Any]], let quirks = kernel["Quirks"] as? [String: Any],
              add.allSatisfy({ $0["Enabled"] is Bool && $0["BundlePath"] is String }) else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        self.root = root
        self.entries = add
        self.quirks = quirks
    }

    private func name(_ entry: [String: Any]) -> String {
        ((entry["BundlePath"] as? String ?? "") as NSString).lastPathComponent
    }

    private func identifier(_ entry: [String: Any]) -> String? {
        let path = name(entry)
        return USBInventory.known.first { ($0 + ".kext").caseInsensitiveCompare(path) == .orderedSame }
    }

    public var inventory: USBInventory {
        USBInventory(names: entries.compactMap {
            $0["Enabled"] as? Bool == true ? identifier($0) : nil
        }, portLimit: quirks["XhciPortLimit"] as? Bool == true)
    }

    public func prepared(for project: MappingProject) throws -> Data {
        guard !Validator.hasBlockingErrors(project),
              !["USBToolBox", "USBInjectAll", "XHCI-unsupported", "UTBDefault"].contains(USBInventory.identify(project.bundleName) ?? "") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        var config = root
        var kernel = root["Kernel"] as? [String: Any] ?? [:]
        var options = quirks
        options["XhciPortLimit"] = false
        var add = entries
        let bundle = project.bundleName + ".kext"
        // An unknown bundle with the requested name could be an unrelated executable driver.
        if add.contains(where: {
            name($0).caseInsensitiveCompare(bundle) == .orderedSame &&
            (($0["ExecutablePath"] as? String ?? "") != "" || identifier($0) == nil && $0["Comment"] as? String != "USB Port Mapper")
        }) {
            throw KextGenerator.GeneratorError.serialization(L("Il nome scelto è già usato da un altro kext."))
        }
        var hasDriver = false
        for i in add.indices {
            let id = identifier(add[i])
            if id == "USBToolBox", project.kextFlavor == .utbMap {
                if add[i]["Enabled"] as? Bool == true { hasDriver = true }
                continue
            }
            if (id != nil && id != "XHCI-unsupported") || add[i]["Comment"] as? String == "USB Port Mapper" { add[i]["Enabled"] = false }
        }
        if project.kextFlavor == .utbMap && !hasDriver {
            throw KextGenerator.GeneratorError.serialization(L("Abilita prima USBToolBox nel config di origine."))
        }
        add.removeAll { ($0["BundlePath"] as? String)?.caseInsensitiveCompare(bundle) == .orderedSame }
        add.append(["Arch": "x86_64", "BundlePath": bundle, "Comment": "USB Port Mapper",
                    "Enabled": true, "ExecutablePath": "", "MaxKernel": "", "MinKernel": "",
                    "PlistPath": "Contents/Info.plist"])
        kernel["Add"] = add
        kernel["Quirks"] = options
        config["Kernel"] = kernel
        return try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
    }
}
