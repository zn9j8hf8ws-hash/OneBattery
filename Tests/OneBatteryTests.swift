import Foundation
import CryptoKit
import XCTest
@testable import OneBattery

final class OneBatteryTests: XCTestCase {
    func testHIDRulesRequireExactProductAndReportSizes() {
        XCTAssertNotNil(HIDRuleRegistry.rule(HIDMatchContext(
            vendorID: 0x3837, productID: 0x3033, usagePage: 1, usage: 0,
            inputBytes: 64, outputBytes: 64, productName: "MCHOSE K99 V3 2.4G")))
        XCTAssertNil(HIDRuleRegistry.rule(HIDMatchContext(
            vendorID: 0x3837, productID: 0x3033, usagePage: 1, usage: 0,
            inputBytes: 64, outputBytes: 64, productName: "Unknown keyboard")))
        XCTAssertNil(HIDRuleRegistry.rule(HIDMatchContext(
            vendorID: 0x3554, productID: 0xF503, usagePage: 0xFF05, usage: 0,
            inputBytes: 8, outputBytes: 17, productName: "VGN Mouse")))
    }

    func testDuplicateProtocolDeviceIDsAreRejected() {
        let device = BuiltInProtocolDefinitions.vgnF1
        let pack = ProtocolPack(
            schema: 2, version: 2, generatedFrom: "test",
            devices: [device, device], disabled: [])

        XCTAssertThrowsError(try ProtocolPackValidation.validate(pack))
    }

    func testSharedExactMatchIsRejectedAsAmbiguous() {
        let first = BuiltInProtocolDefinitions.vgnF1
        let second = ProtocolDeviceDefinition(
            id: "vgn-conflict",
            adapter: .compx17,
            name: "VGN conflict",
            kind: .mouse,
            verificationLevel: .C,
            match: first.match,
            evidenceReference: "test conflict")
        let pack = ProtocolPack(
            schema: 2, version: 2, generatedFrom: "test",
            devices: [first, second], disabled: [])

        XCTAssertThrowsError(try ProtocolPackValidation.validate(pack))
    }

    func testRegistryRejectsAmbiguousPackAtRuntime() {
        let original = HIDRuleRegistry.currentPack
        let source = HIDRuleRegistry.currentSource
        let first = BuiltInProtocolDefinitions.vgnF1
        let second = ProtocolDeviceDefinition(
            id: "vgn-runtime-conflict",
            adapter: .compx17,
            name: "VGN runtime conflict",
            kind: .mouse,
            verificationLevel: .C,
            match: first.match,
            evidenceReference: "test conflict")
        HIDRuleRegistry.install(
            pack: ProtocolPack(
                schema: 2, version: 2, generatedFrom: "test",
                devices: [first, second], disabled: []),
            source: "test")
        let context = HIDMatchContext(
            vendorID: 0x3554, productID: 0xF503, usagePage: 0xFF05, usage: 0,
            inputBytes: 17, outputBytes: 17, productName: "VGN Mouse")

        XCTAssertEqual(HIDRuleRegistry.rules(context).count, 2)
        XCTAssertNil(HIDRuleRegistry.rule(context))
        HIDRuleRegistry.install(pack: original, source: source)
    }

    func testInterfaceAndExactProductMatch() {
        let match = ProtocolDeviceMatch(
            vendorId: "3837",
            productId: "3033",
            usagePage: "0001",
            usage: "0000",
            inputBytes: 64,
            outputBytes: 64,
            productNameContains: "K99",
            productNameEquals: "MCHOSE K99 V3 2.4G",
            interfaceNumber: 1,
            locationID: 0x1234)
        let context = HIDMatchContext(
            vendorID: 0x3837, productID: 0x3033, usagePage: 1, usage: 0,
            inputBytes: 64, outputBytes: 64,
            productName: "MCHOSE K99 V3 2.4G",
            interfaceNumber: 1, locationID: 0x1234)

        XCTAssertTrue(match.matches(context))
        XCTAssertFalse(match.matches(HIDMatchContext(
            vendorID: 0x3837, productID: 0x3033, usagePage: 1, usage: 0,
            inputBytes: 64, outputBytes: 64,
            productName: "MCHOSE K99 V3 2.4G",
            interfaceNumber: 2, locationID: 0x1234)))
    }

