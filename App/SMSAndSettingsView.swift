import SwiftUI

struct SMSAndSettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    @State private var testSender = "+84912345678"
    @State private var testMessage = "Thong bao tai khoan VNeID cua ban se bi khoa, truy cap bit.ly/xac-minh ngay"
    @State private var testVerdict: SMSVerdict?

    @State private var newJunkKeyword = ""
    @State private var newAllowKeyword = ""

    @State private var feedName = ""
    @State private var feedURL = ""
    @State private var feedAction: RuleAction = .block

    var body: some View {
        NavigationStack {
            Form {
                smsShieldSection
                smsKeywordsSection
                smsTesterSection
                remoteFeedsSection
                diagnosticsSection
                setupGuideSection
            }
            .navigationTitle("SMS & Cài Đặt")
        }
    }

    // MARK: - SMS Shield

    private var smsShieldSection: some View {
        Section {
            Toggle("Bật bộ lọc tin nhắn rác (100% Offline)", isOn: smsBinding(\.isEnabled))
            Toggle("Phát hiện lừa đảo tiếng Việt (VNeID, giả danh)", isOn: smsBinding(\.smartVietnameseHeuristics))
            Toggle("Chặn SMS từ số trong danh sách chặn cuộc gọi", isOn: smsBinding(\.filterBlockedCallNumbers))
            Toggle("Chặn link rút gọn & tên miền giả mạo", isOn: smsBinding(\.filterPhishingLinks))
            Toggle("Chặn cờ bạc, nổ hũ, vay nóng tín dụng đen", isOn: smsBinding(\.filterGamblingAndLoan))
            Toggle("Tự phân loại Giao dịch (OTP/Đơn hàng) & Quảng cáo", isOn: smsBinding(\.classifyTransactionsAndPromos))
        } header: {
            Text("Lá Chắn Tin Nhắn SMS / MMS")
        } footer: {
            Text("Hoạt động hoàn toàn trên thiết bị, không bao giờ gửi nội dung tin nhắn hay mã OTP lên máy chủ. Kích hoạt trong Cài đặt → Tin nhắn → Không xác định & Rác → Chọn Chặn Cuộc Gọi.")
        }
    }

    // MARK: - Custom SMS Keywords

    private var smsKeywordsSection: some View {
        Section("Từ khóa SMS tùy chỉnh") {
            HStack {
                TextField("Thêm từ khóa CHẶN (VD: bán đất, sim đẹp)", text: $newJunkKeyword)
                Button("Thêm") {
                    let clean = newJunkKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    var cfg = viewModel.smsConfig
                    if !cfg.customJunkKeywords.contains(clean) {
                        cfg.customJunkKeywords.append(clean)
                        viewModel.saveSMSConfig(cfg)
                    }
                    newJunkKeyword = ""
                }
                .disabled(newJunkKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            ForEach(viewModel.smsConfig.customJunkKeywords, id: \.self) { kw in
                HStack {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.red)
                    Text(kw)
                    Spacer()
                    Button(role: .destructive) {
                        var cfg = viewModel.smsConfig
                        cfg.customJunkKeywords.removeAll { $0 == kw }
                        viewModel.saveSMSConfig(cfg)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }

            HStack {
                TextField("Thêm từ khóa AN TOÀN (VD: mã lớp, công ty)", text: $newAllowKeyword)
                Button("Thêm") {
                    let clean = newAllowKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    var cfg = viewModel.smsConfig
                    if !cfg.customAllowKeywords.contains(clean) {
                        cfg.customAllowKeywords.append(clean)
                        viewModel.saveSMSConfig(cfg)
                    }
                    newAllowKeyword = ""
                }
                .disabled(newAllowKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            ForEach(viewModel.smsConfig.customAllowKeywords, id: \.self) { kw in
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(kw)
                    Spacer()
                    Button(role: .destructive) {
                        var cfg = viewModel.smsConfig
                        cfg.customAllowKeywords.removeAll { $0 == kw }
                        viewModel.saveSMSConfig(cfg)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: - Live SMS Filter Tester

    private var smsTesterSection: some View {
        Section("Kiểm thử bộ lọc SMS trực tiếp") {
            TextField("Người gửi (VD: +849... hoặc Brandname)", text: $testSender)
            TextField("Nội dung tin nhắn mẫu", text: $testMessage, axis: .vertical)
                .lineLimit(2...4)

            Button {
                testVerdict = SMSFilterEngine.evaluate(
                    sender: testSender,
                    body: testMessage,
                    config: viewModel.smsConfig
                )
            } label: {
                Label("Chạy thử phân loại", systemImage: "play.circle.fill")
            }

            if let verdict = testVerdict {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verdict.category.rawValue)
                            .font(.subheadline.bold())
                            .foregroundStyle(verdict.isJunk ? .red : .green)
                        Spacer()
                        Text("Điểm rủi ro: \(verdict.score)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(verdict.reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Remote HTTPS Community Feeds

    private var remoteFeedsSection: some View {
        Section {
            TextField("Tên nguồn (VD: Cộng đồng AntiSpam VN)", text: $feedName)
            TextField("URL danh sách HTTPS (.txt / .csv / .json)", text: $feedURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Picker("Chế độ áp dụng", selection: $feedAction) {
                Text("Chặn").tag(RuleAction.block)
                Text("Cảnh báo").tag(RuleAction.identify)
            }

            HStack {
                Button("Thêm & Tải ngay") {
                    let name = feedName
                    let url = feedURL
                    let act = feedAction
                    feedName = ""
                    feedURL = ""
                    Task { await viewModel.addRemoteFeed(name: name, urlString: url, action: act) }
                }
                .disabled(feedName.trimmingCharacters(in: .whitespaces).isEmpty || feedURL.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isSyncingFeeds)

                Spacer()

                if !viewModel.remoteFeeds.isEmpty {
                    Button("Cập nhật tất cả") {
                        Task { await viewModel.syncAllRemoteFeeds() }
                    }
                    .disabled(viewModel.isSyncingFeeds)
                }
            }

            ForEach(viewModel.remoteFeeds) { feed in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(feed.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(feed.lastEntryCount.formatted()) số")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(feed.urlString)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let synced = feed.lastSyncedAt {
                        Text("Cập nhật: \(synced.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button("Xóa", role: .destructive) {
                        Task { await viewModel.deleteRemoteFeed(feed) }
                    }
                    Button("Tải lại") {
                        Task { await viewModel.syncRemoteFeed(feed) }
                    }
                    .tint(.blue)
                }
            }
        } header: {
            Text("Nguồn Danh Sách Cộng Đồng (HTTPS)")
        } footer: {
            Text("Đăng ký bất kỳ tệp danh sách spam công khai dạng raw GitHub/HTTPS (.txt/.csv/.json) để tự động cập nhật như dịch vụ đám mây.")
        }
    }

    // MARK: - Diagnostics & Setup Guide

    private var diagnosticsSection: some View {
        Section("Chẩn đoán hiệu năng CallKit") {
            LabeledContent("Chế độ đồng bộ", value: SharedContainer.isAppGroupAvailable ? "App Group (\(SharedContainer.appGroupID))" : "ESign Lite (Độc lập)")
            LabeledContent("Extension ID", value: SharedContainer.callDirectoryExtensionBundleID)
            LabeledContent("Số đang chặn", value: viewModel.diagnostics.blockedCount.formatted())
            LabeledContent("Nhãn nhận diện", value: viewModel.diagnostics.identifiedCount.formatted())
            if viewModel.diagnostics.excludedContactsCount > 0 {
                LabeledContent("Danh bạ được bảo vệ", value: viewModel.diagnostics.excludedContactsCount.formatted())
            }
            LabeledContent("Thời gian nạp Extension", value: "\(viewModel.diagnostics.durationMs) ms")
            if let lastSync = viewModel.diagnostics.lastSyncDate {
                LabeledContent("Đồng bộ gần nhất", value: lastSync.formatted(date: .abbreviated, time: .shortened))
            }
            if let err = viewModel.diagnostics.lastError {
                Text("Lỗi gần nhất: \(err)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var setupGuideSection: some View {
        Section("Hướng dẫn kích hoạt trên iPhone") {
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Chặn cuộc gọi & Caller ID:")
                    .font(.subheadline.bold())
                Text("Mở Cài đặt → Ứng dụng → Điện thoại → Chặn cuộc gọi & ID → Bật công tắc \"Chặn Cuộc Gọi\".")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("2. Lọc tin nhắn rác SMS:")
                    .font(.subheadline.bold())
                    .padding(.top, 4)
                Text("Mở Cài đặt → Ứng dụng → Tin nhắn → Không xác định & Rác → Bật \"Lọc người gửi không xác định\" → Chọn \"Chặn Cuộc Gọi\".")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                viewModel.openCallBlockingSettings()
            } label: {
                Label("Mở nhanh Cài đặt Chặn cuộc gọi", systemImage: "gearshape.fill")
            }
        }
    }

    private func smsBinding(_ keyPath: WritableKeyPath<SMSFilterConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.smsConfig[keyPath: keyPath] },
            set: { newValue in
                var updated = viewModel.smsConfig
                updated[keyPath: keyPath] = newValue
                viewModel.saveSMSConfig(updated)
            }
        )
    }
}
