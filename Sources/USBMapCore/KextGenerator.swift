import Foundation

/// Generates a codeless OpenCore kext containing only Contents/Info.plist.
///
/// Bundle structure
/// ```
/// USBMap.kext/
/// └── Contents/
///     └── Info.plist
/// ```
/// In OpenCore, add the bundle under Kernel → Add in config.plist.
/// Set BundlePath to USBMap.kext and PlistPath to Contents/Info.plist. Leave ExecutablePath empty.
public enum KextGenerator {

    public enum GeneratorError: LocalizedError {
        case serialization(String)
        case destinationExists(URL)
        public var errorDescription: String? {
            switch self {
            case .serialization(let m): return L("Impossibile creare Info.plist: %@", m)
            case .destinationExists(let u): return L("Esiste già %@ nella destinazione.", u.lastPathComponent)
            }
        }
    }

    // MARK: Codifica

    /// Encodes port and port-count values as four little-endian bytes.
    public static func portData(_ value: Int) -> Data {
        var le = UInt32(truncatingIfNeeded: value).littleEndian
        return Data(bytes: &le, count: 4)
    }

    /// Returns a personality name such as XHC-iMac19,1 with model matching or XHC without it.
    public static func personalityName(for controller: USBController, project: MappingProject) -> String {
        project.matchModel && !project.smbiosModel.isEmpty
            ? "\(controller.id)-\(project.smbiosModel)" : controller.id
    }

    /// Builds the controller’s ports dictionary keyed by ACPI port name.
    static func portsDictionary(for controller: USBController) -> [String: Any] {
        var ports: [String: Any] = [:]
        for p in controller.includedPorts {
            guard let type = p.connector else { continue }
            var entry: [String: Any] = [
                "UsbConnector": type.rawValue,
                "usb-port-type": type.rawValue,
                "usb-port-number": portData(p.address),
                "port": portData(p.address)
            ]
            var comment = type.title
            if !p.comment.isEmpty { comment += " — \(p.comment)" }
            entry["Comment"] = comment
            ports[p.name] = entry
        }
        return ports
    }

    /// Creates an IOKit personality for one controller.
    static func personality(for c: USBController, project: MappingProject, bundleID: String, token: String?) -> [String: Any] {
        var merge: [String: Any] = [
            "port-count": portData(c.portCount),
            "ports": portsDictionary(for: c)
        ]
        if let token {
            merge["USBPortMapperToken"] = token
            merge["USBPortMapperName"] = project.bundleName
        }
        var dict: [String: Any]
        switch project.kextFlavor {
        case .usbMap:
            // Kext nativo: le proprietà vengono fuse nel driver XHCI di Apple.
            dict = [
                "CFBundleIdentifier": "com.apple.driver.AppleUSBHostMergeProperties",
                "IOClass": "AppleUSBHostMergeProperties",
                "IOProviderClass": c.hasNativeDriver ? c.className : "AppleUSBXHCIPCI",
                "IONameMatch": c.nameForMatching,
                "IOProviderMergeProperties": merge,
                "kConfigurationName": c.id,
                "kIsXHC": true
            ]
            // Matching sul nome della classe esatta (es. AppleUSBXHCISPTLP) è più preciso;
            // se la classe non è XHCI usa la superclasse comune.
            if !c.className.hasPrefix("Apple") || !c.className.contains("XHCI") {
                dict["IOProviderClass"] = "AppleUSBXHCIPCI"
            }
            // Due controller esportati con lo stesso nome ACPI: IONameMatch da solo li confonderebbe,
            // quindi si aggiunge il percorso esatto del driver nell'IORegistry.
            if hasDuplicateMatchName(c, in: project), let path = c.driverPath {
                dict["IOPathMatch"] = path
            }
        case .utbMap:
            // USBToolBox: si aggancia al dispositivo PCI tramite il suo ID.
            dict = [
                "CFBundleIdentifier": "com.dhinakg.USBToolBox.kext",
                "IOClass": "USBToolBox",
                "IOMatchCategory": "USBToolBox",
                "IOProviderClass": "IOPCIDevice",
                "IOProviderMergeProperties": merge
            ]
            if let pm = c.pciPrimaryMatch { dict["IOPCIPrimaryMatch"] = pm }
            if let path = c.pciPath { dict["IOPathMatch"] = path }
        }
        if project.matchModel && !project.smbiosModel.isEmpty {
            dict["model"] = project.smbiosModel
        }
        return dict
    }

