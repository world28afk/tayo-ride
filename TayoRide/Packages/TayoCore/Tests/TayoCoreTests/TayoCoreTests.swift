import XCTest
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
        let items = [
            FirmwareItem(id: "1", name: "仪表A", versionName: "1.0", versionCode: 1, type: .dashboard, modelCode: "zt703"),
            FirmwareItem(id: "2", name: "仪表B", versionName: "2.0", versionCode: 2, type: .dashboard, modelCode: "other"),
            FirmwareItem(id: "3", name: "ECU", versionName: "1.1", versionCode: 3, type: .ecu, modelCode: "zt703")
        ]
        XCTAssertEqual(FirmwareCatalog.dashboardHistory(items, modelCode: "zt703").map(\.id), ["1"])
        XCTAssertEqual(FirmwareCatalog.allHistory(items, modelCode: "zt703").map(\.id), ["1", "3"])
    }
}
