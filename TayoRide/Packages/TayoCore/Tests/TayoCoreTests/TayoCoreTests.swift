import XCTest
import CoreLocation
@testable import TayoCore

final class HexTests: XCTestCase {

    func testRoundTrip() throws {
        let data = Data([0x00, 0x0F, 0xA5, 0xFF])
        let hex = Hex.encode(data)
        XCTAssertEqual(hex, "000fa5ff")
        XCTAssertEqual(Hex.decode(hex), data)
    }

    func testDecodeToleratesSeparators() {
        XCTAssertEqual(Hex.decode("AA:BB:CC"), Data([0xAA, 0xBB, 0xCC]))
        XCTAssertEqual(Hex.decode("0xAABB"), Data([0xAA, 0xBB]))
        XCTAssertNil(Hex.decode("ABC"))
        XCTAssertNil(Hex.decode("ZZ"))
    }
}

final class ProtocolTests: XCTestCase {

    func testHandshakeFrame() {
        XCTAssertEqual(
            BLEProtocol.handshake(pkeCode: "PKE1234567890"),
            "*BT,PKE1234567890,10,001,7#"
        )
    }

    func testCommandFrame() {
        let frame = BLEProtocol.command(pkeCode: "PKE1", mark: .lock, encryptedPayload: "AABB")
        XCTAssertEqual(frame, "*BT,PKE1,10,001,1,AABB#")
    }

    func testRecordFrame() {
        XCTAssertEqual(
            BLEProtocol.record(pkeCode: "PKE1", mark: "3", param: "123"),
            "*BT,PKE1,10,007,3,123#"
        )
    }

    func testParseRandomCode() {
        let response = BLEProtocol.parse("*AT,PKE1,10,008,1a2b3c4d#")
        XCTAssertEqual(response?.randomCode, "1a2b3c4d")
    }

    func testParseCommandAck() {
        let response = BLEProtocol.parse("junk*AT,PKE1,10,001,1,1#tail")
        XCTAssertEqual(response?.commandAck?.mark, "1")
        XCTAssertEqual(response?.commandAck?.success, true)
    }

    func testParsePackSizeAndCount() {
        XCTAssertEqual(BLEProtocol.parse("*AT,PKE1,10,011,512#")?.packSize, 512)
        XCTAssertEqual(BLEProtocol.parse("*AT,PKE1,10,012,24#")?.packCount, 24)
    }

    func testParseRejectsIncompleteFrame() {
        XCTAssertNil(BLEProtocol.parse("*AT,PKE1,10,008,1a2b3c4d"))
        XCTAssertNil(BLEProtocol.parse(""))
    }
}

final class CipherTests: XCTestCase {

    /// 由 tools/proto_ref.py 生成的固定向量，两端必须一致。
    /// PKE 码必须是 16 字符（十六进制后 16 字节），否则与原实现不对齐。
    func testSignatureVector() throws {
        let signature = try BLEPayloadCipher.signature(
            pkeCode: "PKE1234567890AB",
            mcuid: "a1b2c3d4e5f60718293a4b5c6d7e8f90",
            randomCode: "1a2b3c4d"
        )
        XCTAssertEqual(signature, "05ecb06d2ba643ba6231f70c6553ceff")
    }

    func testInvalidInputs() {
        XCTAssertThrowsError(try BLEPayloadCipher.signature(
            pkeCode: "PKE1", mcuid: "not-hex", randomCode: "1a2b3c4d"
        ))
        XCTAssertThrowsError(try BLEPayloadCipher.signature(
            pkeCode: "PKE1", mcuid: "a1b2", randomCode: "zz"
        ))
    }

    func testAESRoundTrip() throws {
        let key = Data("0123456789abcdef".utf8)
        let plain = Data("hello tayo".utf8)
        let encrypted = try AESECB.encrypt(plain, key: key)
        XCTAssertEqual(encrypted.count % 16, 0)
        let decrypted = try AESECB.decrypt(encrypted, key: key)
        XCTAssertEqual(decrypted.prefix(plain.count), plain)
    }
}

final class FuelTests: XCTestCase {

