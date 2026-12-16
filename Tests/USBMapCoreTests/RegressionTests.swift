import XCTest
@testable import USBMapCore

final class RegressionTests: XCTestCase {
    private func sample() -> MappingProject {
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: DemoData.controllers(), into: &p, previouslyOccupied: [:])
        return p
    }

    func testRegistrySpeedCodes() {
        let expected: [USBSpeed?] = [nil, .full, .low, .high, .superSpeed, .superSpeedPlus, .superSpeedPlus2x2, nil]
        XCTAssertEqual((0...7).map { USBSpeed.fromRegistry(deviceSpeed: nil, usbSpeed: $0) }, expected)
        XCTAssertEqual(USBSpeed.fromRegistry(deviceSpeed: 2, usbSpeed: 3), .high)
        XCTAssertEqual(USBSpeed.fromRegistry(deviceSpeed: 3, usbSpeed: nil), .superSpeed)
    }

    func testRapidReplacementAndManualExclusion() {
        var p = sample()
        MappingEngine.setConnector(nil, for: "XHC/HS14", in: &p)
        let result = MappingEngine.merge(scan: DemoData.controllers(), into: &p,
                                         previouslyOccupied: ["XHC/HS14": "Mouse"])
        XCTAssertEqual(result.events.map { $0.kind }, [.disconnected, .connected])
        XCTAssertNil(p.port(withID: "XHC/HS14")?.connector)
        XCTAssertTrue(MappingEngine.merge(scan: DemoData.controllers(), into: &p,
                                          previouslyOccupied: result.occupied).events.isEmpty)
    }

    func testInvalidPairDoesNotBreakExistingPair() {
        var p = sample()
        MappingEngine.link("XHC/HS01", with: "XHC/SS01", in: &p)
        let before = p.controllers
        for other in ["XHC2/SS01", "XHC/HS02", "XHC/HS01", "missing"] {
            MappingEngine.link("XHC/HS01", with: other, in: &p)
            XCTAssertEqual(p.controllers, before)
        }
    }

    func testCorruptProjects() throws {
        var p = sample()
        p.formatVersion += 1
        XCTAssertThrowsError(try ProjectStore.decode(ProjectStore.encode(p)))
        p = sample()
        p.controllers.append(p.controllers[0])
        XCTAssertThrowsError(try ProjectStore.decode(ProjectStore.encode(p)))
        p = sample()
        p.controllers[0].ports[0].companionID = "XHC/SS01"
        XCTAssertThrowsError(try ProjectStore.decode(ProjectStore.encode(p)))
    }

    func testAddressValidationAndInactiveController() {
        var p = sample()
        p.controllers[1].hasNativeDriver = false
        XCTAssertFalse(Validator.hasBlockingErrors(p))
        MappingEngine.setConnector(.usb3TypeA, for: "XHC/HS01", in: &p)
        for address in [0, -1, 14, Int.max] {
            p.updatePort("XHC/HS01") { $0.address = address }
            XCTAssertTrue(Validator.hasBlockingErrors(p))
        }
    }

    func testExportAndReplacement() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        var p = sample()
        let url = try KextGenerator.writeKext(for: p, to: dir)
        let file = url.appendingPathComponent("Contents/Info.plist")
        let original = try Data(contentsOf: file)
        XCTAssertThrowsError(try KextGenerator.writeKext(for: p, to: dir))
        p.smbiosModel = " "
        XCTAssertThrowsError(try KextGenerator.writeKext(for: p, to: dir, overwrite: true))
        XCTAssertEqual(try Data(contentsOf: file), original)
        p.smbiosModel = "MacPro7,1"
        try KextGenerator.writeKext(for: p, to: dir, overwrite: true)
        XCTAssertEqual(try Data(contentsOf: file), try KextGenerator.infoPlistData(for: p))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), ["USBMap.kext"])
    }

    func testBundleNames() {
        var p = sample()
        for name in ["", " ", "a/b", "invalido&", "X\n", String(repeating: "A", count: 251)] {
            p.bundleName = name
            XCTAssertTrue(Validator.hasBlockingErrors(p))
        }
    }

    func testUTBMatching() throws {
        var p = sample()
        p.kextFlavor = .utbMap
        p.matchModel = false
        let info = KextGenerator.infoDictionary(for: p)
        let entries = try XCTUnwrap(info["IOKitPersonalities"] as? [String: [String: Any]])
        XCTAssertEqual(entries["XHC"]?["IOPCIPrimaryMatch"] as? String, p.controllers[0].pciPrimaryMatch)
        XCTAssertNil(entries["XHC"]?["model"])
        p.controllers[0].vendorID = nil
        XCTAssertTrue(Validator.hasBlockingErrors(p))
    }
}
