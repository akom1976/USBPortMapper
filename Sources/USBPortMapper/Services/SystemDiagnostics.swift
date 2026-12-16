import Foundation
import IOKit
import USBMapCore

/// System information for the initial mapping checks.
struct SystemDiagnostics {
    var smbiosModel: String = ""
    var macOSVersion: String = ""
    var usbToolBoxLoaded = false
    var usbInjectAllLoaded = false
    /// XHCI controllers without native drivers that may need additional support.
    var unsupportedControllers: [String] = []
    /// Number of detected root ports with a connected device.
    var connectedDeviceCount = 0

    static func collect(controllers: [DetectedController]) -> SystemDiagnostics {
        var d = SystemDiagnostics()
        d.smbiosModel = sysctlString("hw.model") ?? ""
        let v = ProcessInfo.processInfo.operatingSystemVersion
        d.macOSVersion = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        // Le classi IOKit di questi kext esistono nell'IORegistry solo se il kext è caricato.
        d.usbToolBoxLoaded = serviceExists("USBToolBox")
        d.usbInjectAllLoaded = serviceExists("org_rehabman_USBInjectAll")
        d.unsupportedControllers = controllers.filter { !$0.hasNativeDriver }.map(\.acpiName)
        d.connectedDeviceCount = controllers.flatMap(\.ports).filter { $0.deviceName != nil }.count
        return d
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func serviceExists(_ className: String) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(className))
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }
}

extension SystemDiagnostics {
    static func loadedUSB() -> [String]? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/kmutil")
        task.arguments = ["showloaded", "--list-only"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, !output.isEmpty else { return nil }
        return USBInventory.loaded(String(decoding: output, as: UTF8.self))
    }

    static var bootID: String { sysctlString("kern.bootsessionuuid") ?? "" }
}
