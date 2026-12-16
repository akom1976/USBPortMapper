import XCTest
@testable import USBMapCore

/// Test per le verifiche residue dell'audit del 16/12/2026.
final class ResidualChecksTests: XCTestCase {

    private func port(_ name: String, _ address: Int, usb3: Bool = false, device: String? = nil) -> DetectedPort {
        DetectedPort(name: name, address: address,
                     className: usb3 ? "AppleUSB30XHCIPort" : "AppleUSB20XHCIPort",
                     deviceName: device, deviceSpeed: device == nil ? nil : (usb3 ? .superSpeed : .high))
    }

    /// Due controller con lo stesso nome ACPI ("XHC"): il secondo riceve il suffisso "XHC_2".
    private func duplicateScan(withPaths: Bool) -> [DetectedController] {
        [
            DetectedController(acpiName: "XHC", className: "AppleUSBXHCIPCI", vendorID: 0x8086, deviceID: 0xA36D,
                               ports: [port("HS01", 1, device: "Mouse")], matchName: "XHC",
                               driverPath: withPaths ? "IOService:/AppleACPIPlatformExpert/PCI0@0/AppleACPIPCI/XHC@14/XHC@14000000" : nil),
            DetectedController(acpiName: "XHC_2", className: "AppleUSBXHCIPCI", vendorID: 0x1B21, deviceID: 0x2142,
                               ports: [port("SS01", 3, usb3: true, device: "Disco")], matchName: "XHC",
                               driverPath: withPaths ? "IOService:/AppleACPIPlatformExpert/PCI0@0/AppleACPIPCI/RP05@1C,4/XHC@0/XHC@00000000" : nil)
        ]
    }

    func testDuplicateACPINamesUseRealNameAndPathMatch() throws {
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: duplicateScan(withPaths: true), into: &p, previouslyOccupied: [:])
        XCTAssertFalse(Validator.hasBlockingErrors(p))

        let pers = try XCTUnwrap(KextGenerator.infoDictionary(for: p)["IOKitPersonalities"] as? [String: [String: Any]])
        let second = try XCTUnwrap(pers["XHC_2-iMac19,1"])
        XCTAssertEqual(second["IONameMatch"] as? String, "XHC", "IONameMatch deve usare il nome ACPI reale")
        XCTAssertEqual(second["IOPathMatch"] as? String, p.controllers[1].driverPath)
        XCTAssertNotNil(pers["XHC-iMac19,1"]?["IOPathMatch"])
    }

    func testDuplicateACPINamesWithoutPathAreBlocked() {
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: duplicateScan(withPaths: false), into: &p, previouslyOccupied: [:])
        XCTAssertTrue(Validator.hasBlockingErrors(p))
    }

    func testSingleControllerHasNoPathMatch() throws {
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: DemoData.controllers(), into: &p, previouslyOccupied: [:])
        let pers = try XCTUnwrap(KextGenerator.infoDictionary(for: p)["IOKitPersonalities"] as? [String: [String: Any]])
        XCTAssertNil(pers["XHC-iMac19,1"]?["IOPathMatch"])
        XCTAssertEqual(pers["XHC-iMac19,1"]?["IONameMatch"] as? String, "XHC")
    }

    func testIncludedPortsMissingFromCurrentScanAreReported() {
        var p = MappingProject(smbiosModel: "iMac19,1")
        var scan = DemoData.controllers()
        scan[0].ports[0].deviceName = "Chiavetta"
        scan[0].ports[0].deviceSpeed = .high
        MappingEngine.merge(scan: scan, into: &p, previouslyOccupied: [:])

        let allHere = Set(scan.flatMap { c in c.ports.map { "\(c.acpiName)/\($0.name)" } })
        XCTAssertFalse(Validator.validate(p, presentPortIDs: allHere).contains { $0.portID == "XHC/HS01" && $0.severity == .warning && $0.message.contains("scansione") })

        let issues = Validator.validate(p, presentPortIDs: allHere.subtracting(["XHC/HS01"]))
        XCTAssertTrue(issues.contains { $0.portID == "XHC/HS01" && $0.severity == .warning })
    }

    func testFormatOneProjectsAreMigratedAndTestsReset() throws {
        var p = MappingProject(smbiosModel: "iMac19,1")
        var scan = DemoData.controllers()
        scan[0].ports[0].deviceName = "Chiavetta"
        scan[0].ports[0].deviceSpeed = .superSpeed      // velocità che il formato 1 poteva aver registrato male
        MappingEngine.merge(scan: scan, into: &p, previouslyOccupied: [:])
        MappingEngine.setConnector(.usb3TypeA, for: "XHC/HS01", in: &p)
        p.formatVersion = 1

        let result = try ProjectStore.decodeMigrating(ProjectStore.encode(p))
        XCTAssertTrue(result.migrated)
        XCTAssertEqual(result.project.formatVersion, MappingProject.currentFormatVersion)
        XCTAssertTrue(result.project.controllers.flatMap(\.ports).allSatisfy { $0.seenSpeeds.isEmpty })
        XCTAssertEqual(result.project.port(withID: "XHC/HS01")?.connector, .usb3TypeA, "le scelte dell'utente restano")

        var current = p
        current.formatVersion = MappingProject.currentFormatVersion
        XCTAssertFalse(try ProjectStore.decodeMigrating(ProjectStore.encode(current)).migrated)
    }

    func testOldProjectsWithoutNewFieldsStillDecode() throws {
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: DemoData.controllers(), into: &p, previouslyOccupied: [:])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: ProjectStore.encode(p)) as? [String: Any])
        var controllers = try XCTUnwrap(json["controllers"] as? [[String: Any]])
        for i in controllers.indices { controllers[i]["matchName"] = nil; controllers[i]["driverPath"] = nil }
        json["controllers"] = controllers
        let decoded = try ProjectStore.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.controllers[0].matchName)
        XCTAssertEqual(decoded.controllers[0].nameForMatching, "XHC")
    }
}
