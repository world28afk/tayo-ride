import Foundation
import Combine
import TayoCore

/// 固件下载与本地校验。
@MainActor
public final class FirmwareDownloader: NSObject, ObservableObject {

    public enum DownloadError: LocalizedError {
        case badURL
        case checksumMismatch(expected: String, actual: String)
        case sizeMismatch(expected: Int64, actual: Int64)

        public var errorDescription: String? {
            switch self {
            case .badURL: return "固件地址无效"
            case .checksumMismatch(let expected, let actual):
                return "固件校验失败（期望 \(expected)，实际 \(actual)）"
            case .sizeMismatch(let expected, let actual):
                return "固件大小不符（期望 \(expected)，实际 \(actual)）"
            }
        }
    }

    @Published public private(set) var progress: Double = 0
    @Published public private(set) var isDownloading = false

    private var observation: NSKeyValueObservation?
    private lazy var session: URLSession = .shared

    public var directory: URL {
        let base = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Firmware", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// 下载固件并校验大小 / CRC32。
    public func download(_ item: FirmwareItem) async throws -> LocalFirmware {
        guard let url = item.downloadURL else { throw DownloadError.badURL }
        isDownloading = true
        progress = 0
        defer { isDownloading = false }

        let (temporaryURL, _) = try await session.download(from: url)
        let data = try Data(contentsOf: temporaryURL)
        progress = 1

        if let expected = item.crc32, !expected.isEmpty {
            let actual = CRC32.hexString(data)
            if actual.lowercased() != expected.lowercased() {
                throw DownloadError.checksumMismatch(expected: expected, actual: actual)
            }
        }
        if let expectedSize = item.fileSize, expectedSize > 0, Int64(data.count) != expectedSize {
            throw DownloadError.sizeMismatch(expected: expectedSize, actual: Int64(data.count))
        }

        let fileName = "\(item.type.rawValue)-\(item.versionName)-\(item.id).bin"
            .replacingOccurrences(of: "/", with: "-")
        let destination = directory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: destination)
        try data.write(to: destination, options: .atomic)

        return LocalFirmware(
            item: item,
            fileURL: destination,
            byteCount: Int64(data.count),
            checksum: CRC32.hexString(data)
        )
    }

    /// 支持用户自选固件文件（需求 2：自定义仪表固件）。
    public func importLocalFile(_ url: URL, as item: FirmwareItem) throws -> LocalFirmware {
        let data = try Data(contentsOf: url)
        let destination = directory.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: destination)
        try data.write(to: destination, options: .atomic)
        return LocalFirmware(
            item: item,
            fileURL: destination,
            byteCount: Int64(data.count),
            checksum: CRC32.hexString(data)
        )
    }
}