    func testRemotePackCannotPromoteVerificationLevel() {
        let previous = ProtocolPack(
            schema: 2, version: 2, generatedFrom: "test",
            devices: [BuiltInProtocolDefinitions.aulaV9Pro], disabled: [])
        let promoted = ProtocolDeviceDefinition(
            id: BuiltInProtocolDefinitions.aulaV9Pro.id,
            adapter: BuiltInProtocolDefinitions.aulaV9Pro.adapter,
            name: BuiltInProtocolDefinitions.aulaV9Pro.name,
            kind: BuiltInProtocolDefinitions.aulaV9Pro.kind,
            verificationLevel: .A,
            match: BuiltInProtocolDefinitions.aulaV9Pro.match,
            evidenceReference: "unverified promotion")
        let candidate = ProtocolPack(
            schema: 2, version: 3, generatedFrom: "test",
            devices: [promoted], disabled: [])

        XCTAssertThrowsError(try ProtocolPackUpgradePolicy.validate(
            previous: previous, candidate: candidate))
    }

    func testReadingsWithSameMergeKeyBecomeOneLogicalDevice() {
        let receiver = DeviceReading(
            id: "receiver", name: "Mouse", level: 80, charging: false,
            detail: "receiver", ok: true, kind: .mouse,
            transport: "2.4G", state: .live,
            observedAt: Date(timeIntervalSince1970: 10),
            mergeKey: "mouse-logical")
        let cable = DeviceReading(
            id: "cable", name: "Mouse", level: 82, charging: true,
            detail: "cable", ok: true, kind: .mouse,
            transport: "USB", state: .live,
            observedAt: Date(timeIntervalSince1970: 20),
            mergeKey: "mouse-logical")

        let merged = DeviceReadingMerger.merge([receiver, cable])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].id, "mouse-logical")
        XCTAssertEqual(merged[0].level, 82)
        XCTAssertEqual(merged[0].charging, true)
        XCTAssertEqual(merged[0].transport, "2.4G + USB")
    }

    func testDisabledProtocolDeviceIsNotMatched() throws {
        let original = HIDRuleRegistry.currentPack
        let originalSource = HIDRuleRegistry.currentSource
        let pack = ProtocolPack(
            schema: 2, version: 2, generatedFrom: "test",
            devices: [BuiltInProtocolDefinitions.vgnF1],
            disabled: [BuiltInProtocolDefinitions.vgnF1.id])
        try ProtocolPackValidation.validate(pack)
        HIDRuleRegistry.install(pack: pack, source: "测试")

        XCTAssertNil(HIDRuleRegistry.rule(HIDMatchContext(
            vendorID: 0x3554, productID: 0xF503, usagePage: 0xFF05, usage: 0,
            inputBytes: 17, outputBytes: 17, productName: "VGN Mouse")))

        HIDRuleRegistry.install(pack: original, source: originalSource)
    }

    func testRemotePackCarriesDeclarativeFamilies() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/declarative-families/aula_keyboard_ff60.json")
        let raw = try DeclarativeFamilyValidator.decode(
            data: Data(contentsOf: url))
        let pack = ProtocolPack(
            schema: 3, version: 3, generatedFrom: "test",
            devices: [BuiltInProtocolDefinitions.vgnF1], disabled: [],
            families: [raw])

        try ProtocolPackValidation.validate(pack)
        XCTAssertEqual(pack.families?.count, 1)
        XCTAssertEqual(
            try DeclarativeFamilyValidator.inspect(raw).id,
            "aula_keyboard_ff60")
    }

    func testRemotePackRejectsPromotedDeclarativeFamily() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/declarative-families/aula_keyboard_ff60.json")
        var object = try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as! [String: Any]
        object["verificationLevel"] = "A"
        let data = try JSONSerialization.data(withJSONObject: object)
        let raw = try DeclarativeFamilyValidator.decode(data: data)
        let pack = ProtocolPack(
            schema: 3, version: 3, generatedFrom: "test",
            devices: [BuiltInProtocolDefinitions.vgnF1], disabled: [],
            families: [raw])

        XCTAssertThrowsError(try ProtocolPackValidation.validate(pack))
    }

    func testInstallingPackWithFamiliesReloadsDeclarativeRegistry() throws {
        let original = HIDRuleRegistry.currentPack
        let source = HIDRuleRegistry.currentSource
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/declarative-families/aula_keyboard_ff60.json")
        let raw = try DeclarativeFamilyValidator.decode(
            data: Data(contentsOf: url))
        let pack = ProtocolPack(
            schema: 3, version: 3, generatedFrom: "test",
            devices: [BuiltInProtocolDefinitions.vgnF1], disabled: [],
            families: [raw])

        HIDRuleRegistry.install(pack: pack, source: "测试")
        XCTAssertEqual(DeclarativeFamilyRegistry.shared.familyCount, 1)
        HIDRuleRegistry.install(pack: original, source: source)
    }

    func testEd25519ProtocolPackSignature() throws {
        let key = Curve25519.Signing.PrivateKey()
        let data = Data("device-pack".utf8)
        let signature = try key.signature(for: data)

        XCTAssertTrue(DevicePackUpdater.verifySignature(
            signature, data: data,
            publicKey: key.publicKey.rawRepresentation))
        XCTAssertFalse(DevicePackUpdater.verifySignature(
            signature, data: Data("changed".utf8),
            publicKey: key.publicKey.rawRepresentation))
    }

    func testBuiltInPackContainsMultipleProtocolAdapters() throws {
        let pack = HIDRuleRegistry.currentPack

        XCTAssertEqual(pack.devices.count, 18)
        XCTAssertEqual(Set(pack.devices.map(\.adapter)).count, 12)
    }

    func testDeclarativeFamilyProtocolsAreLoaded() {
        XCTAssertGreaterThanOrEqual(
            DeclarativeFamilyRegistry.shared.deviceCount, 100)
    }

    func testDeclarativeFamilyMatchesAndParsesXiberiaT10() throws {
        let context = HIDMatchContext(
            vendorID: 0x36F9,
            productID: 0xF001,
            usagePage: 0xFF90,
            usage: 0x0001,
            inputBytes: 64,
            outputBytes: 64,
            productName: "XIBERIA T10 Wireless")
        let rules = HIDRuleRegistry.rules(context)
        XCTAssertEqual(rules.count, 1)
        let rule = try XCTUnwrap(rules.first)

        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                if payload.starts(with: [0x55, 0x65, 0x00]) {
                    return nil
                }
                guard payload.starts(with: [0x55, 0x10, 0x01]) else {
                    return nil
                }
                var frame = [UInt8](repeating: 0, count: 64)
                frame[0] = 0x55
                frame[1] = 0x10
                frame[2] = 0x01
                frame[4] = 0x01
                frame[7] = 77
                return frame
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 77)
        XCTAssertEqual(reading.kind, .headphone)
    }

    func testDeclarativeFamilyParsesVgnKeyboard() throws {
        let context = HIDMatchContext(
            vendorID: 0x320F,
            productID: 0x5088,
            usagePage: 0xFF1C,
            usage: 0x0092,
            inputBytes: 64,
            outputBytes: 64,
            productName: "2.4G Wireless Keyboard")
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.starts(with: [0x04, 0x00, 0x00, 0x1A, 0x06]) else {
                    return nil
                }
                var frame = [UInt8](repeating: 0, count: 64)
                frame[0] = 0x04
                frame[3] = 0x1A
                frame[4] = 0x06
                frame[8] = 88
                return frame
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 88)
        XCTAssertEqual(reading.kind, .keyboard)
    }

    func testDeclarativeFamilyParsesCherryCharging() throws {
        let context = HIDMatchContext(
            vendorID: 0x046A,
            productID: 0x01E0,
            usagePage: 0xFF1C,
            usage: 0x0092,
            inputBytes: 64,
            outputBytes: 64,
            productName: "MX 2.0S Pro Dongle",
            interfaceNumber: 1)
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.starts(with: [0x04, 0x20, 0x00, 0x1A, 0x06]) else {
                    return nil
                }
                var frame = [UInt8](repeating: 0, count: 64)
                frame.replaceSubrange(0..<6, with: [0x04, 0x20, 0x00, 0x1A, 0x06, 0x00])
                frame[7] = 0
                frame[8] = 64
                frame[9] = 1
                return frame
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 64)
        XCTAssertEqual(reading.charging, true)
    }

    func testDeclarativeFamilyParsesAulaUnnumberedReport() throws {
        let context = HIDMatchContext(
            vendorID: 0x0C45,
            productID: 0xFEFE,
            usagePage: 0xFF60,
            usage: 0x0061,
            inputBytes: 33,
            outputBytes: 33,
            productName: "AULA F87ProV2D Dongle",
            interfaceNumber: 3)
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.starts(with: [0x00, 0xAA, 0x10, 0x18, 0x00]) else {
                    return nil
                }
                var frame = [UInt8](repeating: 0, count: 32)
                frame[0] = 0x55
                frame[1] = 0x10
                frame[2] = 0x18
                frame[3] = 0x00
                frame[25] = 55
                return frame
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 55)
        XCTAssertEqual(reading.kind, .keyboard)
    }

    func testHyperXCloudIIBatteryAndCharging() throws {
        let context = HIDMatchContext(
            vendorID: 0x03F0,
            productID: 0x0696,
            usagePage: 0xFF90,
            usage: 0x0303,
            inputBytes: 20,
            outputBytes: 52,
            productName: "HyperX Cloud II Wireless")
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.starts(with: [0x06, 0xFF, 0xBB]) else {
                    return nil
                }
                if payload[3] == 0x02 {
                    var frame = [UInt8](repeating: 0, count: 20)
                    frame.replaceSubrange(
                        0..<4, with: [0x06, 0xFF, 0xBB, 0x02])
                    frame[7] = 72
                    return frame
                }
                if payload[3] == 0x03 {
                    var frame = [UInt8](repeating: 0, count: 20)
                    frame.replaceSubrange(
                        0..<4, with: [0x06, 0xFF, 0xBB, 0x03])
                    frame[4] = 1
                    return frame
                }
                return nil
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 72)
        XCTAssertEqual(reading.charging, true)
        XCTAssertEqual(reading.kind, .headphone)
    }

    func testHyperXCloudIIIBatteryAndCharging() throws {
        let context = HIDMatchContext(
            vendorID: 0x03F0,
            productID: 0x05B7,
            usagePage: 0xFF13,
            usage: 0x0001,
            inputBytes: 64,
            outputBytes: 62,
            productName: "HyperX Cloud III Wireless")
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.starts(with: [0x66]) else { return nil }
                var frame = [UInt8](repeating: 0, count: 64)
                frame[0] = 0x66
                if payload[1] == 0x89 {
                    frame[1] = 0x89
                    frame[3] = 1
                    frame[4] = 55
                    return frame
                }
                if payload[1] == 0x8A {
                    frame[1] = 0x8A
                    frame[2] = 2
                    return frame
                }
                return nil
            })

        let reading = rule.read(io: io)
        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 55)
        XCTAssertEqual(reading.charging, true)
        XCTAssertEqual(reading.kind, .headphone)
    }

    func testLogitechHIDPPReadsMultipleSlot() throws {
        let context = HIDMatchContext(
            vendorID: 0x046D,
            productID: 0xC52B,
            usagePage: 0xFF00,
            usage: 0x0002,
            inputBytes: 20,
            outputBytes: 20,
            productName: "USB Receiver")
        let rule = try XCTUnwrap(HIDRuleRegistry.rules(context).first)
        let io = HIDDeviceIO(
            exchange: { _, _, _ in nil },
            transferFrame: { payload, _, _, _ in
                guard payload.count == 20,
                      payload[0] == 0x11 else { return nil }
                let slot = payload[1]
                guard slot == 1 else { return nil }
                let featureIndex = payload[2]
                var frame = [UInt8](repeating: 0, count: 20)
                frame[0] = 0x11
                frame[1] = slot
                frame[2] = featureIndex
                frame[3] = payload[3]
                if featureIndex == 0,
                   payload[4] == 0x10,
                   payload[5] == 0x04 {
                    frame[4] = 7
                    return frame
                }
                if featureIndex == 7, payload[3] >> 4 == 1 {
                    frame[4] = 80
                    frame[5] = 4
                    frame[6] = 4
                    return frame
                }
                return nil
            },
            deviceKey: "hid-046dc52b-test")

        let readings = rule.readAll(io: io)
        XCTAssertEqual(readings.count, 1)
        XCTAssertEqual(readings[0].id, "hid-046dc52b-test-slot-01")
        XCTAssertEqual(readings[0].level, 80)
        XCTAssertEqual(readings[0].charging, true)
    }

    func testDeviceReadingCacheRoundTrip() throws {
        let reading = DeviceReading(
            id: "test-device",
            name: "Test",
            level: 85,
            charging: false,
            detail: "test reading",
            ok: true,
            kind: .mouse,
            transport: "2.4G/USB",
            source: .hid,
            state: .live,
            observedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(
            DeviceReading.self,
            from: encoder.encode(reading))

        XCTAssertEqual(decoded.id, reading.id)
        XCTAssertEqual(decoded.level, 85)
        XCTAssertEqual(decoded.observedAt, reading.observedAt)
    }

    func testQuietHoursAcrossMidnight() {
        let calendar = Calendar(identifier: .gregorian)
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let startOfDay = calendar.startOfDay(for: day)
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: hour * 60 + minute, to: startOfDay)!
        }

        XCTAssertFalse(QuietHoursRule.isActive(
            now: at(19, 59), startMinute: 20 * 60, endMinute: 9 * 60,
            calendar: calendar))
        XCTAssertTrue(QuietHoursRule.isActive(
            now: at(20), startMinute: 20 * 60, endMinute: 9 * 60,
            calendar: calendar))
        XCTAssertTrue(QuietHoursRule.isActive(
            now: at(8, 59), startMinute: 20 * 60, endMinute: 9 * 60,
            calendar: calendar))
        XCTAssertFalse(QuietHoursRule.isActive(
            now: at(9), startMinute: 20 * 60, endMinute: 9 * 60,
            calendar: calendar))
    }

    func testWidgetSnapshotRoundTrip() throws {
        let snapshot = WidgetSnapshot(
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            devices: [
                WidgetDevice(
                    id: "hid-3554f503-1234",
                    name: "VGN F1",
                    kind: "mouse",
                    transport: "2.4G/USB",
                    level: 50,
                    charging: false,
                    state: "live",
                    observedAt: Date(timeIntervalSince1970: 1_700_000_000))
            ])

        let data = try XCTUnwrap(WidgetSnapshotIO.encode(snapshot))
        let decoded = try XCTUnwrap(WidgetSnapshotIO.decode(data))

        XCTAssertEqual(decoded.devices.first?.id, "hid-3554f503-1234")
        XCTAssertEqual(decoded.devices.first?.level, 50)
        XCTAssertEqual(decoded.devices.first?.state, "live")
    }

    func testLegacyWidgetSnapshotDecodes() throws {
        let data = Data("""
        {
          "updatedAt": "2026-11-19T10:00:00Z",
          "devices": [{
            "name": "VGN F1",
            "kind": "mouse",
            "transport": "2.4G/USB",
            "level": 50,
            "charging": false
          }]
        }
        """.utf8)
        let snapshot = try XCTUnwrap(WidgetSnapshotIO.decode(data))

        XCTAssertEqual(snapshot.devices.first?.id, "mouse-vgn f1")
        XCTAssertEqual(snapshot.devices.first?.state, "stale")
        XCTAssertEqual(snapshot.devices.first?.level, 50)
    }

    func testDiagnosticIdentifiersAreRedacted() {
        let value = DiagnosticExporter.redacted("08:12:87:ED:4C:DB")

        XCTAssertTrue(value.hasPrefix("redacted-"))
        XCTAssertFalse(value.contains("08:12:87"))
        XCTAssertEqual(value, DiagnosticExporter.redacted("08:12:87:ED:4C:DB"))
    }

    func testBluetoothParserDropsInvalidCapacity() {
        let xml = accessoryXML(name: "Invalid", capacity: 120, charging: false)
            + accessoryXML(name: "Valid", capacity: 55, charging: true)
        let accessories = PmsetAccessoryReader.parse(xml)

        XCTAssertEqual(accessories.count, 1)
        XCTAssertEqual(accessories.first?.name, "Valid")
        XCTAssertEqual(accessories.first?.level, 55)
        XCTAssertEqual(accessories.first?.charging, true)
    }

    private func accessoryXML(name: String, capacity: Int, charging: Bool) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
          <key>Type</key><string>Mouse</string>
          <key>Name</key><string>\(name)</string>
          <key>Current Capacity</key><integer>\(capacity)</integer>
          <key>Accessory Identifier</key><string>id-\(name)</string>
          <key>Accessory Category</key><string>Mouse</string>
          <key>Is Charging</key><\(charging ? "true" : "false")/>
        </dict>
        </plist>
        """
    }
}
