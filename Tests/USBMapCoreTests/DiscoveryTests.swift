import XCTest
@testable import USBMapCore

final class DiscoveryTests: XCTestCase {
    private func fixture() -> DetectedController {
        var c = DemoData.controllers()[0]
        c.ports = c.ports.filter { [1,9,10,11,13].contains($0.address) || $0.address >= 17 }
        c.declaredCount = 26
        for i in c.ports.indices where [1,10,11,13,18].contains(c.ports[i].address) {
            c.ports[i].deviceName = "Device"
        }
        return c
    }

    private func make(_ c: DetectedController, attempted: Set<Int> = [], pins: Set<Int> = []) throws -> MappingProject {
        try Discovery.dummy(scan: [c], model: "iMac19,1", target: c.acpiName,
                            through: 26, attempted: attempted, pinned: pins)
    }

    func testRealTopologyAndRotation() throws {
        let c = fixture()
        XCTAssertEqual(Discovery.maximum(c), 26)
        let missing = Discovery.candidates(c, through: 26)
        XCTAssertEqual(missing, [2,3,4,5,6,7,8,12,14,15,16])
        let first = try make(c)
        let ports = first.controllers[0].includedPorts
        XCTAssertEqual(ports.count, 15)
        XCTAssertTrue(ports.allSatisfy { $0.name.hasPrefix("UK") })
        XCTAssertTrue(Set([1,10,11,13,18]).isSubset(of: Set(ports.map(\.address))))
        var second = c
        second.ports = ports.map { p in
            DetectedPort(name: p.name, address: p.address, className: "AppleUSB20XHCIPort")
        }
        let attempted = Set(c.ports.map(\.address) + ports.map(\.address))
        let next = try make(second, attempted: attempted, pins: [1])
        XCTAssertEqual(next.controllers[0].ports.map(\.address), [1,16])
        XCTAssertThrowsError(try make(second, attempted: attempted.union([16])))
    }

    func testBoundsAndAmbiguities() throws {
        var c = fixture()
        XCTAssertThrowsError(try make(c, pins: Set(c.ports.map(\.address))))
        XCTAssertThrowsError(try make(c, pins: [99]))
        c.ports.append(c.ports[0])
        XCTAssertThrowsError(try make(c))
        c.hasNativeDriver = false
        XCTAssertThrowsError(try make(c))
        XCTAssertLessThanOrEqual(Discovery.candidates(c, through: .max).count, 255)
    }

    func testPreservesOtherControllerAndComments() throws {
        let scan = [fixture(), DemoData.controllers()[1]]
        let dummy = try Discovery.dummy(scan: scan, model: "iMac19,1", target: "XHC",
                                        through: 26, attempted: [], pinned: [])
        XCTAssertEqual(dummy.controllers[1].includedPorts.count, scan[1].ports.count)
        var saved = MappingProject()
        MappingEngine.merge(scan: scan, into: &saved, previouslyOccupied: [:])
        saved.updatePort("XHC/HS01") { $0.comment = "Keyboard" }
        var changed = scan
        changed[0].ports[0].name = "UK01"
        MappingEngine.merge(scan: Discovery.reconcile(changed, with: saved), into: &saved, previouslyOccupied: [:])
        XCTAssertNil(saved.port(withID: "XHC/UK01"))
        XCTAssertEqual(saved.port(withID: "XHC/HS01")?.comment, "Keyboard")
    }

    func testBootAndPlistMarker() throws {
        var c = fixture()
        let p = try make(c)
        let check = BootCheck(boot: "A", expected: p, temporary: true)
        let copy = try JSONDecoder().decode(BootCheck.self, from: JSONEncoder().encode(check))
        let data = try KextGenerator.infoPlistData(for: p, token: copy.token)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let personalities = try XCTUnwrap(plist["IOKitPersonalities"] as? [String: [String: Any]])
        let props = try XCTUnwrap(personalities.values.first?["IOProviderMergeProperties"] as? [String: Any])
        XCTAssertEqual(props["USBPortMapperName"] as? String, "USBMapDummy")
        XCTAssertEqual(props["USBPortMapperToken"] as? String, check.token)
        c.ports = [DetectedPort(name: "UK01", address: 1, className: "AppleUSB20XHCIPort")]
        XCTAssertFalse(copy.differences(scan: [c], model: p.smbiosModel, boot: "B").isEmpty)
        c.mapToken = check.token
        XCTAssertFalse(copy.differences(scan: [c], model: p.smbiosModel, boot: "A").isEmpty)
        XCTAssertTrue(copy.differences(scan: [c], model: p.smbiosModel, boot: "B").isEmpty)
    }

