import Foundation
import IOKit
import USBMapCore

/// Legge controller, porte e dispositivi USB dall'IORegistry tramite IOKit.
///
/// Gerarchia tipica nel piano IOService (vista con `ioreg -p IOService -l`):
/// ```
/// XHC@14              <IOPCIDevice>                 ← dispositivo PCI (vendor-id, device-id, class-code)
/// └─ XHC@14000000     <AppleUSBXHCISPTLP>           ← driver XHCI di Apple (conforme ad AppleUSBXHCI)
///    ├─ HS01@14100000 <AppleUSB20XHCIPort>          ← porta USB 2.0 (proprietà "port", "UsbConnector")
///    │  └─ Chiavetta@14100000 <IOUSBHostDevice>     ← dispositivo collegato ("USBSpeed", "USB Product Name")
///    └─ SS01@14500000 <AppleUSB30XHCIPort>          ← porta USB 3.x
/// ```
/// Nessun privilegio di root è necessario: l'IORegistry è leggibile da qualsiasi utente.
final class IORegistryScanner {

    struct ScanResult {
        var controllers: [DetectedController]
        var diagnostics: SystemDiagnostics
    }

    func scan() -> ScanResult {
        var controllers = scanNativeControllers()
        let unsupported = scanUnclaimedXHCI(native: controllers, excluding: Set(controllers.compactMap(\.pciPath)))
        controllers.append(contentsOf: unsupported)
        let diag = SystemDiagnostics.collect(controllers: controllers)
        return ScanResult(controllers: controllers, diagnostics: diag)
    }

    // MARK: Controller con driver Apple

    private func scanNativeControllers() -> [DetectedController] {
        var result: [DetectedController] = []
        forEachService(matching: "AppleUSBXHCI") { service in
            let fullName = registryName(service)
            let acpiName = String(fullName.split(separator: "@").first ?? Substring(fullName))
            let cls = className(service)

            // Dati PCI dal genitore (IOPCIDevice).
            var parent: io_registry_entry_t = 0
            var vendor: UInt16?, device: UInt16?, path: String?
            if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
                vendor = uint16Property(parent, "vendor-id")
                device = uint16Property(parent, "device-id")
                path = registryPath(parent)
                IOObjectRelease(parent)
            }

            var ports: [DetectedPort] = []
            forEachChild(of: service) { child in
                // Le porte di root del controller sono sottoclassi di AppleUSBHostPort.
                guard IOObjectConformsTo(child, "AppleUSBHostPort") != 0 else { return }
                let pName = String(registryName(child).split(separator: "@").first ?? "")
                let address = Int(uint32Property(child, "port") ?? 0)
                let connector = (property(child, "UsbConnector") as? NSNumber)?.intValue
                var dp = DetectedPort(name: pName, address: address, className: className(child),
                                      acpiConnector: connector)
                // Primo dispositivo collegato direttamente alla porta.
                forEachChild(of: child) { dev in
                    guard dp.deviceName == nil, IOObjectConformsTo(dev, "IOUSBHostDevice") != 0 else { return }
                    dp.deviceName = (property(dev, "USB Product Name") as? String)
                        ?? (property(dev, "kUSBProductString") as? String)
                        ?? registryName(dev).split(separator: "@").first.map(String.init)
                        ?? L("Dispositivo USB")
                    dp.deviceSpeed = USBSpeed.fromRegistry(
                        deviceSpeed: (property(dev, "Device Speed") as? NSNumber)?.intValue,
                        usbSpeed: (property(dev, "USBSpeed") as? NSNumber)?.intValue)
                }
                if !pName.isEmpty { ports.append(dp) }
            }

            result.append(DetectedController(acpiName: uniqueName(acpiName, in: result), className: cls,
                                             pciPath: path, vendorID: vendor, deviceID: device,
                                             hasNativeDriver: true, ports: ports,
                                             matchName: acpiName, driverPath: registryPath(service)))
            let i = result.count - 1
            result[i].declaredCount = uint32Property(service, "port-count").map(Int.init)
            result[i].mapToken = property(service, "USBPortMapperToken") as? String
            result[i].mapName = property(service, "USBPortMapperName") as? String
            result[i].hasPortTable = property(service, "ports") != nil
        }
        return result
    }

    // MARK: Controller XHCI senza driver (servono XHCI-unsupported / USBToolBox)

    /// Cerca dispositivi PCI con class-code 0x0C0330 (USB XHCI) a cui macOS non ha agganciato
    /// un driver AppleUSBXHCI.
    private func scanUnclaimedXHCI(native: [DetectedController], excluding claimedPaths: Set<String>) -> [DetectedController] {
        var result: [DetectedController] = []
        forEachService(matching: "IOPCIDevice") { pci in
            guard uint32Property(pci, "class-code") == 0x0C0330 else { return }
            let path = registryPath(pci)
            guard let path, !claimedPaths.contains(path) else { return }
            var hasDriver = false
            forEachChild(of: pci) { if IOObjectConformsTo($0, "AppleUSBXHCI") != 0 { hasDriver = true } }
            guard !hasDriver else { return }
            let name = String(registryName(pci).split(separator: "@").first ?? "XHCI")
            result.append(DetectedController(acpiName: uniqueName(name, in: native + result), className: "IOPCIDevice",
                                             pciPath: path,
                                             vendorID: uint16Property(pci, "vendor-id"),
                                             deviceID: uint16Property(pci, "device-id"),
                                             hasNativeDriver: false, ports: [], matchName: name))
        }
        return result
    }

    // MARK: Helper IOKit

    private func forEachService(matching className: String, _ body: (io_service_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            body(service)
            IOObjectRelease(service)
        }
    }

    private func forEachChild(of entry: io_registry_entry_t, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let child = IOIteratorNext(iterator), child != 0 {
            body(child)
            IOObjectRelease(child)
        }
    }

    private func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// Le proprietà ACPI/PCI numeriche sono spesso `Data` little‑endian (es. "port" = <01000000>).
    private func uint32Property(_ entry: io_registry_entry_t, _ key: String) -> UInt32? {
        switch property(entry, key) {
        case let data as Data:
            var value: UInt32 = 0
            for (i, byte) in data.prefix(4).enumerated() { value |= UInt32(byte) << (8 * UInt32(i)) }
            return value
        case let n as NSNumber:
            return n.uint32Value
        default:
            return nil
        }
    }

    private func uint16Property(_ entry: io_registry_entry_t, _ key: String) -> UInt16? {
        uint32Property(entry, key).map { UInt16(truncatingIfNeeded: $0) }
    }

    private func registryName(_ entry: io_registry_entry_t) -> String {
        // io_name_t è un buffer C di 128 caratteri.
        var buffer = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(entry, &buffer) == KERN_SUCCESS else { return "" }
        return String(cString: buffer)
    }

    private func registryPath(_ entry: io_registry_entry_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 512)   // io_string_t
        guard IORegistryEntryGetPath(entry, kIOServicePlane, &buffer) == KERN_SUCCESS else { return nil }
        return String(cString: buffer)
    }

    private func className(_ entry: io_registry_entry_t) -> String {
        guard let cf = IOObjectCopyClass(entry)?.takeRetainedValue() else { return "?" }
        return cf as String
    }

    /// Se due controller hanno lo stesso nome ACPI (succede con alcuni DSDT) aggiunge un suffisso.
    private func uniqueName(_ name: String, in existing: [DetectedController]) -> String {
        var candidate = name
        var n = 2
        while existing.contains(where: { $0.acpiName == candidate }) { candidate = "\(name)_\(n)"; n += 1 }
        return candidate
    }
}
