import Foundation
import Combine
import CoreBluetooth
import TayoCore

/// 扫描到的车机。
public struct DiscoveredBike: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let mcuid: String?

    public init(id: UUID, name: String, rssi: Int, mcuid: String?) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.mcuid = mcuid
    }
}

/// BLE 连接与指令通道。
///
/// 负责：扫描（名称包含 `PKE`）→ 连接 → 发现 Nordic UART 服务 →
/// 握手拿随机码 → 收发协议帧。
@MainActor
public final class BLEManager: NSObject, ObservableObject {

    public enum ConnectionState: Equatable {
        case idle
        case bluetoothOff
        case unauthorized
        case scanning
        case connecting(String)
        case connected
        case ready

        public var isConnected: Bool {
            self == .connected || self == .ready
        }

        public var isReady: Bool {
            self == .ready
        }

        public var displayText: String {
            switch self {
            case .idle: return "未连接"
            case .bluetoothOff: return "蓝牙已关闭"
            case .unauthorized: return "未授权蓝牙"
            case .scanning: return "正在搜索车辆"
            case .connecting(let name): return "正在连接 \(name)"
            case .connected: return "已连接"
            case .ready: return "已就绪"
            }
        }
    }

    public enum BLEError: LocalizedError {
        case notReady
        case missingRandomCode
        case timeout(String)
        case rejected(String)
        case writeFailed

        public var errorDescription: String? {
            switch self {
            case .notReady: return "车辆未连接"
            case .missingRandomCode: return "尚未完成握手，请重试"
            case .timeout(let what): return "\(what) 超时"
            case .rejected(let what): return "车辆拒绝了\(what)"
            case .writeFailed: return "写入失败"
            }
        }
    }

    @Published public private(set) var state: ConnectionState = .idle
    @Published public private(set) var devices: [DiscoveredBike] = []
    @Published public private(set) var connectedName: String?
    @Published public private(set) var rssi: Int = 0
    @Published public private(set) var telemetry: TelemetrySnapshot?
    @Published public private(set) var lastError: String?
    @Published public private(set) var frameLog: [String] = []
    /// 车锁状态：由控制指令结果推断；未知时为 nil。
    @Published public private(set) var lockState: Bool?

    /// 当前车辆；设置后连接时会使用其 pkeCode / mcuid。
    public var pkeCode: String = ""
    /// 当前车辆的 mcuid / PKE，用于靠近自动连接时筛选目标车。
    public var expectedMCUID: String?
    public var expectedPkeCode: String = ""
    /// 靠近自动连接：扫描到目标车且 RSSI 连续两次达标就自动连。
    public var autoConnectEnabled = true
    public var autoConnectRSSIThreshold = -72

    public var telemetrySchema: TelemetrySchema = .empty

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?

    private var mcuid: String?
    private var randomCode: String?
    private var receiveBuffer = ""
    private var rssiTimer: Timer?

    private var scanWatchdog: Timer?
    private var wantsScanning = false
    private var manualDisconnect = false
    private var autoConnectHits: [UUID: Int] = [:]

    private var pendingContinuations: [String: CheckedContinuation<BikeResponse, Error>] = [:]

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - 扫描 / 连接

    public func startScanning() {
        // 已连接 / 正在连接时不要再扫描：
        // 车机连上后通常停止广播，重启扫描只会把状态改成“搜索中”，
        // 看起来像掉线，而且会把设备列表清空。
        if state.isConnected { return }
        if case .connecting = state { return }
        wantsScanning = true
        manualDisconnect = false
        guard central.state == .poweredOn else {
            state = central.state == .unauthorized ? .unauthorized : .bluetoothOff
            return
        }
        autoConnectHits.removeAll()
        devices.removeAll()
        state = .scanning
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        startScanWatchdog()
    }

    public func stopScanning() {
        wantsScanning = false
        scanWatchdog?.invalidate()
        scanWatchdog = nil
        central.stopScan()
        if !state.isConnected { state = .idle }
    }