    func testMissingProtectedPortsBlockRound() throws {
        var c = fixture()
        let expected = try make(c)
        let check = BootCheck(boot: "A", expected: expected, temporary: true, live: [c])
        c.mapToken = check.token
        c.ports = [DetectedPort(name: "UK01", address: 1, className: "AppleUSB20XHCIPort")]
        XCTAssertEqual(check.differences(scan: [c], model: expected.smbiosModel, boot: "B").count, 4)
    }

    func testFinalMapUsesSnapshot() throws {
        var c = fixture()
        var p = MappingProject(smbiosModel: "iMac19,1")
        MappingEngine.merge(scan: [c], into: &p, previouslyOccupied: [:])
        let check = BootCheck(boot: "first", expected: p, temporary: false)
        c.mapToken = check.token
        c.ports.removeAll { $0.deviceName == nil }
        func errors() -> [String] { check.differences(scan: [c], model: "iMac19,1", boot: "next") }
        XCTAssertEqual(errors(), [])
        c.ports[0].acpiConnector = 255
        XCTAssertEqual(errors().count, 1)
        c.ports.removeFirst()
        XCTAssertEqual(errors().count, 1)
        c.ports.append(DetectedPort(name: "UK99", address: 99, className: "?"))
        XCTAssertEqual(errors().count, 2)
        c.pciPath = "changed"
        XCTAssertEqual(errors().count, 1)
    }

    func testConflictDetection() {
        let output = "  5 1 0 0 0 com.dhinakg.USBToolBox.kext (1.0)\n 6 1 0 0 0 org.rehabman.driver.USBInjectAll (1.0)"
        XCTAssertEqual(USBInventory.loaded(output), ["USBToolBox","USBInjectAll"])
        XCTAssertTrue(USBInventory(names: ["USBToolBox","UTBMap"]).conflicts.isEmpty)
        XCTAssertFalse(USBInventory(names: ["UTBMap","USBToolBox"]).conflicts.isEmpty)
        XCTAssertFalse(USBInventory(names: ["UTBDefault"]).conflicts.isEmpty)
        XCTAssertFalse(USBInventory(names: ["USBMap","USBInjectAll"]).conflicts.isEmpty)
    }

    func testConfigCopyAndReparse() throws {
        let add = ["Lilu", "USBToolBox", "USBInjectAll", "UTBDefault", "USBMapDummy"].map {
            ["Enabled": true, "BundlePath": $0 + ".kext"] as [String: Any]
        }
        let root: [String: Any] = ["Other": "preserve", "Kernel": ["Add": add, "Quirks": ["XhciPortLimit": true]]]
        let source = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        let config = try OpenCoreUSB(data: source)
        let dummy = try make(fixture())
        let prepared = try config.prepared(for: dummy)
        let clean = try OpenCoreUSB(data: prepared)
        XCTAssertEqual(clean.inventory.names, ["USBMapDummy"])
        XCTAssertTrue(clean.inventory.conflicts.isEmpty)
        XCTAssertTrue(config.inventory.portLimit)
        let parsed = try XCTUnwrap(PropertyListSerialization.propertyList(from: prepared, format: nil) as? [String: Any])
        XCTAssertEqual(parsed["Other"] as? String, "preserve")
        let kernel = try XCTUnwrap(parsed["Kernel"] as? [String: Any])
        let entries = try XCTUnwrap(kernel["Add"] as? [[String: Any]])
        XCTAssertEqual(entries[0]["Enabled"] as? Bool, true)
        XCTAssertEqual(entries.count, add.count)
        var utb = dummy
        utb.kextFlavor = .utbMap
        utb.bundleName = "UTBMap"
        XCTAssertThrowsError(try clean.prepared(for: utb))
        let result = try OpenCoreUSB(data: config.prepared(for: utb))
        XCTAssertEqual(result.inventory.names, ["USBToolBox","UTBMap"])
        XCTAssertThrowsError(try OpenCoreUSB(data: Data()))
    }
}
