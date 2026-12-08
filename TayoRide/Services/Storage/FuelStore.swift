import Foundation
import Combine
import TayoCore

/// 加油记录存储。
///
/// 采用「单文件 JSON + 原子写入」而不是数据库：
/// - 数据量小（一年几十条），无需索引；
/// - 便于用户导出/备份，也便于后续迁移到 SwiftData；
/// - 无 schema 迁移风险，符合长期维护诉求。
@MainActor
public final class FuelStore: ObservableObject {

    @Published public private(set) var records: [FuelRecord] = []
    @Published public private(set) var stats: FuelStats = .empty

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil) {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TayoRide", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.fileURL = fileURL ?? directory.appendingPathComponent("fuel-records.json")

        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        load()
    }

    public func add(_ record: FuelRecord) {
        records.append(record)
        records.sort { $0.date < $1.date }
        recompute()
        save()
    }

    public func update(_ record: FuelRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index] = record
        records.sort { $0.date < $1.date }
        recompute()
        save()
    }

    public func delete(id: UUID) {
        records.removeAll { $0.id == id }
        recompute()
        save()
    }

    /// 导出 CSV，便于用户在 Excel 里核对。
    public func exportCSV() -> String {
        var lines = ["日期,总里程(km),加油量(L),油品,金额(元),单价(元/L),是否加满,备注"]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        for record in records {
            let price = record.pricePerLiter.map { String(format: "%.2f", $0) } ?? ""
            let cost = record.totalCost.map { String(format: "%.2f", $0) } ?? ""
            let note = record.note.replacingOccurrences(of: ",", with: "，")
            lines.append(
                "\(formatter.string(from: record.date)),\(String(format: "%.1f", record.tripOdometerKm)),"
                + "\(String(format: "%.2f", record.liters)),\(record.fuelGrade ?? ""),\(cost),\(price),"
                + "\(record.isFullTank ? "是" : "否"),\(note)"
            )
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Private

    private func recompute() {
        stats = FuelCalculator.stats(for: records)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            recompute()
            return
        }
        records = (try? decoder.decode([FuelRecord].self, from: data)) ?? []
        records.sort { $0.date < $1.date }
        recompute()
    }

    private func save() {
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