    private func record(day: Int, odometer: Double, liters: Double, full: Bool = true) -> FuelRecord {
        FuelRecord(
            date: Date(timeIntervalSince1970: TimeInterval(day) * 86400),
            tripOdometerKm: odometer,
            liters: liters,
            isFullTank: full
        )
    }

    func testNeedsTwoRecords() {
        let stats = FuelCalculator.stats(for: [record(day: 1, odometer: 1000, liters: 10)])
        XCTAssertNil(stats.averageConsumption)
        XCTAssertFalse(stats.hasEnoughData)
    }

    func testTotalCostAndPerRecordConsumption() {
        let records = [
            FuelRecord(
                date: Date(timeIntervalSince1970: 0),
                tripOdometerKm: 1000,
                liters: 10,
                pricePerLiter: 8,
                fuelGrade: "95#"
            ),
            FuelRecord(
                date: Date(timeIntervalSince1970: 86400),
                tripOdometerKm: 1500,
                liters: 12,
                pricePerLiter: 8,
                fuelGrade: "95#",
                costOverride: 100
            )
        ]
        let stats = FuelCalculator.stats(for: records)
        // 第一条 10 × 8 = 80；第二条用直接录入的 100。
        XCTAssertEqual(stats.totalCost, 180, accuracy: 0.0001)
        let consumption = FuelCalculator.consumption(for: records[1], previous: records[0])
        XCTAssertEqual(try XCTUnwrap(consumption), 2.4, accuracy: 0.0001)
    }

    func testAverageConsumption() {
        // 1000 -> 1500 km 用了 15L，1500 -> 2000 km 用了 12L
        let stats = FuelCalculator.stats(for: [
            record(day: 1, odometer: 1000, liters: 12),
            record(day: 2, odometer: 1500, liters: 15),
            record(day: 3, odometer: 2000, liters: 12)
        ])
        XCTAssertEqual(stats.totalDistanceKm, 1000, accuracy: 0.0001)
        XCTAssertEqual(stats.totalLiters, 27, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(stats.averageConsumption), 2.7, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(stats.lastSegmentConsumption), 2.4, accuracy: 0.0001)
    }

    func testIgnoresNonMonotonicRecords() {
        let stats = FuelCalculator.stats(for: [
            record(day: 1, odometer: 2000, liters: 10),
            record(day: 2, odometer: 1500, liters: 10)
        ])
        XCTAssertNil(stats.averageConsumption)
    }

    func testCostPerKm() {
        let stats = FuelCalculator.stats(for: [
            FuelRecord(date: Date(timeIntervalSince1970: 0), tripOdometerKm: 0, liters: 10, pricePerLiter: 8),
            FuelRecord(date: Date(timeIntervalSince1970: 86400), tripOdometerKm: 200, liters: 8, pricePerLiter: 8)
        ])
        // 200km 用 8L * 8元 = 64元 -> 0.32 元/km
        XCTAssertEqual(try XCTUnwrap(stats.costPerKm), 0.32, accuracy: 0.0001)
    }
}

final class FirmwareTests: XCTestCase {

    func testSlices() {
        let data = Data(repeating: 0xAA, count: 1000)
        let slices = FirmwareFrames.slices(data, packSize: 300)
        XCTAssertEqual(slices.count, 4)
        XCTAssertEqual(slices[0].count, 300)
        XCTAssertEqual(slices[3].count, 100)
    }

    func testChunkFrame() {
        let frame = FirmwareFrames.chunk(pkeCode: "PKE1", sequence: 3, data: Data([0x01, 0x02]))
        XCTAssertEqual(frame, "*BT,PKE1,10,012,3,2,0102#")
    }

    func testCRC32() {
        XCTAssertEqual(CRC32.hexString(Data("123456789".utf8)), "cbf43926")
    }

