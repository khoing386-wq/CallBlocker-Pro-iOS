import SwiftUI
import CallKit

struct DashboardView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Binding var selectedTab: Int

    @State private var showRangeSheet = false
    @State private var showBulkSheet = false
    @State private var showAll028Warning = false

    private var ringColor: Color {
        switch viewModel.protectionScore {
        case 80...100: return .green
        case 50..<80: return .orange
        default: return .red
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroShieldCard

                    if viewModel.isSyncing || viewModel.hasPendingChunks {
                        chunkSyncProgressCard
                    }

                    statsGrid

                    if !SharedContainer.isAppGroupAvailable {
                        appGroupWarningCard
                    }

                    prefixShieldsCard
                    protectionPacksCard
                    volte5GProtectorCard
                    quickActionsCard
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Chặn Cuộc Gọi Pro")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await viewModel.compileAndReloadCallKit(silentIfDisabled: false) }
                    } label: {
                        if viewModel.isSyncing {
                            ProgressView()
                        } else {
                            Label("Đồng bộ", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(viewModel.isSyncing)
                }
            }
            .sheet(isPresented: $showRangeSheet) {
                RangeBlockView { newRules in
                    Task { await viewModel.mergeRules(newRules) }
                }
            }
            .sheet(isPresented: $showBulkSheet) {
                BulkImportView(existingRules: viewModel.rules) { newRules in
                    Task { await viewModel.mergeRules(newRules) }
                }
            }
            .alert("Bật chặn TOÀN BỘ 100 triệu số đầu 028?", isPresented: $showAll028Warning) {
                Button("Hủy", role: .cancel) {}
                Button("Bật chặn 100 triệu số", role: .destructive) {
                    var next = viewModel.packs
                    next.blockAll028Full = true
                    Task { await viewModel.updatePacks(next) }
                }
            } message: {
                Text("Chặn toàn bộ 02800000000–02899999999 gồm 100.000.000 số, cần ~6–8 GB bộ nhớ CallKit và nạp nhiều phút. Khuyến nghị dùng chế độ 'Chặn 028 Tổng đài ảo / Spam' (600.000 số) nhẹ và nhanh hơn nhiều.")
            }
        }
    }

    // MARK: - Hero Shield Card

    private var heroShieldCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(ringColor.opacity(0.18), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: Double(viewModel.protectionScore) / 100.0)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.6), value: viewModel.protectionScore)

                    VStack(spacing: 2) {
                        Text("\(viewModel.protectionScore)%")
                            .font(.system(.title3, design: .rounded).bold())
                        Text("An toàn")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 82, height: 82)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.extensionStatus == .enabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                            .foregroundStyle(viewModel.extensionStatus == .enabled ? .green : .orange)
                        Text(viewModel.extensionStatus == .enabled ? "Lá chắn đang hoạt động" : "Chưa bật quyền CallKit")
                            .font(.headline)
                    }

                    Text(viewModel.statusBannerText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        if viewModel.extensionStatus != .enabled {
                            Button("Mở Cài đặt") {
                                viewModel.openCallBlockingSettings()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        } else {
                            Button("Đồng bộ lại") {
                                Task { await viewModel.compileAndReloadCallKit(silentIfDisabled: false) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.isSyncing)
                        }

                        Button("Tra cứu số") {
                            selectedTab = 1
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Live Chunk Sync Progress Card

    private var chunkSyncProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    viewModel.isSyncing ? "Đang nạp dữ liệu chặn vào iOS..." : "Chưa nạp xong toàn bộ dải số",
                    systemImage: viewModel.isSyncing ? "bolt.horizontal.circle.fill" : "pause.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                Spacer()
                if viewModel.isSyncing {
                    Button("Tạm dừng") {
                        viewModel.pauseChunkedSync()
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                } else {
                    Button("Tiếp tục nạp") {
                        viewModel.resumeChunkedSync()
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }

            ProgressView(value: viewModel.syncProgress)
                .tint(.blue)

            HStack {
                Text(viewModel.syncProgressLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Giữ màn hình sáng khi nạp dải triệu số")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.blue.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Stats Grid

    private var statsGrid: some View {
        HStack(spacing: 10) {
            statTile(
                title: "Đang chặn",
                value: formatCompactCount(viewModel.syncPlan.loadedBlockingCount),
                icon: "hand.raised.fill",
                color: .red
            )
            statTile(
                title: "Nhận diện ID",
                value: viewModel.diagnostics.identifiedCount.formatted(),
                icon: "person.text.rectangle.fill",
                color: .orange
            )
            statTile(
                title: "Tốc độ chunk",
                value: viewModel.diagnostics.durationMs > 0 ? "\(viewModel.diagnostics.durationMs)ms" : "Sẵn sàng",
                icon: "bolt.fill",
                color: .blue
            )
        }
    }

    private func statTile(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(color)
            Text(value)
                .font(.system(.title3, design: .rounded).bold())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Auto Prefix Shields (059, 028, 11-digit)

    private var prefixShieldsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chặn Tự Động Đầu Số 059 · 028 · 11 Số")
                    .font(.headline)
                Spacer()
                Button("Thêm mẫu") {
                    showRangeSheet = true
                }
                .font(.caption.bold())
            }

            packToggleRow(
                icon: "nosign",
                color: .red,
                title: "Chặn toàn bộ đầu số 059 (10 số)",
                subtitle: "Chặn 100% dải 059xxxxxxx (10.000.000 số) qua nạp tăng dần siêu nhẹ (< 4MB RAM)",
                isOn: Binding(
                    get: { viewModel.packs.blockPrefix059 },
                    set: { val in
                        var next = viewModel.packs
                        next.blockPrefix059 = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )

            Divider()

            packToggleRow(
                icon: "phone.down.fill",
                color: .orange,
                title: "Chặn đầu 028 Tổng đài ảo / Spam (11 số)",
                subtitle: "Chặn 6 dải 028 spam lớn nhất (028730/888/999/710/445/567 · 600.000 số), tự chừa Hotline Xác minh ✓",
                isOn: Binding(
                    get: { viewModel.packs.blockPrefix028Spam },
                    set: { val in
                        var next = viewModel.packs
                        next.blockPrefix028Spam = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )

            Divider()

            packToggleRow(
                icon: "building.2.crop.circle.fill",
                color: .indigo,
                title: "Chặn 11 số Tổng đài ảo toàn quốc (024/028/022)",
                subtitle: "Chặn 1.400.000 số 11 chữ số thuộc các tổng đài ảo nháy máy, quảng cáo, AI spam",
                isOn: Binding(
                    get: { viewModel.packs.block11DigitVoIPShield },
                    set: { val in
                        var next = viewModel.packs
                        next.block11DigitVoIPShield = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )

            Divider()

            packToggleRow(
                icon: "exclamationmark.octagon.fill",
                color: .pink,
                title: "Chặn TOÀN BỘ 11 số đầu 028 (Nâng cao)",
                subtitle: "Chặn cả 100 triệu số 028xxxxxxxx (tốn ~6–8 GB bộ nhớ iOS CallKit, chỉ bật khi thật sự cần)",
                isOn: Binding(
                    get: { viewModel.packs.blockAll028Full },
                    set: { val in
                        if val {
                            showAll028Warning = true
                        } else {
                            var next = viewModel.packs
                            next.blockAll028Full = false
                            Task { await viewModel.updatePacks(next) }
                        }
                    }
                )
            )

            if !viewModel.wildcardPatterns.isEmpty {
                Divider()
                Text("Mẫu Wildcard tùy chỉnh (\(viewModel.wildcardPatterns.count))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                ForEach(viewModel.wildcardPatterns) { pattern in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pattern.name)
                                .font(.caption.weight(.semibold))
                            Text("\(pattern.displayPrefix)\(String(repeating: "x", count: max(0, pattern.localLength - pattern.displayPrefix.count))) · \(pattern.totalNumbers.formatted()) số")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { pattern.isEnabled },
                            set: { _ in Task { await viewModel.toggleWildcardPattern(pattern) } }
                        ))
                        .labelsHidden()
                        Button(role: .destructive) {
                            Task { await viewModel.deleteWildcardPattern(pattern) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Protection Packs

    private var protectionPacksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bộ Khiên Bảo Vệ Thông Minh")
                .font(.headline)

            packToggleRow(
                icon: "checkmark.seal.fill",
                color: .green,
                title: "Danh Bạ Hotline Xác Minh ✓",
                subtitle: "Hiển thị nhãn xanh và tự động KHÔNG chặn nhầm tổng đài Ngân hàng, MoMo, Nhà mạng, Giao hàng",
                isOn: Binding(
                    get: { viewModel.packs.verifiedHotlinesPack },
                    set: { val in
                        var next = viewModel.packs
                        next.verifiedHotlinesPack = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )

            Divider()

            packToggleRow(
                icon: "globe.badge.chevron.backward",
                color: .purple,
                title: "Khiên Wangiri Quốc Tế",
                subtitle: "Ngăn chặn các cuộc gọi nháy máy cước cao (+224, +232, +373...)",
                isOn: Binding(
                    get: { viewModel.packs.internationalWangiriShield },
                    set: { val in
                        var next = viewModel.packs
                        next.internationalWangiriShield = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )

            Divider()

            packToggleRow(
                icon: "person.crop.circle.badge.checkmark",
                color: .blue,
                title: "Bảo Vệ Danh Bạ Cá Nhân",
                subtitle: viewModel.packs.contactWhitelistEnabled
                    ? "Đang bảo vệ \(viewModel.contactWhitelistCount.formatted()) số trong Danh bạ khỏi bị chặn nhầm"
                    : "Tự động chừa mọi số người thân kể cả khi nằm trong dải 059 / 028 / 11 số",
                isOn: Binding(
                    get: { viewModel.packs.contactWhitelistEnabled },
                    set: { val in
                        var next = viewModel.packs
                        next.contactWhitelistEnabled = val
                        Task { await viewModel.updatePacks(next) }
                    }
                )
            )
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 5G -> 3G VoLTE Protector Card

    private var volte5GProtectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title3)
                    .foregroundStyle(.blue)
                Text("Giữ Sóng 5G · Chống Tụt Về 3G Khi Có Cuộc Gọi")
                    .font(.subheadline.bold())
            }

            Text("Sóng 5G tụt về 3G khi có cuộc gọi đến là do mạng chuyển mạch CSFB ở modem SIM khi chưa bật VoLTE. Hãy kích hoạt VoLTE miễn phí (1 chạm) + bật VoLTE trong Cài đặt Di động để 5G luôn giữ nguyên kể cả khi nhận hoặc chặn cuộc gọi:")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Viettel (191)") {
                    viewModel.openSMSActivation(recipient: "191", body: "HDCALL")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Vina (888)") {
                    viewModel.openSMSActivation(recipient: "888", body: "VOLTE")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Mobi (999)") {
                    viewModel.openSMSActivation(recipient: "999", body: "ON VOLTE")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func packToggleRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 28)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(.blue)
    }

    // MARK: - Quick Actions

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Công cụ nhanh")
                .font(.headline)

            HStack(spacing: 10) {
                quickActionButton(title: "Chặn dải / Mẫu", icon: "number.square.fill", color: .indigo) {
                    showRangeSheet = true
                }
                quickActionButton(title: "Nhập / Xuất", icon: "square.and.arrow.down.on.square.fill", color: .teal) {
                    showBulkSheet = true
                }
                quickActionButton(title: "Lọc SMS", icon: "message.badge.filled.fill", color: .orange) {
                    selectedTab = 3
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func quickActionButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(color.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var appGroupWarningCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text("App Group (\(SharedContainer.appGroupID)) chưa sẵn sàng. Hãy bật App Group khi ký IPA (AltStore / SideStore / Sideloadly / TrollStore).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func formatCompactCount(_ value: Int64) -> String {
        if value >= 1_000_000 {
            let m = Double(value) / 1_000_000.0
            return String(format: "%.1fM", m)
        } else if value >= 10_000 {
            let k = Double(value) / 1_000.0
            return String(format: "%.0fK", k)
        }
        return value.formatted()
    }
}
