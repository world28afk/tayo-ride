import SwiftUI
import TayoCore

struct AddFuelRecordView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    let existing: FuelRecord?

    @State private var date = Date()
    @State private var tripOdometer = ""
    @State private var liters = ""
    @State private var price = ""
    @State private var isFullTank = true
    @State private var note = ""
    @State private var errorText: String?

    private var isEditing: Bool { existing != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("加油信息") {
                    DatePicker("时间", selection: $date, displayedComponents: [.date, .hourAndMinute])

                    HStack {
                        Text("小计里程")
                        Spacer()
                        TextField("0.0", text: $tripOdometer)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("km").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    HStack {
                        Text("加油量")
                        Spacer()
                        TextField("0.00", text: $liters)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("L").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    HStack {
                        Text("单价")
                        Spacer()
                        TextField("选填", text: $price)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("元/L").foregroundStyle(Theme.Palette.textSecondary)
                    }

                    Toggle("已加满", isOn: $isFullTank)
                        .tint(Theme.Palette.accent)
                }

                Section("备注") {
                    TextField("例如：95#、中石化", text: $note, axis: .vertical)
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
                    Text("提示：加满跳枪法最准确。记录两次「加满」之间的里程与加油量，即可得到真实油耗。")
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
        tripOdometer = String(format: "%.1f", existing.tripOdometerKm)
        liters = String(format: "%.2f", existing.liters)
        price = existing.pricePerLiter.map { String(format: "%.2f", $0) } ?? ""
        isFullTank = existing.isFullTank
        note = existing.note
    }

    private func save() {
        guard let odometer = Double(tripOdometer.replacingOccurrences(of: ",", with: ".")), odometer >= 0 else {
            errorText = "请输入有效的小计里程"
            return
        }
        guard let literValue = Double(liters.replacingOccurrences(of: ",", with: ".")), literValue > 0 else {
            errorText = "请输入有效的加油量"
            return
        }
        let priceValue = Double(price.replacingOccurrences(of: ",", with: "."))

        let record = FuelRecord(
            id: existing?.id ?? UUID(),
            date: date,
            tripOdometerKm: odometer,
            liters: literValue,
            pricePerLiter: priceValue,
            isFullTank: isFullTank,
            note: note
        )

        if isEditing {
            env.fuel.update(record)
        } else {
            env.fuel.add(record)
        }
        dismiss()
    }
}