    func testCatalogFiltersByModel() {
        let pke = FirmwareItem(id: "1", name: "电子固件", versionName: "PKE1.9", type: .pke, typeName: "电子固件")
        let dash = FirmwareItem(id: "2", name: "仪表", versionName: "LCM1.0", type: .dashboard, typeName: "LCM固件")
        let groups = [
            FirmwareGroup(typeName: "电子固件", isShow: true, currentVersion: "默认", versions: [pke]),
            FirmwareGroup(typeName: "LCM固件", isShow: true, currentVersion: "默认", versions: [dash]),
            FirmwareGroup(typeName: "TCS固件", isShow: false, currentVersion: "默认", versions: [])
        ]
        XCTAssertEqual(FirmwareCatalog.nonEmpty(groups).count, 2)
        XCTAssertEqual(FirmwareCatalog.flatten(groups).map(\.id), ["1", "2"])
        XCTAssertEqual(FirmwareCatalog.dashboardGroups(groups).map(\.typeName), ["LCM固件"])
    }
}

final class HTMLTextTests: XCTestCase {

    func testStripsTagsAndImages() {
        let html = "<p>Hello</p><p>World &amp; more</p><img src=\"data:image/png;base64,AAAA\">"
        let text = HTMLText.plain(html)
        XCTAssertEqual(text, "Hello\nWorld & more")
    }

    func testInlineImages() {
        let base64 = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let html = "<p>x</p><img src=\"data:image/png;base64,\(base64)\">"
        let images = HTMLText.inlineImages(html)
        XCTAssertEqual(images.count, 1)
        XCTAssertEqual(images.first, Data([0x89, 0x50, 0x4E, 0x47]))
    }
}

final class ServiceShopTests: XCTestCase {

    func testParseShop() {
        let json = JSONObject(any: [
            "id": 3430,
            "shopName": "Shop A",
            "shopAddress": "Road 1",
            "linkManMobile": "13800000000",
            "hours": "8:30-19:00;8:30-19:00",
            "gdCoordinateX": "118.3",
            "gdCoordinateY": "35.08",
            "starValue": 5
        ])
        let shops = ServiceShopParser.parse([json!])
        XCTAssertEqual(shops.count, 1)
        XCTAssertEqual(shops.first?.name, "Shop A")
        XCTAssertEqual(shops.first?.displayHours, "8:30-19:00")
        XCTAssertEqual(shops.first?.coordinate?.latitude ?? 0, 35.08, accuracy: 0.0001)
    }
}

final class TirePressureTests: XCTestCase {

    func testRawToBar() {
        // 原始 100 / 114 = 200 / 228 kPa = 2.0 / 2.28 bar
        XCTAssertEqual(TirePressure.bar(fromRaw: 100) ?? -1, 2.0, accuracy: 0.001)
        XCTAssertEqual(TirePressure.bar(fromRaw: 114) ?? -1, 2.28, accuracy: 0.001)
        XCTAssertNil(TirePressure.bar(fromRaw: nil))
    }

    func testRatedKPaToBar() {
        XCTAssertEqual(TirePressure.bar(fromKPa: 195) ?? -1, 1.95, accuracy: 0.001)
        XCTAssertEqual(TirePressure.bar(fromKPa: 230) ?? -1, 2.30, accuracy: 0.001)
    }

    func testDisplayText() {
        XCTAssertEqual(TirePressure.text(fromRaw: 100), "2.0")
        XCTAssertEqual(TirePressure.text(fromRaw: 96), "1.9")
        XCTAssertEqual(TirePressure.text(fromRaw: nil), "--")
    }
}

final class ChinaCoordinateTests: XCTestCase {

    private let linyi = Coordinate(latitude: 35.1136508972111, longitude: 118.304980886979)

    func testWGS84ToGCJ02() {
        let gcj = ChinaCoordinate.wgs84ToGCJ02(linyi)
        XCTAssertEqual(gcj.latitude, 35.1131743262, accuracy: 0.0000001)
        XCTAssertEqual(gcj.longitude, 118.3106417513, accuracy: 0.0000001)
    }

    func testOffsetIsBigEnoughToMatter() {
        let gcj = ChinaCoordinate.mapCoordinate(linyi)
        let meters = RideTrackBuilder.haversine(
            CLLocationCoordinate2D(latitude: linyi.latitude, longitude: linyi.longitude),
            CLLocationCoordinate2D(latitude: gcj.latitude, longitude: gcj.longitude)
        ) * 1000
        XCTAssertGreaterThan(meters, 400)
        XCTAssertLessThan(meters, 700)
    }

