import SwiftUI

private enum RuleFilterTab: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case block = "Chặn"
    case identify = "Cảnh báo"
    case verified = "Xác minh"
    case whitelist = "Ngoại lệ"
    var id: String { rawValue }
}

struct RulesListView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    @State private var inputPhone = ""
    @State private var inputLabel = ""
    @State private var selectedAction: RuleAction = .block
    @State private var selectedCategory: RuleCategory = .spam

    @State private var searchText = ""
    @State private var filter: RuleFilterTab = .all
    @State private var displayedRules: [CallRule] = []
    @State private var totalFilteredCount: Int = 0
    @State private var filterTask: Task<Void, Never>?

    @State private var showRangeSheet = false
    @State private var showBulkSheet = false
    @State private var showClearAlert = false

    private let displayLimit = 400

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                quickAddPanel
                filterBar
                rulesList
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Danh Sách Số")
            .searchable(text: $searchText, prompt: "Tìm số điện thoại hoặc nhãn...")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        Task { await viewModel.compileAndReloadCallKit(silentIfDisabled: false) }
                    } label: {
                        if viewModel.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(viewModel.isSyncing)

                    Menu {
                        Button("Chặn theo dải đầu số...", systemImage: "number.square") {
                            showRangeSheet = true
                        }
                        Button("Nhập / Xuất file & Clipboard...", systemImage: "square.and.arrow.down.on.square") {
                            showBulkSheet = true
                        }
                        Divider()
                        Button("Xóa toàn bộ danh sách cá nhân", systemImage: "trash", role: .destructive) {
                            showClearAlert = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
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
            .alert("Xóa toàn bộ \(viewModel.rules.count.formatted()) số cá nhân?", isPresented: $showClearAlert) {
                Button("Hủy", role: .cancel) {}
                Button("Xóa hết", role: .destructive) {
                    Task { await viewModel.clearAllUserRules() }
                }
            } message: {
                Text("Các gói khiên bảo vệ mặc định vẫn được giữ nguyên nếu đang bật.")
            }
            .onAppear { scheduleFilterUpdate(immediate: true) }
            .onChange(of: viewModel.rules) { _ in scheduleFilterUpdate(immediate: true) }
            .onChange(of: filter) { _ in scheduleFilterUpdate(immediate: true) }
            .onChange(of: searchText) { _ in scheduleFilterUpdate(immediate: false) }
        }
    }

    private var quickAddPanel: some View {
        VStack(spacing: 8) {
            Picker("Chế độ", selection: $selectedAction) {
                ForEach(RuleAction.allCases) { action in
                    Text(action.title).tag(action)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 8) {
                TextField("Nhập số (VD: 0912345678)", text: $inputPhone)
                    .keyboardType(.phonePad)
                    .textFieldStyle(.roundedBorder)

                Button(selectedAction.title) {
                    addSingleRule()
                }
                .buttonStyle(.borderedProminent)
                .tint(colorForAction(selectedAction))
                .disabled(inputPhone.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            HStack(spacing: 8) {
                TextField("Nhãn hiển thị (VD: Telesale, Lừa đảo...)", text: $inputLabel)
                    .textFieldStyle(.roundedBorder)

                Picker("Loại", selection: $selectedCategory) {
                    ForEach(RuleCategory.allCases) { cat in
                        Text(cat.title).tag(cat)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RuleFilterTab.allCases) { tab in
                    Button {
                        filter = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(filter == tab ? Color.blue : Color(.secondarySystemGroupedBackground))
                            .foregroundStyle(filter == tab ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }

    private var rulesList: some View {
        List {
            Section {
                if displayedRules.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "shield.slash")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(searchText.isEmpty ? "Chưa có số nào trong mục này" : "Không tìm thấy kết quả khớp \"\(searchText)\"")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(displayedRules) { rule in
                        ruleRow(rule)
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    let next: RuleAction = rule.action == .block ? .identify : .block
                                    Task { await viewModel.toggleRuleAction(rule, to: next) }
                                } label: {
                                    Label(
                                        rule.action == .block ? "Cảnh báo" : "Chặn",
                                        systemImage: rule.action == .block ? "exclamationmark.triangle" : "hand.raised"
                                    )
                                }
                                .tint(rule.action == .block ? .orange : .red)
                            }
                    }
                    .onDelete(perform: deleteRows)
                }
            } header: {
                Text("Cá nhân: \(viewModel.rules.count.formatted()) số · Đang lọc: \(totalFilteredCount.formatted())")
            } footer: {
                if totalFilteredCount > displayLimit {
                    Text("Hiển thị \(displayLimit)/\(totalFilteredCount.formatted()) số đầu tiên để giữ tốc độ 120Hz. Dùng thanh tìm kiếm phía trên để tra cứu chính xác.")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func ruleRow(_ rule: CallRule) -> some View {
        HStack(spacing: 10) {
            Image(systemName: rule.action.systemImage)
                .foregroundStyle(colorForAction(rule.action))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(PhoneNormalizer.formatDisplay(rule.number))
                    .font(.system(.body, design: .monospaced).weight(.medium))
                Text(rule.label.isEmpty ? rule.category.title : rule.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(rule.action.title)
                .font(.caption2.bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(colorForAction(rule.action).opacity(0.15))
                .foregroundStyle(colorForAction(rule.action))
                .clipShape(Capsule())
        }
    }

    // MARK: - Actions & Async Filtering

    private func addSingleRule() {
        guard let normalized = PhoneNormalizer.normalize(inputPhone) else {
            viewModel.showToast("Số điện thoại không hợp lệ (cần 7–15 chữ số).")
            return
        }
        let rule = CallRule(
            number: normalized,
            action: selectedAction,
            label: inputLabel.trimmingCharacters(in: .whitespacesAndNewlines),
            category: selectedCategory,
            source: "manual"
        )
        inputPhone = ""
        inputLabel = ""
        Task { await viewModel.upsertRule(rule) }
    }

    private func deleteRows(at offsets: IndexSet) {
        let toDelete = Set(offsets.compactMap { idx -> PhoneNumberID? in
            guard idx < displayedRules.count else { return nil }
            return displayedRules[idx].number
        })
        Task { await viewModel.deleteRules(numbers: toDelete) }
    }

    private func scheduleFilterUpdate(immediate: Bool) {
        filterTask?.cancel()
        let snapshot = viewModel.rules
        let activeFilter = filter
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digitsQuery = query.filter { $0.isNumber }
        let limit = displayLimit

        filterTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if Task.isCancelled { return }
            }

            let computed: ([CallRule], Int) = await Task.detached(priority: .userInitiated) {
                var matched: [CallRule] = []
                matched.reserveCapacity(min(snapshot.count, limit))
                var total = 0

                for rule in snapshot {
                    let passesTab: Bool
                    switch activeFilter {
                    case .all: passesTab = true
                    case .block: passesTab = (rule.action == .block)
                    case .identify: passesTab = (rule.action == .identify)
                    case .verified: passesTab = (rule.action == .verified)
                    case .whitelist: passesTab = (rule.action == .whitelist)
                    }
                    guard passesTab else { continue }

                    if !query.isEmpty {
                        let numStr = String(rule.number)
                        let localStr = numStr.hasPrefix("84") ? "0" + numStr.dropFirst(2) : numStr
                        let matchesNumber = !digitsQuery.isEmpty && (numStr.contains(digitsQuery) || localStr.contains(digitsQuery))
                        let matchesLabel = rule.label.lowercased().contains(query) || rule.category.title.lowercased().contains(query)
                        guard matchesNumber || matchesLabel else { continue }
                    }

                    total += 1
                    if matched.count < limit {
                        matched.append(rule)
                    }
                }
                return (matched, total)
            }.value

            if !Task.isCancelled {
                displayedRules = computed.0
                totalFilteredCount = computed.1
            }
        }
    }

    private func colorForAction(_ action: RuleAction) -> Color {
        switch action {
        case .block: return .red
        case .identify: return .orange
        case .verified: return .green
        case .whitelist: return .blue
        }
    }
}