    public func connect(_ device: DiscoveredBike) {
        guard let target = discoveredPeripherals[device.id] else { return }
        manualDisconnect = false
        wantsScanning = false
        scanWatchdog?.invalidate()
        scanWatchdog = nil
        central.stopScan()
        state = .connecting(device.name)
        mcuid = device.mcuid
        central.connect(target, options: nil)
    }

    public func disconnect() {
        manualDisconnect = true
        wantsScanning = false
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        reset()
    }

    /// iOS 偶发停止上报广播：定期重启扫描，保证“车在旁边就能看到”。
    private func startScanWatchdog() {
        scanWatchdog?.invalidate()
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wantsScanning, self.central.state == .poweredOn else { return }
                if case .scanning = self.state {
                    self.central.stopScan()
                    self.central.scanForPeripherals(
                        withServices: nil,
                        options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
                    )
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        scanWatchdog = timer
    }

    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]

    private func reset() {
        stopRSSIPolling()
        peripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        randomCode = nil
        receiveBuffer = ""
        state = .idle
        connectedName = nil
        rssi = 0
        telemetry = nil
        for (_, continuation) in pendingContinuations {
            continuation.resume(throwing: BLEError.notReady)
        }
        pendingContinuations.removeAll()
    }

    // MARK: - 指令

    /// 执行控制指令（上锁 / 解锁 / 油箱盖 / 座垫）。
    public func send(_ mark: BikeMark) async throws {
        guard state == .ready, let code = randomCode, let mcuid = self.mcuid else {
            throw self.randomCode == nil ? BLEError.missingRandomCode : BLEError.notReady
        }
        let signature = try BLEPayloadCipher.signature(
            pkeCode: pkeCode,
            mcuid: mcuid,
            randomCode: code
        )
        let frame = BLEProtocol.command(pkeCode: pkeCode, mark: mark, encryptedPayload: signature)
        try await sendAndWait(frame: frame, channel: BLEProtocol.channelCommand, key: mark.rawValue, what: mark.displayName)
        switch mark {
        case .lock: lockState = true
        case .unlock: lockState = false
        default: break
        }
    }

    /// 发送自定义帧（固件刷写等场景）。
    public func sendRaw(_ frame: String) throws {
        try write(frame)
    }

    /// 发送原始 AT 指令（车辆参数 / 氛围灯 / 复位），不经 `*BT` 封装。
    public func sendAT(_ command: String) throws {
        try write(command)
    }