    func testRoundTripWithinOneMeter() {
        let back = ChinaCoordinate.gpsCoordinate(ChinaCoordinate.mapCoordinate(linyi))
        XCTAssertEqual(back.latitude, linyi.latitude, accuracy: 0.00001)
        XCTAssertEqual(back.longitude, linyi.longitude, accuracy: 0.00001)
    }

    func testOutsideMainlandUnchanged() {
        let london = Coordinate(latitude: 51.5074, longitude: -0.1278)
        XCTAssertEqual(ChinaCoordinate.mapCoordinate(london).latitude, london.latitude, accuracy: 0.0000001)
        XCTAssertEqual(ChinaCoordinate.mapCoordinate(london).longitude, london.longitude, accuracy: 0.0000001)

        let hongKong = Coordinate(latitude: 22.3193, longitude: 114.1694)
        XCTAssertEqual(ChinaCoordinate.mapCoordinate(hongKong).latitude, hongKong.latitude, accuracy: 0.0000001)
    }
}

final class FirmwareDisplayNameTests: XCTestCase {

    func testPKEAlias() {
        let group = FirmwareGroup(typeName: "\u{7535}\u{5B50}\u{56FA}\u{4EF6}", isShow: true, currentVersion: nil, versions: [])
        XCTAssertEqual(group.displayName, "PKE \u{76D2}\u{5B50}\u{56FA}\u{4EF6}")
    }
}

final class JWTTests: XCTestCase {

