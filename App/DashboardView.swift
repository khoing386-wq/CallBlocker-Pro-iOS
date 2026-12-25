import SwiftUI
import CallKit

struct DashboardView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Binding var selectedTab: Int

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    statusCard
                    syncProgressCard
                    featureGrid
                    volte5GCard
                    quickActions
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
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(viewModel.isSyncing)
                }
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(.blue.gradient)
                    Image(systemName: "shield.checkered")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 68, height: 68)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Bảo vệ cuộc gọi")
                        .font(.title2.bold())
                    Text(SharedContainer.isAppGroupAvailable
                         ? "Chế độ Đầy đủ · App Group hoạt động"
                         : "Bản Lite ESign · Tự nạp không cần App Group")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("Tự động chặn toàn bộ đầu số 059 (10 triệu số), 6 dải 028 spam, 14 dải tổng đài ảo 11 số & Wangiri, đồng thời bảo vệ 22 tổng đài ngân hàng / MoMo / CSKH.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: viewModel.extensionStatus == .enabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(viewModel.extensionStatus == .enabled ? .green : .orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.extensionStatus == .enabled ? "Extension đang hoạt động" : "Cần bật Extension CallKit")
                    .font(.headline)
                Text(viewModel.statusBannerText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if viewModel.extensionStatus != .enabled {
                Button("Mở") { viewModel.openCallBlockingSettings() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var syncProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    viewModel.isSyncing
                        ? "Đang nạp dải chặn vào iOS..."
                        : (viewModel.syncPlan.isComplete && viewModel.syncPlan.totalBlockingCount > 0
                           ? "Đã nạp xong toàn bộ dải chặn"
                           : "Nạp dải 059 · 028 · 11 số"),
                    systemImage: viewModel.isSyncing
                        ? "bolt.horizontal.circle.fill"
                        : (viewModel.syncPlan.isComplete && viewModel.syncPlan.totalBlockingCount > 0
                           ? "checkmark.seal.fill"
                           : "arrow.down.circle.fill")
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(viewModel.syncPlan.isComplete && viewModel.syncPlan.totalBlockingCount > 0 ? .green : .blue)

                Spacer()

                if viewModel.isSyncing {
                    Button("Tạm dừng") {
                        viewModel.pauseChunkedSync()
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                } else {
                    Button(viewModel.hasPendingChunks ? "Tiếp tục nạp" : "Đồng bộ") {
                        if viewModel.hasPendingChunks {
                            viewModel.resumeChunkedSync()
                        } else {
                            Task { await viewModel.compileAndReloadCallKit(silentIfDisabled: false) }
                        }
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }

            ProgressView(value: viewModel.syncProgress)
                .tint(viewModel.syncPlan.isComplete && viewModel.syncPlan.totalBlockingCount > 0 ? .green : .blue)

            HStack {
                Text(viewModel.syncProgressLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.diagnostics.durationMs > 0 {
                    Text("\(viewModel.diagnostics.durationMs) ms/chunk")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Giữ màn hình sáng khi nạp")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var featureGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            feature("nosign", "Chặn 059 · 028 · 11 số", formatCompact(viewModel.syncPlan.loadedBlockingCount), .red)
            feature("person.text.rectangle.fill", "Caller ID xác minh", "\(max(viewModel.diagnostics.identifiedCount, 22)) tổng đài", .orange)
            feature("magnifyingglass", "Tra cứu rủi ro", "Điểm 0–100", .blue)
            feature("lock.shield.fill", "Chế độ hoạt động", SharedContainer.isAppGroupAvailable ? "App Group" : "ESign Lite", .green)
        }
    }

    private func feature(_ icon: String, _ title: String, _ subtitle: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundStyle(color)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var volte5GCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Giữ sóng 5G khi có cuộc gọi (Bật VoLTE)", systemImage: "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.semibold))
            Text("Rớt 5G → 3G là cơ chế CSFB của nhà mạng. Bật VoLTE 1 chạm bên dưới rồi vào Cài đặt → Di động → Thoại & Dữ liệu → 5G Tự động + VoLTE:")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Viettel") { viewModel.openSMSActivation(recipient: "191", body: "HDCALL") }
                    .buttonStyle(.bordered).controlSize(.small)
                Button("VinaPhone") { viewModel.openSMSActivation(recipient: "888", body: "VOLTE") }
                    .buttonStyle(.bordered).controlSize(.small)
                Button("MobiFone") { viewModel.openSMSActivation(recipient: "999", body: "ON VOLTE") }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Công cụ nhanh").font(.headline)
            HStack(spacing: 10) {
                Button { selectedTab = 1 } label: {
                    Label("Tra cứu số", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                Button { selectedTab = 2 } label: {
                    Label("Danh sách", systemImage: "list.bullet")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func formatCompact(_ value: Int64) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM số", Double(value) / 1_000_000.0)
        } else if value >= 1_000 {
            return String(format: "%.0fK số", Double(value) / 1_000.0)
        }
        return "\(value.formatted()) số"
    }
}