    /// 等待指定通道/键的应答。
    public func waitFor(channel: String, key: String, timeout: TimeInterval = 8) async throws -> BikeResponse {
        try await withCheckedThrowingContinuation { continuation in
            pendingContinuations["\(channel):\(key)"] = continuation
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let pending = self.pendingContinuations.removeValue(forKey: "\(channel):\(key)") {
                    pending.resume(throwing: BLEError.timeout(key))
                }
            }
        }
    }

    private func sendAndWait(frame: String, channel: String, key: String, what: String) async throws {
        let waiter = Task { try await waitFor(channel: channel, key: key) }
        try write(frame)
        let response = try await waiter.value
        if let ack = response.commandAck, ack.success == false {
            throw BLEError.rejected(what)
        }
    }

    // MARK: - 写

    private func write(_ frame: String) throws {
        guard let peripheral, let characteristic = writeCharacteristic else {
            throw BLEError.notReady
        }
        guard let data = frame.data(using: .utf8) else { throw BLEError.writeFailed }

        appendLog("TX \(frame)")

        let limit = max(peripheral.maximumWriteValueLength(for: .withResponse), 20)
        var offset = 0
        while offset < data.count {
            let end = min(offset + limit, data.count)
            let slice = data.subdata(in: offset..<end)
            peripheral.writeValue(slice, for: characteristic, type: .withResponse)
            offset = end
        }
    }

    private func appendLog(_ line: String) {
        frameLog.append(line)
        if frameLog.count > 200 { frameLog.removeFirst(frameLog.count - 200) }
    }

    // MARK: - 收

    private func handle(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        appendLog("RX \(text)")
        receiveBuffer += text
        while let response = BLEProtocol.parse(receiveBuffer) {
            consume(response)
            // 丢弃已解析部分：从第一个 "*AT" 之后找 "#"
            if let atRange = receiveBuffer.range(of: BLEProtocol.responsePrefix),
               atRange.upperBound < receiveBuffer.endIndex,
               let hashRange = receiveBuffer.range(of: BLEProtocol.terminator, range: atRange.upperBound..<receiveBuffer.endIndex) {
                receiveBuffer = String(receiveBuffer[hashRange.upperBound...])
            } else {
                receiveBuffer = ""
            }
        }
        if receiveBuffer.count > 4096 { receiveBuffer = "" }
    }

    private func consume(_ response: BikeResponse) {
        if let randomCode = response.randomCode {
            self.randomCode = randomCode
            state = .ready
            resolve(key: "\(BLEProtocol.channelRandomCode):random", value: response)
            return
        }

        if let fields = response.telemetryFields, response.channel != BLEProtocol.channelCommand {
            telemetry = TelemetrySnapshot(rawFields: fields, schema: telemetrySchema)
        }

        if let ack = response.commandAck {
            resolve(key: "\(BLEProtocol.channelCommand):\(ack.mark)", value: response)
        } else if let record = response.recordAck {
            resolve(key: "\(BLEProtocol.channelRecord):\(record.command)", value: response)
        } else {
            resolve(key: "\(response.channel):", value: response)
            resolve(key: "\(response.channel):\(response.args.first ?? "")", value: response)
        }
    }

    private func resolve(key: String, value: BikeResponse) {
        guard let continuation = pendingContinuations.removeValue(forKey: key) else { return }
        continuation.resume(returning: value)
    }

    // MARK: - 握手

    /// 发送握手并等待随机码；成功后 state 变为 `.ready`。
    public func performHandshake() {
        guard !pkeCode.isEmpty else {
            lastError = "缺少 PKE 码，请先在 App 内选择车辆"
            return
        }
        let frame = BLEProtocol.handshake(pkeCode: pkeCode)
        Task { @MainActor in
            do {
                let waiter = Task { try await self.waitFor(channel: BLEProtocol.channelRandomCode, key: "random", timeout: 6) }
                try self.write(frame)
                let response = try await waiter.value
                if let code = response.randomCode {
                    self.randomCode = code
                    self.state = .ready
                    self.startRSSIPolling()
                } else {
                    self.state = .connected
                }
            } catch {
                self.lastError = error.localizedDescription
                self.state = .connected
            }
        }
    }

    // MARK: - 距离（无感钥匙）

    /// 连接就绪后每 2 秒读一次 RSSI，供 `ProximityKeyManager` 判断远近。
    public func startRSSIPolling() {
        stopRSSIPolling()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.peripheral?.readRSSI()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        rssiTimer = timer
    }

    public func stopRSSIPolling() {
        rssiTimer?.invalidate()
        rssiTimer = nil
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {

    public nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                if self.state != .ready { self.state = .idle }
                if self.wantsScanning, !self.state.isConnected {
                    self.startScanning()
                }
            case .unauthorized:
                self.state = .unauthorized
            case .poweredOff:
                self.state = .bluetoothOff
            default:
                self.state = .idle
            }
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = peripheral.name
            ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let hasOurService = services.contains {
            $0.uuidString.caseInsensitiveCompare(BLEProtocol.serviceUUID) == .orderedSame
        }
        let nameMatches = advertisedName.range(
            of: BLEProtocol.deviceNameKeyword,
            options: .caseInsensitive
        ) != nil
        // 广播里不一定每次都带名字：只要带 Nordic UART 服务也收；
        // 名字为空时给个占位，避免列表里出现空白行。
        guard nameMatches || hasOurService else { return }
        let name = advertisedName.isEmpty ? "PKE 车辆" : advertisedName

        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let mcuid = manufacturer.map { BLEProtocol.mcuid(fromManufacturerData: $0) }
        let rssi = RSSI.intValue

        Task { @MainActor in
            self.discoveredPeripherals[peripheral.identifier] = peripheral
            let device = DiscoveredBike(
                id: peripheral.identifier,
                name: name,
                rssi: rssi,
                mcuid: mcuid
            )
            if let index = self.devices.firstIndex(where: { $0.id == device.id }) {
                self.devices[index] = device
            } else {
                self.devices.append(device)
            }
            self.considerAutoConnect(device, rssi: rssi)
        }
    }

    /// 靠近自动连接：同一辆目标车连续两次广播 RSSI 达标才连，避免误连。
    ///
    /// 优先按 mcuid / PKE 码精确匹配；如果广播里拿不到可比的 mcuid（不同固件的
    /// manufacturer data 布局不一样），退化为「距离足够近（≥ -58dBm）且连续 3 次」
    /// 的唯一一辆 PKE / UART 车，保证“站在车边就能连上”。
    private func considerAutoConnect(_ device: DiscoveredBike, rssi: Int) {
        guard autoConnectEnabled, state == .scanning, rssi != 127 else {
            autoConnectHits[device.id] = 0
            return
        }

        let matched = isExpectedVehicle(device)
        let minimumRSSI = matched ? autoConnectRSSIThreshold : -58
        guard rssi >= minimumRSSI else {
            autoConnectHits[device.id] = 0
            return
        }

        let hits = (autoConnectHits[device.id] ?? 0) + 1
        autoConnectHits[device.id] = hits
        if hits >= (matched ? 2 : 3) {
            autoConnectHits.removeAll()
            connect(device)
        }
    }

    private func isExpectedVehicle(_ device: DiscoveredBike) -> Bool {
        let target = expectedMCUID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        if !target.isEmpty, let seen = device.mcuid?.uppercased() {
            if seen == target || seen.contains(target) || target.contains(seen) {
                return true
            }
        }
        if !expectedPkeCode.isEmpty,
           device.name.range(of: expectedPkeCode, options: .caseInsensitive) != nil {
            return true
        }
        return false
    }

    public nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.peripheral = peripheral
            self.connectedName = peripheral.name
            self.state = .connected
            peripheral.delegate = self
            peripheral.discoverServices([CBUUID(string: BLEProtocol.serviceUUID)])
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.lastError = error?.localizedDescription ?? "连接失败"
            self.state = .idle
            self.scheduleReconnectScanIfNeeded()
        }
    }

    public nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            self.lastError = error?.localizedDescription
            self.reset()
            self.scheduleReconnectScanIfNeeded()
            self.manualDisconnect = false
        }
    }

    /// 掉线 / 连接失败后，如果开着靠近自动连接，稍等再扫。
    private func scheduleReconnectScanIfNeeded() {
        guard autoConnectEnabled, !manualDisconnect else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !self.state.isConnected else { return }
            self.startScanning()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {

    public nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { return }
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(
                [
                    CBUUID(string: BLEProtocol.writeCharacteristicUUID),
                    CBUUID(string: BLEProtocol.notifyCharacteristicUUID)
                ],
                for: service
            )
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid.uuidString.uppercased() {
            case BLEProtocol.writeCharacteristicUUID:
                Task { @MainActor in self.writeCharacteristic = characteristic }
            case BLEProtocol.notifyCharacteristicUUID:
                peripheral.setNotifyValue(true, for: characteristic)
                Task { @MainActor in self.notifyCharacteristic = characteristic }
            default:
                break
            }
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard let data = characteristic.value else { return }
        Task { @MainActor in self.handle(data: data) }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            Task { @MainActor in self.lastError = error.localizedDescription }
        } else {
            Task { @MainActor in self.performHandshake() }
        }
    }

    public nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didReadRSSI RSSI: NSNumber,
        error: Error?
    ) {
        guard error == nil else { return }
        Task { @MainActor in self.rssi = RSSI.intValue }
    }
}
