import SwiftUI

struct RangeBlockView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: AppViewModel
    let onAdd: ([CallRule]) -> Void

    @State private var prefix = ""
    @State private var totalLength = 11
    @State private var action: RuleAction = .block
    @State private var category: RuleCategory = .robocall
    @State private var label = "Dải đầu số rác"
    @State private var errorMessage: String?

    private let presets: [(title: String, prefix: String, length: Int, label: String)] = [
        ("059 xxxxxxx (10M số)", "059", 10, "Chặn đầu 059"),
        ("028 9xxxxxxx (10M số)", "0289", 11, "Chặn dải 0289 (11 số)"),
        ("028 8xxxxxxx (10M số)", "0288", 11, "Chặn dải 0288 (11 số)"),
        ("028 7xxxxxxx (10M số)", "0287", 11, "Chặn dải 0287 (11 số)"),
        ("028 888 xxxx (100K số)", "028888", 11, "Tổng đài ảo 028888"),
        ("028 999 xxxx (100K số)", "028999", 11, "Tổng đài ảo 028999"),
        ("024 888 xxxx (100K số)", "024888", 11, "Tổng đài ảo 024888"),
        ("024 730 xxxx (100K số)", "024730", 11, "Telesale 024730")
    ]

    private var missingDigits: Int? {
        let digits = prefix.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }
        let missing = totalLength - digits.count
        guard missing >= 0, missing <= IntervalEngine.maxWildcardDigits else { return nil }
        return missing
    }

    private var estimatedCount: Int64? {
        guard let missing = missingDigits else { return nil }
        return PhoneNormalizer.powerOfTen(missing)
    }

    private var isWildcardMode: Bool {
        action == .block && (missingDigits ?? 0) > 4
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mẫu chặn nhanh (059 · 028 · 11 số)") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.prefix) { preset in
                                Button {
                                    prefix = preset.prefix
                                    totalLength = preset.length
                                    label = preset.label
                                    action = .block
                                    errorMessage = nil
                                } label: {
                                    Text(preset.title)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.blue.opacity(0.12))
                                        .foregroundStyle(.blue)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("Cấu hình đầu số / Mẫu Wildcard") {
                    TextField("Đầu số (VD: 059, 0289, 024730)", text: $prefix)
                        .keyboardType(.numberPad)

                    Stepper("Tổng độ dài số: \(totalLength) chữ số", value: $totalLength, in: 8...12)

                    Picker("Hành động", selection: $action) {
                        ForEach(RuleAction.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }

                    Picker("Phân loại", selection: $category) {
                        ForEach(RuleCategory.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }

                    TextField("Tên mẫu / Nhãn ghi chú", text: $label)
                }

                Section("Dự kiến tạo") {
                    if let count = estimatedCount, let missing = missingDigits {
                        let digits = prefix.filter { $0.isASCII && $0.isNumber }
                        let masked = String(repeating: "x", count: missing)
                        Text("Mẫu: \(digits)\(masked) — \(count.formatted()) số điện thoại.")
                            .font(.subheadline.weight(.semibold))

                        if isWildcardMode {
                            let approxMB = max(1, Int((Double(count) / 1_000_000.0) * 75.0))
                            Text("Chế độ nén Wildcard (O(1) RAM): lưu chỉ 16 byte cấu hình, nạp tăng dần 100.000 số/chunk vào iOS CallKit (ước tính ~\(approxMB) MB dung lượng hệ thống).")
                                .font(.caption)
                                .foregroundStyle(.blue)
                        } else if missing > 4 && action != .block {
                            Text("Chế độ Cảnh báo/Nhãn chỉ hỗ trợ tối đa 10.000 số mỗi lần. Chọn 'Chặn' để mở khóa chặn tới 10.000.000 số.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        Text("Mẹo: Bật 'Bảo Vệ Danh Bạ' ở tab Bảo vệ để không bao giờ chặn nhầm người quen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Nhập đầu số còn thiếu tối đa 7 chữ số cuối (hỗ trợ tối đa 10.000.000 số/mẫu như 059xxxxxxx hoặc 0289xxxxxxx).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Chặn Theo Đầu Số")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Thêm") {
                        submit()
                    }
                    .disabled(estimatedCount == nil || (action != .block && (missingDigits ?? 0) > 4))
                }
            }
        }
    }

    private func submit() {
        if action == .block && (missingDigits ?? 0) > 4 {
            switch IntervalEngine.buildWildcardRule(
                name: label,
                rawPrefix: prefix,
                localLength: totalLength,
                category: category
            ) {
            case .success(let rule):
                Task { await viewModel.addWildcardPattern(rule) }
                dismiss()
            case .failure(let err):
                errorMessage = err.localizedDescription
            }
        } else {
            switch RuleRepository.generateRange(
                rawPrefix: prefix,
                totalLength: totalLength,
                action: action,
                label: label,
                category: category
            ) {
            case .success(let generated):
                onAdd(generated)
                dismiss()
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}