    func testScopesAndVehicleScope() {
        let payload = #"{"scope":["message.read","message.write"],"exp":4102444800}"#
        let body = Data(payload.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let token = "header.\(body).signature"
        XCTAssertEqual(JWT.scopes(token), ["message.read", "message.write"])
        XCTAssertFalse(JWT.hasVehicleScope(token))
    }

    func testVehicleScope() {
        let payload = #"{"scope":["pke.read","pke.write"]}"#
        let body = Data(payload.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        XCTAssertTrue(JWT.hasVehicleScope("header.\(body).signature"))
    }
}

final class CarSocketFrameTests: XCTestCase {

    private let mcuid = "00112233445566778899AABBCCDDEEFF"

    func testCommandFrameShape() throws {
        let frame = try CarSocketFrames.command(
            mark: .lock,
            userCode: "Z1",
            pkeCode: "PKE1",
            mcuid: mcuid,
            random: "A1B2C3D4",
            date: Date(timeIntervalSince1970: 0)
        )
        // 指令帧没有 *AH 前缀：`*ULoc,<userCode>,<pkeCode>,<random>,<enc3>#`
        XCTAssertTrue(frame.hasPrefix("*ULoc,Z1,PKE1,A1B2C3D4,"))
        XCTAssertTrue(frame.hasSuffix("#"))
        let parts = frame.dropLast().split(separator: ",")
        XCTAssertEqual(parts.count, 5)
        XCTAssertEqual(parts.last?.count, 32)
    }

    func testCommandMarksAndActions() throws {
        XCTAssertEqual(CarSocketFrames.Mark.lock.rawValue, "*ULoc,")
        XCTAssertEqual(CarSocketFrames.Mark.unlock.rawValue, "*UClear,")
        XCTAssertEqual(CarSocketFrames.Mark.find.rawValue, "*UF,")
        XCTAssertEqual(CarSocketFrames.Mark.refresh.rawValue, "*RE,")
        XCTAssertEqual(CarSocketFrames.Mark.lock.action, 1)
        XCTAssertEqual(CarSocketFrames.Mark.unlock.action, 2)
        XCTAssertEqual(CarSocketFrames.Mark.find.action, 3)
        XCTAssertEqual(CarSocketFrames.Mark.refresh.action, 7)
    }

    func testLoginFrameShape() throws {
        let frame = try CarSocketFrames.login(
            userCode: "Z1",
            uuid: "DEVICE",
            mcuid: mcuid,
            appVersion: "1.67",
            random: "A1B2C3D4",
            date: Date(timeIntervalSince1970: 0)
        )
        XCTAssertTrue(frame.hasPrefix("*UL,Z1,DEVICE,113.114227,22.561628,A1B2C3D4,"))
        XCTAssertTrue(frame.hasSuffix(",1.67#"))
        let parts = frame.dropLast().split(separator: ",")
        XCTAssertEqual(parts.count, 8)
        XCTAssertEqual(parts[6].count, 32)
    }

    func testEncryptedFieldsAreDeterministic() throws {
        let fields = try CarSocketFrames.encryptedFields(
            mcuid: mcuid,
            random: "A1B2C3D4",
            date: Date(timeIntervalSince1970: 0)
        )
        // 已知答案向量（与 Python 参考实现、真机回包一致）
        XCTAssertEqual(fields.enc1, "2280f4aefe8123f0b60d85619e118e78")
        XCTAssertEqual(fields.enc2, "2280f4aefe8123f0b60d85613fa34dac")
        XCTAssertEqual(fields.enc3, "f1c91b85a586de60911b9dbe1a94cea5")
        let again = try CarSocketFrames.encryptedFields(
            mcuid: mcuid,
            random: "A1B2C3D4",
            date: Date(timeIntervalSince1970: 0)
        )
        XCTAssertEqual(fields.enc1, again.enc1)
        XCTAssertEqual(fields.enc2, again.enc2)
        XCTAssertEqual(fields.enc3, again.enc3)
    }

    func testTimestampIsSixteenChars() {
        XCTAssertEqual(CarSocketFrames.timestamp(Date(timeIntervalSince1970: 0)), "1970010108000000")
    }

    func testLockStateMapping() {
        XCTAssertEqual(CarSocketFrames.lockState(from: "*AM,1,1#"), true)
        XCTAssertEqual(CarSocketFrames.lockState(from: "*AM,2,1#"), false)
        XCTAssertNil(CarSocketFrames.lockState(from: "*AM,1,0#"))
        XCTAssertTrue(CarSocketFrames.succeeded("*AM,3,1#", action: 3))
        XCTAssertFalse(CarSocketFrames.failed("*AM,7,1#"))
        XCTAssertTrue(CarSocketFrames.failed("*AM,7,0#", action: 7))
    }
}

final class RideTrackSplitTests: XCTestCase {

    func testBuildTracksSplitsByGap() throws {
        let json = try XCTUnwrap(JSONObject(any: [
            "data": [
                ["latitude": 35.000, "longitude": 118.000, "time": "2026-12-06 10:00:00"],
                ["latitude": 35.001, "longitude": 118.001, "time": "2026-12-06 10:10:00"],
                ["latitude": 35.010, "longitude": 118.010, "time": "2026-12-09 10:00:00"],
                ["latitude": 35.011, "longitude": 118.011, "time": "2026-12-09 10:10:00"]
            ]
        ]))
        let rides = RideTrackBuilder.buildTracks(json)
        XCTAssertEqual(rides.count, 2)
        XCTAssertEqual(rides.map(\.points.count), [2, 2])
        XCTAssertGreaterThan(rides.last?.distanceKm ?? 0, 0)
        XCTAssertLessThan(rides[0].startTime, rides[1].startTime)
    }

    func testBuildTracksSplitsSameDayByStopGap() throws {
        // 同一天骑两次：中间停车 30 分钟，必须切成两条，而不是按天合成一条。
        let json = try XCTUnwrap(JSONObject(any: [
            "data": [
                ["latitude": 35.000, "longitude": 118.000, "time": "2026-12-06 10:00:00"],
                ["latitude": 35.001, "longitude": 118.001, "time": "2026-12-06 10:10:00"],
                ["latitude": 35.010, "longitude": 118.010, "time": "2026-12-06 10:40:00"],
                ["latitude": 35.011, "longitude": 118.011, "time": "2026-12-06 10:50:00"]
            ]
        ]))
        let rides = RideTrackBuilder.buildTracks(json)
        XCTAssertEqual(rides.count, 2)
        XCTAssertEqual(rides.map(\.points.count), [2, 2])
        XCTAssertEqual(Calendar.current.startOfDay(for: rides[0].startTime),
                       Calendar.current.startOfDay(for: rides[1].startTime))
    }

    func testOdometerDistancePreferred() {
        // 实测轨迹里的 oDOMileages 是 0.1 km 单位：15050 → 15150 对应约 10 km。
        let points = [
            TrackPoint(
                timestamp: Date(timeIntervalSince1970: 0),
                coordinate: Coordinate(latitude: 0, longitude: 0),
                speedKmh: nil,
                odometerKm: 15050
            ),
            TrackPoint(
                timestamp: Date(timeIntervalSince1970: 60),
                coordinate: Coordinate(latitude: 0, longitude: 0.1),
                speedKmh: nil,
                odometerKm: 15150
            )
        ]
        XCTAssertEqual(RideTrackBuilder.rideDistance(points), 10.0, accuracy: 0.001)
    }
}

final class PKESettingsTests: XCTestCase {

    func testParseReadParam() {
        let settings = PKESettings.parse("AT+READ_PARAM=5,2,10,1,0,1")
        XCTAssertEqual(settings?.keyMode, .immediate)
        XCTAssertEqual(settings?.timeoutMinutes, 10)
        XCTAssertEqual(settings?.ess, true)
        XCTAssertEqual(settings?.seatDoublePress, false)
        XCTAssertEqual(settings?.handbrake, true)
    }

    func testParseToleratesHashAndNewline() {
        let settings = PKESettings.parse("READ_PARAM=5,0,30,0,1,0#\r\n")
        XCTAssertEqual(settings?.keyMode, .startupOnly)
        XCTAssertEqual(settings?.timeoutMinutes, 30)
        XCTAssertEqual(settings?.ess, false)
        XCTAssertEqual(settings?.seatDoublePress, true)
        XCTAssertEqual(settings?.handbrake, false)
    }

    func testPayload() {
        var settings = PKESettings()
        settings.keyMode = .afterIdle
        settings.timeoutMinutes = 15
        settings.ess = true
        settings.seatDoublePress = true
        settings.handbrake = false
        XCTAssertEqual(settings.atPayload, "5,1,15,1,1,0")
        XCTAssertTrue(settings.isComplete)
    }

    func testIncompletePayload() {
        var settings = PKESettings()
        settings.keyMode = .afterIdle
        XCTAssertNil(settings.atPayload)
        XCTAssertFalse(settings.isComplete)
    }

    func testKeyModeDisplayOrder() {
        XCTAssertEqual(PKESettings.KeyMode.displayOrder, [.immediate, .afterIdle, .startupOnly])
        XCTAssertEqual(PKESettings.KeyMode.immediate.rawValue, 2)
        XCTAssertEqual(PKESettings.KeyMode.afterIdle.rawValue, 1)
        XCTAssertEqual(PKESettings.KeyMode.startupOnly.rawValue, 0)
    }
}

final class RSACipherTests: XCTestCase {

    /// 公钥必须是与 `analysis/4g_rsa_public.der` 一致的完整 294 字节 SPKI。
    func testPublicKeyDERIntegrity() throws {
        let data = try XCTUnwrap(Data(base64Encoded: RSACipher.publicKeyBase64))
        XCTAssertEqual(data.count, 294)
        // SEQUENCE + RSA 2048 + e=65537(02 03 01 00 01)
        XCTAssertEqual(Array(data.prefix(4)), [0x30, 0x82, 0x01, 0x22])
        XCTAssertEqual(Array(data.suffix(5)), [0x02, 0x03, 0x01, 0x00, 0x01])
    }

    func testCiphertextLength() throws {
        let cipher = try RSACipher.encrypt(Data("*ULoc,Z1,PKE1,A1B2C3D4,00112233445566778899AABBCCDDEEFF#".utf8))
        XCTAssertEqual(cipher.count, 256)
    }
}

final class LockStateTests: XCTestCase {

    func testCloudLockZeroMeansLocked() {
        let json = JSONObject(any: ["lock": 0])!
        XCTAssertEqual(VehicleTelemetry.lockState(from: json), true)
        let unlocked = JSONObject(any: ["lock": 1])!
        XCTAssertEqual(VehicleTelemetry.lockState(from: unlocked), false)
    }
}
