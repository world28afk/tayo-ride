import Foundation
import Combine
import Network
import TayoCore

/// 4G 远控 socket（`www.sharpon.com:4510`）。
///
/// 时序（实测通过）：
/// 1. TCP 建立后发登录帧，整帧 `RSA/PKCS#1 v1.5` 加密成 256 字节；
/// 2. 服务端回显登录帧 + `,OK#`，随后回 `*BR,1#` —— 收到 `*BR,1#` 才算绑定完成；
/// 3. 指令帧同样是 RSA 后整帧写入，服务端先回显 + `,OK#`，再回 `*AM,<action>,1#`：
///    `*AM,1,1#` 上锁 / `*AM,2,1#` 解锁 / `*AM,3,1#` 寻车 / `*AM,7,1#` 刷新；
/// 4. 同一连接可以连续下发多条指令，不需要重连。
///
/// 关键点：指令帧**没有** `*AH,` 前缀，`*AH` 会导致服务端只回 `*BR,1#` 而不再执行。
@MainActor
final class CarSocketService: ObservableObject {

    enum State: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)

        var text: String {
            switch self {
            case .idle: return "未连接"
            case .connecting: return "连接中"
            case .ready: return "已连接 4G"
            case .failed(let message): return "连接失败：\(message)"
            }
        }
    }

    enum SocketError: LocalizedError {
        case notReady
        case loginFailed
        case timeout
        case noVehicle
        case sendFailed(String)

        var errorDescription: String? {
            switch self {
            case .notReady: return "4G 通道未连接"
            case .loginFailed: return "4G 登录失败"
            case .timeout: return "车辆未响应，请确认车辆在线"
            case .noVehicle: return "未选择车辆"
            case .sendFailed(let message): return message
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastMessage: String?
    @Published private(set) var remoteLocked: Bool?

    private let host = "www.sharpon.com"
    private let port: UInt16 = 4510
    private let queue = DispatchQueue(label: "com.world28.zontesapp.carsocket")

    private var connection: NWConnection?
    private var buffer = Data()
    private var loginWaiters: [CheckedContinuation<Void, Error>] = []
    private var commandWaiter: (action: Int, continuation: CheckedContinuation<String, Error>)?
    private var loginContext: (userCode: String, uuid: String, mcuid: String, appVersion: String)?
    private var isLoggingIn = false
    private var isReading = false
    /// 服务端 `*BR,1#` 之后才允许发指令。
    private var handshakeReady = false

    var isReady: Bool { state == .ready }

    // MARK: - 连接

    func connectIfNeeded(
        userCode: String,
        uuid: String,
        mcuid: String,
        appVersion: String
    ) async throws {
        loginContext = (userCode, uuid, mcuid, appVersion)
        if state == .ready { return }
        if case .connecting = state {
            try await waitForLogin()
            if state == .ready { return }
        }
        // 服务端偶尔会吞掉第一次连接，重试一次再报错。
        var lastError: Error = SocketError.loginFailed
        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            do {
                try await open()
                if state == .ready { return }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func open() async throws {
        disconnect()
        state = .connecting
        handshakeReady = false
        buffer.removeAll()
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port) ?? 4510,
            using: .tcp
        )
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                self?.handle(state: state)
            }
        }
        connection.start(queue: queue)
        try await waitForLogin()
        guard state == .ready else { throw SocketError.loginFailed }
    }

    private func handle(state: NWConnection.State) {
        switch state {
        case .ready:
            sendLogin()
        case .failed(let error):
            self.state = .failed(error.localizedDescription)
            failWaiters(SocketError.sendFailed(error.localizedDescription))
        case .cancelled:
            if case .failed = self.state {
                // 保留失败原因，不要被 cancelled 覆盖成“未连接”。
            } else {
                self.state = .idle
            }
        default:
            break
        }
    }

    private func sendLogin() {
        guard let context = loginContext, !isLoggingIn else { return }
        isLoggingIn = true
        do {
            let frame = try CarSocketFrames.login(
                userCode: context.userCode,
                uuid: context.uuid,
                mcuid: context.mcuid,
                appVersion: context.appVersion
            )
            try write(frame)
        } catch {
            isLoggingIn = false
            state = .failed(error.localizedDescription)
            failWaiters(error)
        }
    }

    private func waitForLogin() async throws {
        try await withCheckedThrowingContinuation { continuation in
            loginWaiters.append(continuation)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if !self.loginWaiters.isEmpty {
                    self.state = .failed("登录超时")
                    self.resumeLoginWaiters(throwing: SocketError.loginFailed)
                }
            }
        }
    }

    private func resumeLoginWaiters(throwing error: Error? = nil) {
        let waiters = loginWaiters
        loginWaiters.removeAll()
        for waiter in waiters {
            if let error {
                waiter.resume(throwing: error)
            } else {
                waiter.resume()
            }
        }
    }

    // MARK: - 指令

    /// 发送一条指令并等待对应的 `*AM,<action>,1#`。
    func send(
        mark: CarSocketFrames.Mark,
        userCode: String,
        pkeCode: String,
        mcuid: String,
        timeout: TimeInterval = 20
    ) async throws -> String {
        guard state == .ready else { throw SocketError.notReady }
        guard handshakeReady else { throw SocketError.loginFailed }
        let action = mark.action
        let frame = try CarSocketFrames.command(
            mark: mark,
            userCode: userCode,
            pkeCode: pkeCode,
            mcuid: mcuid
        )
        let message = try await withCheckedThrowingContinuation { continuation in
            commandWaiter = (action, continuation)
            do {
                try write(frame)
            } catch {
                commandWaiter = nil
                continuation.resume(throwing: error)
                return
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let waiter = self.commandWaiter, waiter.action == action {
                    self.commandWaiter = nil
                    waiter.continuation.resume(throwing: SocketError.timeout)
                }
            }
        }
        if let locked = CarSocketFrames.lockState(from: message) {
            remoteLocked = locked
        }
        return message
    }

    /// 远程上锁。
    func lock(userCode: String, pkeCode: String, mcuid: String) async throws {
        _ = try await send(mark: .lock, userCode: userCode, pkeCode: pkeCode, mcuid: mcuid)
        remoteLocked = true
    }

    /// 远程解锁。
    func unlock(userCode: String, pkeCode: String, mcuid: String) async throws {
        _ = try await send(mark: .unlock, userCode: userCode, pkeCode: pkeCode, mcuid: mcuid)
        remoteLocked = false
    }

    /// 远程寻车（4G 用 `*UF,`，不是 BLE 通道的 `*UChase,`）。
    func chase(userCode: String, pkeCode: String, mcuid: String) async throws {
        _ = try await send(mark: .find, userCode: userCode, pkeCode: pkeCode, mcuid: mcuid)
    }

    /// 刷新车辆状态（服务端会回推状态帧）。
    func refresh(userCode: String, pkeCode: String, mcuid: String) async throws {
        _ = try await send(mark: .refresh, userCode: userCode, pkeCode: pkeCode, mcuid: mcuid)
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        state = .idle
        isLoggingIn = false
        isReading = false
        handshakeReady = false
        buffer.removeAll()
        failWaiters(SocketError.notReady)
    }

    // MARK: - 收发

    private func write(_ frame: String) throws {
        guard let connection else { throw SocketError.notReady }
        // 旧实现明文发送；服务端只对 RSA 包执行，明文指令会静默丢弃。
        let payload: Data
        do {
            payload = try RSACipher.encrypt(Data(frame.utf8))
        } catch {
            throw SocketError.sendFailed("RSA 加密失败：\(error)")
        }
        connection.send(content: payload, completion: .contentProcessed { [weak self] error in
            if let error {
                Task { @MainActor in
                    self?.state = .failed(error.localizedDescription)
                    self?.failWaiters(SocketError.sendFailed(error.localizedDescription))
                }
            }
        })
        read()
    }

    private func read() {
        guard let connection, !isReading else { return }
        isReading = true
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                self.isReading = false
                if let data, !data.isEmpty {
                    self.consume(data)
                }
                if let error {
                    self.state = .failed(error.localizedDescription)
                    self.failWaiters(SocketError.sendFailed(error.localizedDescription))
                    return
                }
                if !isComplete {
                    self.read()
                }
            }
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let range = buffer.range(of: Data("#".utf8)) {
            let chunk = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex...range.lowerBound)
            guard let text = String(data: chunk, encoding: .utf8), !text.isEmpty else { continue }
            handle(message: text)
        }
        if buffer.count > 64 * 1024 { buffer.removeAll() }
    }

    private func handle(message: String) {
        lastMessage = message

        if message.contains("*BR,1") {
            handshakeReady = true
            if isLoggingIn {
                isLoggingIn = false
                state = .ready
                resumeLoginWaiters()
            } else if state == .connecting {
                state = .ready
                resumeLoginWaiters()
            }
            return
        }

        if message.contains("FAIL") {
            if isLoggingIn {
                isLoggingIn = false
                state = .failed("登录被拒绝")
                resumeLoginWaiters(throwing: SocketError.loginFailed)
            }
            if let waiter = commandWaiter {
                commandWaiter = nil
                waiter.continuation.resume(throwing: SocketError.sendFailed("指令失败"))
            }
            return
        }

        if let locked = CarSocketFrames.lockState(from: message) {
            remoteLocked = locked
        }

        if let waiter = commandWaiter,
           let result = CarSocketFrames.action(from: message),
           result.action == waiter.action {
            commandWaiter = nil
            if result.success {
                waiter.continuation.resume(returning: message)
            } else {
                waiter.continuation.resume(throwing: SocketError.sendFailed("\(CarSocketFrames.Mark.allCases.first { $0.action == waiter.action }?.displayName ?? "指令")失败"))
            }
        }
    }

    private func failWaiters(_ error: Error) {
        resumeLoginWaiters(throwing: error)
        if let waiter = commandWaiter {
            commandWaiter = nil
            waiter.continuation.resume(throwing: error)
        }
    }
}
