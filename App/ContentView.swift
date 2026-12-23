import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                DashboardView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("Bảo vệ", systemImage: "shield.lefthalf.filled")
                    }
                    .tag(0)

                LookupView()
                    .tabItem {
                        Label("Tra cứu", systemImage: "magnifyingglass.circle.fill")
                    }
                    .tag(1)

                RulesListView()
                    .tabItem {
                        Label("Danh sách", systemImage: "list.bullet.rectangle.portrait")
                    }
                    .tag(2)

                SMSAndSettingsView()
                    .tabItem {
                        Label("SMS & Cài đặt", systemImage: "message.badge.filled.fill")
                    }
                    .tag(3)
            }
            .tint(.blue)

            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.84))
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.toastMessage)
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                Task {
                    await viewModel.checkExtensionStatus()
                }
            }
        }
    }
}
