import SwiftUI
import CallKit

struct DashboardView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Binding var selectedTab: Int
    @State private var isRefreshing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    statusCard
                    featureGrid
                    quickActions
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Chặn Cuộc Gọi Pro")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        refreshExtension()
                    } label: {
                        Image(systemName: isRefreshing ? "hourglass" : "arrow.clockwise")
                    }
                    .disabled(isRefreshing)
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
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 72, height: 72)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Bảo vệ cuộc gọi")
                        .font(.title2.bold())
                    Text("Bản Lite · Không cần App Group")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("Dữ liệu bảo vệ được đóng sẵn trong Call Directory Extension. Chỉ cần ký IPA, cài đặt và bật extension trong Cài đặt iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: viewModel.extensionStatus == .enabled ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.title2)
                .foregroundStyle(viewModel.extensionStatus == .enabled ? .green : .orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.extensionStatus == .enabled ? "Extension đang hoạt động" : "Cần bật extension")
                    .font(.headline)
                Text(viewModel.extensionStatus == .enabled
                     ? "Danh sách tích hợp sẵn đã sẵn sàng."
                     : "Vào Cài đặt → Điện thoại → Chặn cuộc gọi & ID để bật.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

    private var featureGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            feature("shield.lefthalf.filled", "Chặn spam", "Offline", .red)
            feature("person.text.rectangle.fill", "Caller ID", "Tích hợp sẵn", .orange)
            feature("magnifyingglass", "Tra cứu số", "Rủi ro 0–100", .blue)
            feature("lock.shield.fill", "Riêng tư", "Không App Group", .green)
        }
    }

    private func feature(_ icon: String, _ title: String, _ subtitle: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.title2).foregroundStyle(color)
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Công cụ").font(.headline)
            HStack(spacing: 10) {
                Button { selectedTab = 1 } label: {
                    Label("Tra cứu", systemImage: "magnifyingglass")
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

    private func refreshExtension() {
        isRefreshing = true
        Task {
            await viewModel.checkExtensionStatus()
            try? await Task.sleep(nanoseconds: 300_000_000)
            isRefreshing = false
        }
    }
}
