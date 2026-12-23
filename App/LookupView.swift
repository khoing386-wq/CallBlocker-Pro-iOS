import SwiftUI
import UIKit

struct LookupView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var query = ""
    @State private var analysis: PhoneAnalysis?
    @State private var customLabel = ""
    @State private var selectedCategory: RuleCategory = .scam

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    searchCard

                    if let analysis {
                        resultCard(analysis)
                    }

                    if !viewModel.lookupHistory.isEmpty {
                        historySection
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tra Cứu Số Lạ")
        }
    }

    private var searchCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Nhập số điện thoại (VD: 024888...)", text: $query)
                    .keyboardType(.phonePad)
                    .submitLabel(.search)
                    .onSubmit { performLookup() }

                if !query.isEmpty {
                    Button {
                        query = ""
                        analysis = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color(.tertiarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 10) {
                Button {
                    performLookup()
                } label: {
                    Label("Phân tích rủi ro", systemImage: "sparkle.magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                PasteButton(payloadType: String.self) { items in
                    if let pasted = items.first {
                        query = pasted
                        performLookup()
                    }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.roundedRectangle(radius: 10))
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func resultCard(_ info: PhoneAnalysis) -> some View {
        let color = riskColor(for: info.riskScore)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.15))
                        .frame(width: 60, height: 60)
                    VStack(spacing: 0) {
                        Text("\(info.riskScore)")
                            .font(.system(.title3, design: .rounded).bold())
                            .foregroundStyle(color)
                        Text("/100")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(info.formattedDisplay)
                        .font(.system(.title3, design: .monospaced).bold())
                    Text(info.riskLevel.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                    Text("\(info.countryName) · \(info.carrierOrRegion)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            // Badges
            HStack(spacing: 6) {
                if info.isVoIP {
                    badge("Tổng đài ảo VoIP", color: .orange)
                }
                if info.isHighRiskInternational {
                    badge("Wangiri Quốc tế", color: .red)
                }
                if let rule = info.matchedRule {
                    badge(rule.action.title, color: badgeColor(rule.action))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(info.reasons, id: \.self) { reason in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.caption)
                            .foregroundStyle(color)
                            .padding(.top, 2)
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            VStack(spacing: 8) {
                TextField("Nhãn nhận diện (VD: Lừa đảo ngân hàng, Shipper...)", text: $customLabel)
                    .textFieldStyle(.roundedBorder)

                Picker("Phân loại", selection: $selectedCategory) {
                    ForEach(RuleCategory.allCases) { cat in
                        Text(cat.title).tag(cat)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        applyAction(.block, to: info)
                    } label: {
                        Label("Chặn ngay", systemImage: "hand.raised.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)

                    Button {
                        applyAction(.identify, to: info)
                    } label: {
                        Label("Cảnh báo", systemImage: "exclamationmark.triangle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }

                HStack(spacing: 8) {
                    Button {
                        applyAction(.whitelist, to: info)
                    } label: {
                        Label("Tin cậy / Ngoại lệ", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        reportToVNCERT156(info)
                    } label: {
                        Label("Báo cáo 156", systemImage: "paperplane.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tra cứu gần đây")
                    .font(.headline)
                Spacer()
                Button("Xóa lịch sử") {
                    Task { await viewModel.clearLookupHistory() }
                }
                .font(.caption)
            }

            ForEach(viewModel.lookupHistory) { item in
                Button {
                    query = item.rawInput
                    performLookup()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.rawInput)
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(item.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Rủi ro \(item.riskScore)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(riskColor(for: item.riskScore).opacity(0.15))
                            .foregroundStyle(riskColor(for: item.riskScore))
                            .clipShape(Capsule())
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Helpers

    private func performLookup() {
        Task {
            if let result = await viewModel.analyzePhone(query, recordHistory: true) {
                analysis = result
                customLabel = result.matchedRule?.label ?? ""
                selectedCategory = result.matchedRule?.category ?? (result.isVoIP ? .robocall : .scam)
            } else {
                analysis = nil
                viewModel.showToast("Số điện thoại không hợp lệ (cần 7–15 chữ số).")
            }
        }
    }

    private func applyAction(_ action: RuleAction, to info: PhoneAnalysis) {
        let trimmed = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmed.isEmpty ? (action == .whitelist ? "Số tin cậy" : selectedCategory.title) : trimmed
        let rule = CallRule(
            number: info.normalizedNumber,
            action: action,
            label: label,
            category: action == .whitelist ? .personal : selectedCategory,
            source: "lookup"
        )
        Task {
            await viewModel.upsertRule(rule)
            analysis = await viewModel.analyzePhone(String(info.normalizedNumber), recordHistory: false)
            viewModel.showToast("Đã lưu \(info.formattedDisplay) vào mục \(action.title).")
        }
    }

    private func reportToVNCERT156(_ info: PhoneAnalysis) {
        let localNum = info.formattedDisplay.replacingOccurrences(of: " ", with: "")
        let body = "V \(localNum) Cuoc goi rac / co dau hieu lua dao"
        let encoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "sms:156&body=\(encoded)") {
            UIApplication.shared.open(url)
        }
    }

    private func riskColor(for score: Int) -> Color {
        switch score {
        case 0...15: return .green
        case 16...40: return .blue
        case 41...65: return .orange
        default: return .red
        }
    }

    private func badgeColor(_ action: RuleAction) -> Color {
        switch action {
        case .block: return .red
        case .identify: return .orange
        case .verified: return .green
        case .whitelist: return .blue
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
