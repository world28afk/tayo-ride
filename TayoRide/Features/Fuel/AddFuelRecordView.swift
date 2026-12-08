import SwiftUI
import TayoCore

struct AddFuelRecordView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    let existing: FuelRecord?

    @State private var date = Date()
    @State private var odometer = ""
    @State private var liters = ""
    @State private var cost = ""
    @State private var price = ""
    @State private var grade = "95#"
    @State private var isFullTank = true
    @State private var note = ""
    @State private var errorText: String?

    private var isEditing: Bool { existing != nil }
    private let grades = ["92#", "95#", "98#"]

    /// 只填金额 + 单价时给出的自动升数预览。
    private var autoLiters: Double? {
        guard liters.trimmingCharacters(in: .whitespaces).isEmpty,
              let costValue = Double(cost.replacingOccurrences(of: ",", with: ".")),
              let priceValue = Double(price.replacingOccurrences(of: ",", with: ".")),
              costValue > 0, priceValue > 0 else { return nil }
        return costValue / priceValue
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("加油信息") {
                    DatePicker("时间", selection: $date, displayedComponents: [.date, .hourAndMinute])

                    HStack {
                        Text("当前总里程")
                        Spacer()
                        TextField("0", text: $odometer)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("km").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    Picker("油品", selection: $grade) {
                        ForEach(grades, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("加油金额")
                        Spacer()
                        TextField("0.00", text: $cost)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("元").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    HStack {
                        Text("单价")
                        Spacer()
                        TextField("选填", text: $price)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("元/L").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    HStack {
                        Text("加油量")
                        Spacer()
                        TextField(autoLiters.map { String(format: "%.2f", $0) } ?? "0.00", text: $liters)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("L").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    if let autoLiters {
                        Text(String(format: "按「金额 ÷ 单价」自动计算：%.2f L", autoLiters))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }

                    Toggle("已加满", isOn: $isFullTank)
                        .tint(Theme.Palette.accent)
                }

                Section("备注") {
                    TextField("例如：中石化、高速服务区", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }

                Section {
                    Text("提示：加满跳枪法最准确。记录两次「加满」之间的总里程与加油量，即可得到真实油耗。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .navigationTitle(isEditing ? "编辑记录" : "添加加油记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: populate)
        }
    }

    private func populate() {
        guard let existing else { return }
        date = existing.date
        odometer = String(format: "%.1f", existing.tripOdometerKm)
        liters = String(format: "%.2f", existing.liters)
        price = existing.pricePerLiter.map { String(format: "%.2f", $0) } ?? ""
        cost = existing.costOverride.map { String(format: "%.2f", $0) } ?? ""
        grade = existing.fuelGrade ?? "95#"
        isFullTank = existing.isFullTank
        note = existing.note
    }

    private func save() {
        guard let odo = Double(odometer.replacingOccurrences(of: ",", with: ".")), odo >= 0 else {
            errorText = "请输入有效的总里程"
            return
        }
        let costValue = Double(cost.replacingOccurrences(of: ",", with: "."))
        let priceValue = Double(price.replacingOccurrences(of: ",", with: "."))
        var literValue = Double(liters.replacingOccurrences(of: ",", with: ".")) ?? 0

        // 只填了金额和单价时，自动算升数。
        if literValue <= 0, let c = costValue, let p = priceValue, p > 0 {
            literValue = c / p
        }
        guard literValue > 0 else {
            errorText = "请输入加油量，或同时填写金额与单价"
            return
        }

        let record = FuelRecord(
            id: existing?.id ?? UUID(),
            date: date,
            tripOdometerKm: odo,
            liters: literValue,
            pricePerLiter: priceValue,
            isFullTank: isFullTank,
            note: note,
            fuelGrade: grade,
            costOverride: costValue
        )

        if isEditing {
            env.fuel.update(record)
        } else {
            env.fuel.add(record)
        }
        dismiss()
    }
}