    /// Returns true if another exported controller uses the same IONameMatch value.
    static func hasDuplicateMatchName(_ c: USBController, in project: MappingProject) -> Bool {
        project.controllers.contains {
            $0.id != c.id && $0.activeEndpointCount > 0 && $0.nameForMatching == c.nameForMatching
        }
    }

    /// Builds the complete Info.plist dictionary.
    public static func infoDictionary(for project: MappingProject, token: String? = nil) -> [String: Any] {
        let name = project.bundleName.trimmingCharacters(in: .whitespaces)
        let bundleID = "com.hackintosh.\(name.replacingOccurrences(of: " ", with: ""))"
        var personalities: [String: Any] = [:]
        for c in project.controllers where c.activeEndpointCount > 0 {
            personalities[personalityName(for: c, project: project)] =
                personality(for: c, project: project, bundleID: bundleID, token: token)
        }
        var info: [String: Any] = [
            "CFBundleDevelopmentRegion": "English",
            "CFBundleGetInfoString": "\(name) 1.0 — generated by USB Port Mapper",
            "CFBundleIdentifier": bundleID,
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": name,
            "CFBundlePackageType": "KEXT",
            "CFBundleShortVersionString": "1.0",
            "CFBundleSignature": "????",
            "CFBundleVersion": "1.0",
            "IOKitPersonalities": personalities,
            "OSBundleRequired": "Root"
        ]
        if project.kextFlavor == .utbMap {
            info["OSBundleLibraries"] = ["com.dhinakg.USBToolBox.kext": "1.0.0"]
        }
        return info
    }

    /// Serializes Info.plist as XML for export and preview.
    public static func infoPlistData(for project: MappingProject, token: String? = nil) throws -> Data {
        do {
            return try PropertyListSerialization.data(fromPropertyList: infoDictionary(for: project, token: token),
                                                      format: .xml, options: 0)
        } catch {
            throw GeneratorError.serialization(error.localizedDescription)
        }
    }

    public static func infoPlistString(for project: MappingProject) -> String {
        (try? infoPlistData(for: project)).flatMap { String(data: $0, encoding: .utf8) } ?? "<!-- errore -->"
    }

    /// Writes the bundle to the selected directory and returns its URL.
    @discardableResult
    public static func writeKext(for project: MappingProject, to directory: URL,
                                 overwrite: Bool = false, token: String? = nil) throws -> URL {
        if let issue = Validator.validate(project).first(where: { $0.severity == .error }) {
            throw GeneratorError.serialization(issue.message)
        }
        let data = try infoPlistData(for: project, token: token)
        let fm = FileManager.default
        let kextURL = directory.appendingPathComponent("\(project.bundleName).kext", isDirectory: true)
        let exists = fm.fileExists(atPath: kextURL.path)
        guard overwrite || !exists else { throw GeneratorError.destinationExists(kextURL) }

        // Prepara l'intero bundle sul volume di destinazione prima di sostituire quello esistente.
        let staged = directory.appendingPathComponent(".usbmap-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staged, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staged) }
        let contents = staged.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: false)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        if exists {
            _ = try fm.replaceItemAt(kextURL, withItemAt: staged, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: staged, to: kextURL)
        }
        return kextURL
    }

    /// Generates an entry for Kernel → Add in config.plist.
    public static func configPlistSnippet(for project: MappingProject) -> String {
        """
        <dict>
            <key>Arch</key><string>x86_64</string>
            <key>BundlePath</key><string>\(project.bundleName).kext</string>
            <key>Comment</key><string>USB map generated by USB Port Mapper</string>
            <key>Enabled</key><true/>
            <key>ExecutablePath</key><string></string>
            <key>MaxKernel</key><string></string>
            <key>MinKernel</key><string></string>
            <key>PlistPath</key><string>Contents/Info.plist</string>
        </dict>
        """
    }
}
