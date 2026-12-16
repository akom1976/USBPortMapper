import XCTest
@testable import USBMapCore

final class USBMapCoreTests: XCTestCase {

    func testPortDataIsLittleEndian() {
        XCTAssertEqual(KextGenerator.portData(1), Data([0x01, 0x00, 0x00, 0x00]))
        XCTAssertEqual(KextGenerator.portData(0x1A), Data([0x1A, 0x00, 0x00, 0x00]))
    }

    func testMergeAutoIncludesPortsWithDevices() {
        var project = MappingProject(smbiosModel: "iMac19,1")
        var scan = DemoData.controllers()
        scan[0].ports[0].deviceName = "Chiavetta USB 3"
        scan[0].ports[0].deviceSpeed = .high
        let r = MappingEngine.merge(scan: scan, into: &project, previouslyOccupied: [:])
        XCTAssertTrue(project.port(withID: "XHC/HS01")!.isIncluded)
        XCTAssertFalse(project.port(withID: "XHC/HS02")!.isIncluded)
        XCTAssertEqual(project.port(withID: "XHC/HS14")!.connector, .internal) // Bluetooth
        XCTAssertTrue(r.events.contains { $0.portID == "XHC/HS01" && $0.kind == .connected })

        // Seconda scansione senza dispositivo → evento di scollegamento.
        let r2 = MappingEngine.merge(scan: DemoData.controllers(), into: &project, previouslyOccupied: r.occupied)
        XCTAssertTrue(r2.events.contains { $0.portID == "XHC/HS01" && $0.kind == .disconnected })
    }

    func testLimitAndSuggestions() {
        var project = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: DemoData.controllers(), into: &project, previouslyOccupied: [:])
        for p in project.controllers[0].ports { MappingEngine.setConnector(.usb3TypeA, for: p.id, in: &project) }
        let xhc = project.controllers[0]
        XCTAssertEqual(xhc.activeEndpointCount, 25)
        XCTAssertTrue(xhc.isOverLimit)
        XCTAssertFalse(MappingEngine.limitSuggestions(for: xhc).isEmpty)
        XCTAssertTrue(Validator.hasBlockingErrors(project))
    }

    func testCompanionSuggestionAndLink() {
        var project = MappingProject()
        MappingEngine.merge(scan: DemoData.controllers(), into: &project, previouslyOccupied: [:])
        let xhc = project.controllers[0]
        let hs3 = xhc.ports.first { $0.name == "HS03" }!
        XCTAssertEqual(MappingEngine.suggestedCompanion(for: hs3, in: xhc)?.name, "SS03")

        MappingEngine.setConnector(.typeCSwitch, for: "XHC/SS03", in: &project)
        MappingEngine.link("XHC/SS03", with: "XHC/HS03", in: &project)
        XCTAssertEqual(project.port(withID: "XHC/HS03")!.companionID, "XHC/SS03")
        XCTAssertEqual(project.port(withID: "XHC/HS03")!.connector, .typeCSwitch)
    }

    func testInfoPlistStructure() throws {
        var project = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: DemoData.controllers(), into: &project, previouslyOccupied: [:])
        MappingEngine.setConnector(.usb3TypeA, for: "XHC/SS01", in: &project)
        MappingEngine.setConnector(.usb3TypeA, for: "XHC/HS01", in: &project)

        let data = try KextGenerator.infoPlistData(for: project)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let pers = try XCTUnwrap(plist["IOKitPersonalities"] as? [String: Any])
        let xhc = try XCTUnwrap(pers["XHC-iMac19,1"] as? [String: Any])
        XCTAssertEqual(xhc["model"] as? String, "iMac19,1")
        let merge = try XCTUnwrap(xhc["IOProviderMergeProperties"] as? [String: Any])
        let ports = try XCTUnwrap(merge["ports"] as? [String: Any])
        XCTAssertEqual(Set(ports.keys), ["HS01", "HS14", "SS01"])
        XCTAssertEqual(merge["port-count"] as? Data, KextGenerator.portData(17)) // SS01 = indirizzo 17
        XCTAssertNil(pers["XHC2-iMac19,1"], "controller senza porte incluse non deve generare personality")
    }

    func testProjectRoundTrip() throws {
        var project = MappingProject(smbiosModel: "MacPro7,1", kextFlavor: .utbMap)
        MappingEngine.merge(scan: DemoData.controllers(), into: &project, previouslyOccupied: [:])
        let decoded = try ProjectStore.decode(ProjectStore.encode(project))
        XCTAssertEqual(decoded.controllers, project.controllers)
        XCTAssertEqual(decoded.kextFlavor, .utbMap)
    }

    func testLocalizationFallsBackToItalianAndFormats() {
        XCTAssertEqual(L("Porta"), "Porta")   // nessun bundle → chiave italiana
        XCTAssertEqual(L("%@ esiste già", "USBMap.kext"), "USBMap.kext esiste già")
        XCTAssertEqual(Loc.supportedLanguages.count, 9)
    }
}
