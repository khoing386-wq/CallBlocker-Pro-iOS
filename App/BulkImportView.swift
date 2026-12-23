import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct BulkImportView: View {
    @Environment(\.dismiss) private var dismiss
    let existingRules: [CallRule]
    let onImport: ([CallRule]) -> Void

    @State private var rawText = ""
    @State private var action: RuleAction = .block
    @State private var category: RuleCategory = .spam
    @State private var defaultLabel = "Nhập hàng loạt"
    @State private var noticeText: String?
    @State private var showFileImporter = false

    private var exportCSVText: String {
        RuleRepository.exportCSV(from: existingRules)
    }

    private var exportJSONText: String {
        RuleRepository.exportJSON(from: existingRules)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nhập từ Tệp (.csv / .txt / .json)") {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Chọn tệp từ iPhone / iCloud Drive...", systemImage: "doc.badge.plus")
                    }
                }

                Section("Hoặc dán danh sách trực tiếp") {
                    Picker("Chế độ mặc định", selection: $action) {
                        ForEach(RuleAction.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }

                    Picker("Phân loại", selection: $category) {
                        ForEach(RuleCategory.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }

                    TextField("Nhãn mặc định", text: $defaultLabel)

                    TextEditor(text: $rawText)
                        .frame(minHeight: 140)
                        .font(.system(.footnote, design: .monospaced))

                    PasteButton(payloadType: String.self) { items in
                        if let text = items.first {
                            rawText = text
                        }
                    }
                }

                Section {
                    Text("Định dạng hỗ trợ:\n• 0912345678\n• 02873001122, Telesale\n• +84988112233, Lừa đảo, block\n• File JSON xuất từ CallBlocker Pro")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Sao lưu & Chia sẻ (\(existingRules.count.formatted()) số)") {
                    Button {
                        UIPasteboard.general.string = exportCSVText
                        noticeText = "Đã sao chép \(existingRules.count.formatted()) số dạng CSV vào Clipboard."
                    } label: {
                        Label("Sao chép CSV vào Clipboard", systemImage: "doc.on.clipboard")
                    }

                    ShareLink(
                        item: exportCSVText,
                        subject: Text("CallBlocker Pro Backup"),
                        message: Text("Danh sách \(existingRules.count) số điện thoại CallBlocker Pro")
                    ) {
                        Label("Chia sẻ / Lưu tệp CSV...", systemImage: "square.and.arrow.up")
                    }

                    ShareLink(
                        item: exportJSONText,
                        subject: Text("CallBlocker Pro JSON Backup")
                    ) {
                        Label("Chia sẻ / Lưu tệp JSON đầy đủ...", systemImage: "curlybraces")
                    }

                    if let noticeText {
                        Text(noticeText)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle("Nhập / Xuất Dữ Liệu")
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.plainText, .commaSeparatedText, .json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let content = try? String(contentsOf: url, encoding: .utf8) {
                        rawText = content
                        noticeText = "Đã nạp tệp \(url.lastPathComponent). Bấm 'Nhập' ở góc phải để áp dụng."
                    } else {
                        noticeText = "Không thể đọc nội dung tệp đã chọn."
                    }
                case .failure(let error):
                    noticeText = "Lỗi mở tệp: \(error.localizedDescription)"
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Nhập") {
                        let parsed = RuleRepository.parseBulkInput(
                            rawText,
                            defaultAction: action,
                            defaultLabel: defaultLabel,
                            defaultCategory: category,
                            source: "import"
                        )
                        if !parsed.isEmpty {
                            onImport(parsed)
                        }
                        dismiss()
                    }
                    .disabled(rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
