import WidgetKit
import SwiftUI
import TayoCore

private let widgetAccent = Color(red: 0.89, green: 0.23, blue: 0.18)
private let widgetBackground = Color(red: 0.06, green: 0.06, blue: 0.08)

struct TayoWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct TayoWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TayoWidgetEntry {
        TayoWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TayoWidgetEntry) -> Void) {
        completion(TayoWidgetEntry(date: Date(), snapshot: WidgetSharedStore.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TayoWidgetEntry>) -> Void) {
        let entry = TayoWidgetEntry(date: Date(), snapshot: WidgetSharedStore.load() ?? .placeholder)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date())
            ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct TayoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TayoWidgetEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                small
            case .systemMedium:
                medium
            case .systemLarge:
                large
            case .accessoryCircular:
                circular
            case .accessoryRectangular:
                rectangular
            case .accessoryInline:
                Text("续航 \(number(snapshot.rangeKm)) km · \(lockText)")
            default:
                small
            }
        }
        .containerBackground(for: .widget) { widgetBackground }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("仕途")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Image(systemName: snapshot.isLocked == true ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(widgetAccent)
            }
            Spacer(minLength: 0)
            Text(number(snapshot.rangeKm))
                .font(.system(size: 34, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("剩余续航 km")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 4) {
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 9))
                Text("\(number(snapshot.fuelPercent))%")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(widgetAccent)
        }
        .padding(2)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(snapshot.vehicleName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text(lockText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(widgetAccent)
            }
            HStack(spacing: 16) {
                metric("续航", number(snapshot.rangeKm), "km")
                metric("油量", number(snapshot.fuelPercent), "%")
                metric("电压", voltageText, "V")
            }
            Spacer(minLength: 0)
            Text("更新于 \(snapshot.updatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(2)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(snapshot.vehicleName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text(lockText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(widgetAccent)
            }
            HStack(spacing: 18) {
                metric("剩余续航", number(snapshot.rangeKm), "km")
                metric("油量", number(snapshot.fuelPercent), "%")
            }
            HStack(spacing: 18) {
                metric("总里程", number(snapshot.odometer), "km")
                metric("电压", voltageText, "V")
            }
            Spacer(minLength: 0)
            Text("仕途 · \(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(2)
    }

    private var circular: some View {
        Gauge(value: min(100, max(0, snapshot.fuelPercent ?? 0)), in: 0...100) {
            Image(systemName: "fuelpump.fill")
        } currentValueLabel: {
            Text("\(number(snapshot.fuelPercent))")
                .font(.system(size: 12, weight: .bold, design: .rounded))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(widgetAccent)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.vehicleName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Text("续航 \(number(snapshot.rangeKm)) km · 油量 \(number(snapshot.fuelPercent))%")
                .font(.system(size: 11))
            Text(lockText)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(widgetAccent)
        }
    }

    private func metric(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(unit)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lockText: String {
        guard let locked = snapshot.isLocked else { return "状态未知" }
        return locked ? "已上锁" : "已解锁"
    }

    private var voltageText: String {
        guard let v = snapshot.voltage else { return "--" }
        return String(format: "%.1f", v)
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.0f", value)
    }
}

struct TayoStatusWidget: Widget {
    let kind = "TayoStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TayoWidgetProvider()) { entry in
            TayoWidgetView(entry: entry)
        }
        .configurationDisplayName("仕途车况")
        .description("续航、油量、电压与锁车状态")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryRectangular, .accessoryInline
        ])
    }
}

@main
struct TayoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TayoStatusWidget()
    }
}
