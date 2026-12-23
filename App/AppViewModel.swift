import Foundation
import SwiftUI
import UIKit
import CallKit
import Contacts

@MainActor
final class AppViewModel: ObservableObject {
    @Published var rules: [CallRule] = []
    @Published var wildcardPatterns: [WildcardPatternRule] = []
    @Published var packs: ProtectionPackState = ProtectionPackState()
    @Published var smsConfig: SMSFilterConfig = SMSFilterConfig()
    @Published var remoteFeeds: [RemoteFeed] = []
    @Published var lookupHistory: [LookupHistoryItem] = []
    @Published var diagnostics: SyncDiagnostics = SyncDiagnostics()
    @Published var syncPlan: CallKitChunkPlan = CallKitChunkPlan()

    @Published var extensionStatus: CXCallDirectoryManager.EnabledStatus = .unknown
    @Published var statusBannerText: String = "Đang kiểm tra trạng thái CallKit..."
    @Published var isSyncing: Bool = false
    @Published var isSyncingFeeds: Bool = false
    @Published var contactWhitelistCount: Int = 0
    @Published var toastMessage: String?

    private var rulesIndex: [PhoneNumberID: CallRule] = [:]
    private var contactNumbers: Set<PhoneNumberID> = []
    private var toastTask: Task<Void, Never>?
    private var chunkSyncTask: Task<Void, Never>?

    var hasPendingChunks: Bool {
        !syncPlan.isComplete && syncPlan.totalBlockingCount > syncPlan.loadedBlockingCount
    }

    var syncProgress: Double {
        syncPlan.progress
    }

    var syncProgressLabel: String {
        let loaded = syncPlan.loadedBlockingCount.formatted()
        let total = syncPlan.totalBlockingCount.formatted()
        let pct = Int((syncPlan.progress * 100.0).rounded())
        return "\(loaded) / \(total) số (\(pct)%)"
    }

    var protectionScore: Int {
        var score = 0
        if extensionStatus == .enabled { score += 35 }
        if packs.blockPrefix059 { score += 15 }
        if packs.blockPrefix028Spam || packs.blockAll028Full { score += 10 }
        if packs.block11DigitVoIPShield { score += 10 }
        if packs.verifiedHotlinesPack { score += 10 }
        if smsConfig.isEnabled { score += 10 }
        if packs.contactWhitelistEnabled || !rules.isEmpty || !wildcardPatterns.isEmpty { score += 10 }
        return min(100, score)
    }

    func bootstrap() async {
        let repo = RuleRepository.shared
        async let loadedRules = repo.loadUserRules()
        async let loadedPatterns = repo.loadWildcardPatterns()
        async let loadedPacks = repo.loadPackState()
        async let loadedFeeds = repo.loadFeeds()
        async let loadedHistory = repo.loadLookupHistory()

        let (r, wp, p, f, h) = await (loadedRules, loadedPatterns, loadedPacks, loadedFeeds, loadedHistory)
        rules = r
        wildcardPatterns = wp
        rebuildIndex()
        packs = p
        remoteFeeds = f
        lookupHistory = h
        smsConfig = SharedContainer.loadSMSConfig()
        diagnostics = SharedContainer.loadSyncDiagnostics()
        syncPlan = SharedContainer.loadSyncPlan()

        if packs.contactWhitelistEnabled {
            await refreshContactWhitelist(requestAccessIfNeeded: false)
        }

        await checkExtensionStatus()

        if !FileManager.default.fileExists(atPath: SharedContainer.callKitSyncPlanURL.path) {
            await compileAndReloadCallKit(silentIfDisabled: true)
        }
    }

    // MARK: - Rules & Wildcard Pattern Management

    func upsertRule(_ rule: CallRule) async {
        await mergeRules([rule])
    }

    func mergeRules(_ incoming: [CallRule]) async {
        guard !incoming.isEmpty else { return }
        var map = rulesIndex
        for item in incoming {
            map[item.number] = item
        }
        if map.count > SharedContainer.maxTotalRules {
            showToast("Vượt quá giới hạn \(SharedContainer.maxTotalRules.formatted()) số cá nhân. Hãy dùng Chặn Mẫu Wildcard cho dải lớn.")
            return
        }

        rules = map.values.sorted { $0.number < $1.number }
        rebuildIndex()
        _ = await RuleRepository.shared.saveUserRules(rules)
        await compileAndReloadCallKit(silentIfDisabled: false)
    }

    func deleteRules(numbers: Set<PhoneNumberID>) async {
        guard !numbers.isEmpty else { return }
        rules.removeAll { numbers.contains($0.number) }
        rebuildIndex()
        _ = await RuleRepository.shared.saveUserRules(rules)
        await compileAndReloadCallKit(silentIfDisabled: false)
    }

    func toggleRuleAction(_ rule: CallRule, to newAction: RuleAction) async {
        var updated = rule
        updated.action = newAction
        await upsertRule(updated)
    }

    func clearAllUserRules() async {
        rules = []
        rebuildIndex()
        _ = await RuleRepository.shared.saveUserRules([])
        await compileAndReloadCallKit(silentIfDisabled: false)
        showToast("Đã xóa toàn bộ danh sách số cá nhân.")
    }

    func addWildcardPattern(_ pattern: WildcardPatternRule) async {
        wildcardPatterns.removeAll { $0.startNumber == pattern.startNumber && $0.endNumber == pattern.endNumber }
        wildcardPatterns.insert(pattern, at: 0)
        await RuleRepository.shared.saveWildcardPatterns(wildcardPatterns)
        await compileAndReloadCallKit(silentIfDisabled: false)
        showToast("Đã thêm mẫu chặn \(pattern.name) (\(pattern.totalNumbers.formatted()) số).")
    }

    func toggleWildcardPattern(_ pattern: WildcardPatternRule) async {
        guard let idx = wildcardPatterns.firstIndex(where: { $0.id == pattern.id }) else { return }
        wildcardPatterns[idx].isEnabled.toggle()
        await RuleRepository.shared.saveWildcardPatterns(wildcardPatterns)
        await compileAndReloadCallKit(silentIfDisabled: true)
    }

    func deleteWildcardPattern(_ pattern: WildcardPatternRule) async {
        wildcardPatterns.removeAll { $0.id == pattern.id }
        await RuleRepository.shared.saveWildcardPatterns(wildcardPatterns)
        await compileAndReloadCallKit(silentIfDisabled: true)
    }

    // MARK: - Protection Packs & Contact Whitelist

    func updatePacks(_ newPacks: ProtectionPackState) async {
        let contactToggledOn = newPacks.contactWhitelistEnabled && !packs.contactWhitelistEnabled
        packs = newPacks

        if contactToggledOn {
            let granted = await refreshContactWhitelist(requestAccessIfNeeded: true)
            if !granted {
                packs.contactWhitelistEnabled = false
                showToast("Cần cấp quyền Danh bạ trong Cài đặt để bật Bảo vệ Danh bạ.")
            }
        }

        await RuleRepository.shared.savePackState(packs)
        await compileAndReloadCallKit(silentIfDisabled: true)
    }

    @discardableResult
    func refreshContactWhitelist(requestAccessIfNeeded: Bool) async -> Bool {
        let store = CNContactStore()
        let status = CNContactStore.authorizationStatus(for: .contacts)

        if status == .denied || status == .restricted {
            return false
        }

        if status == .notDetermined {
            guard requestAccessIfNeeded else { return false }
            let granted = await withCheckedContinuation { continuation in
                store.requestAccess(for: .contacts) { ok, _ in
                    continuation.resume(returning: ok)
                }
            }
            guard granted else { return false }
        }

        let extracted: Set<PhoneNumberID> = await Task.detached(priority: .userInitiated) {
            var set = Set<PhoneNumberID>()
            let keys: [CNKeyDescriptor] = [CNContactPhoneNumbersKey as CNKeyDescriptor]
            let request = CNContactFetchRequest(keysToFetch: keys)
            try? store.enumerateContacts(with: request) { contact, _ in
                for phone in contact.phoneNumbers {
                    if let normalized = PhoneNormalizer.normalize(phone.value.stringValue) {
                        set.insert(normalized)
                    }
                }
            }
            return set
        }.value

        contactNumbers = extracted
        contactWhitelistCount = extracted.count
        return true
    }

    // MARK: - Lookup & Risk Analysis

    func analyzePhone(_ raw: String, recordHistory: Bool = true) async -> PhoneAnalysis? {
        guard let result = PhoneRiskAnalyzer.analyze(
            rawInput: raw,
            rulesMap: rulesIndex,
            packs: packs,
            wildcardPatterns: wildcardPatterns
        ) else {
            return nil
        }

        if recordHistory {
            let summary = result.matchedRule?.label.isEmpty == false
                ? (result.matchedRule?.label ?? result.carrierOrRegion)
                : result.carrierOrRegion

            lookupHistory.removeAll { $0.normalizedNumber == result.normalizedNumber }
            lookupHistory.insert(
                LookupHistoryItem(
                    rawInput: result.formattedDisplay,
                    normalizedNumber: result.normalizedNumber,
                    riskScore: result.riskScore,
                    summary: summary
                ),
                at: 0
            )
            if lookupHistory.count > 40 {
                lookupHistory = Array(lookupHistory.prefix(40))
            }
            await RuleRepository.shared.saveLookupHistory(lookupHistory)
        }

        return result
    }

    func clearLookupHistory() async {
        lookupHistory = []
        await RuleRepository.shared.saveLookupHistory([])
    }

    // MARK: - SMS Filter Configuration

    func saveSMSConfig(_ config: SMSFilterConfig) {
        smsConfig = config
        SharedContainer.saveSMSConfig(config)
        showToast("Đã cập nhật bộ lọc tin nhắn SMS.")
    }

    // MARK: - Remote Community Feeds

    func addRemoteFeed(name: String, urlString: String, action: RuleAction) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanURL.isEmpty else { return }

        let feed = RemoteFeed(name: cleanName, urlString: cleanURL, defaultAction: action)
        remoteFeeds.append(feed)
        await RuleRepository.shared.saveFeeds(remoteFeeds)
        await syncRemoteFeed(feed)
    }

    func deleteRemoteFeed(_ feed: RemoteFeed) async {
        remoteFeeds.removeAll { $0.id == feed.id }
        await RuleRepository.shared.saveFeeds(remoteFeeds)

        let sourceTag = "feed:\(feed.id.uuidString)"
        rules.removeAll { $0.source == sourceTag }
        rebuildIndex()
        _ = await RuleRepository.shared.saveUserRules(rules)
        await compileAndReloadCallKit(silentIfDisabled: true)
    }

    func syncRemoteFeed(_ feed: RemoteFeed) async {
        isSyncingFeeds = true
        defer { isSyncingFeeds = false }

        do {
            let result = try await RuleRepository.shared.fetchRemoteFeed(feed)
            if let idx = remoteFeeds.firstIndex(where: { $0.id == feed.id }) {
                remoteFeeds[idx].lastSyncedAt = Date()
                remoteFeeds[idx].lastETag = result.newETag
                if !result.notModified {
                    remoteFeeds[idx].lastEntryCount = result.rules.count
                }
                await RuleRepository.shared.saveFeeds(remoteFeeds)
            }

            if result.notModified {
                showToast("Nguồn \"\(feed.name)\" đã ở bản mới nhất.")
                return
            }

            let sourceTag = "feed:\(feed.id.uuidString)"
            rules.removeAll { $0.source == sourceTag }
            rebuildIndex()
            await mergeRules(result.rules)
            showToast("Đã nạp \(result.rules.count.formatted()) số từ \"\(feed.name)\".")
        } catch {
            showToast("Lỗi tải nguồn: \(error.localizedDescription)")
        }
    }

    func syncAllRemoteFeeds() async {
        let enabled = remoteFeeds.filter(\.isEnabled)
        guard !enabled.isEmpty else { return }
        for feed in enabled {
            await syncRemoteFeed(feed)
        }
    }

    // MARK: - Chunked Incremental CallKit Sync (Handles 10M+ ranges smoothly)

    func compileAndReloadCallKit(silentIfDisabled: Bool) async {
        chunkSyncTask?.cancel()
        isSyncing = true

        do {
            let stats = try await RuleRepository.shared.compileCallKitBinaries(
                userRules: rules,
                wildcardPatterns: wildcardPatterns,
                packs: packs,
                contactWhitelist: contactNumbers
            )

            syncPlan = stats.plan
            var diag = SharedContainer.loadSyncDiagnostics()
            diag.identifiedCount = stats.identifiedCount
            diag.excludedContactsCount = stats.excludedContactsCount
            SharedContainer.saveSyncDiagnostics(diag)
            diagnostics = diag

            await runChunkedSyncLoop(silentIfDisabled: silentIfDisabled)
        } catch {
            isSyncing = false
            statusBannerText = "Lỗi biên dịch dữ liệu CallKit: \(error.localizedDescription)"
        }
    }

    func resumeChunkedSync() {
        guard !isSyncing, hasPendingChunks else { return }
        chunkSyncTask?.cancel()
        chunkSyncTask = Task {
            isSyncing = true
            await runChunkedSyncLoop(silentIfDisabled: false)
        }
    }

    func pauseChunkedSync() {
        chunkSyncTask?.cancel()
        chunkSyncTask = nil
        isSyncing = false
        UIApplication.shared.isIdleTimerDisabled = false
        showToast("Đã tạm dừng nạp CallKit ở mức \(syncProgressLabel).")
    }

    private func runChunkedSyncLoop(silentIfDisabled: Bool) async {
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            isSyncing = false
            UIApplication.shared.isIdleTimerDisabled = false
        }

        var safetyIterations = 0
        let maxIterations = 1200 // Tối đa 120 triệu số (1200 chunks x 100K)

        while !Task.isCancelled && safetyIterations < maxIterations {
            safetyIterations += 1
            do {
                try await reloadCallDirectoryExtension()
                syncPlan = SharedContainer.loadSyncPlan()
                diagnostics = SharedContainer.loadSyncDiagnostics()
                extensionStatus = .enabled

                if syncPlan.isComplete {
                    statusBannerText = "Hoàn tất đồng bộ \(syncPlan.totalBlockingCount.formatted()) số chặn · \(diagnostics.identifiedCount.formatted()) nhãn ID."
                    break
                } else {
                    statusBannerText = "Đang nạp CallKit: \(syncProgressLabel)..."
                }
            } catch let error as CXErrorCodeCallDirectoryManagerError {
                switch error.code {
                case .extensionDisabled:
                    extensionStatus = .disabled
                    statusBannerText = "Extension đang tắt. Bấm 'Mở Cài đặt' → bật Chặn Cuộc Gọi."
                    if !silentIfDisabled {
                        showToast("Hãy bật Chặn Cuộc Gọi trong Cài đặt iPhone.")
                    }
                case .noExtensionFound:
                    extensionStatus = .unknown
                    statusBannerText = "Không tìm thấy Extension (\(SharedContainer.callDirectoryExtensionBundleID))."
                default:
                    statusBannerText = "Lỗi CallKit: \(error.localizedDescription)"
                }
                break
            } catch {
                statusBannerText = "Lỗi đồng bộ: \(error.localizedDescription)"
                break
            }
        }
    }

    func checkExtensionStatus() async {
        syncPlan = SharedContainer.loadSyncPlan()
        diagnostics = SharedContainer.loadSyncDiagnostics()
        let status = await fetchExtensionEnabledStatus()
        extensionStatus = status
        switch status {
        case .enabled:
            if hasPendingChunks {
                statusBannerText = "Đã nạp \(syncProgressLabel). Bấm 'Tiếp tục nạp' để hoàn tất toàn bộ dải chặn."
            } else {
                statusBannerText = "Lá chắn đang bật · \(syncPlan.loadedBlockingCount.formatted()) chặn, \(diagnostics.identifiedCount.formatted()) nhận diện."
            }
        case .disabled:
            statusBannerText = "Chưa bật quyền CallKit. Bấm 'Mở Cài đặt' để kích hoạt ngay."
        default:
            statusBannerText = "Đang chờ xác nhận trạng thái Extension."
        }
    }

    func openCallBlockingSettings() {
        CXCallDirectoryManager.sharedInstance.openSettings { error in
            if error != nil {
                Task { @MainActor in
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        await UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    func openSMSActivation(recipient: String, body: String) {
        let encoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? body
        if let url = URL(string: "sms:\(recipient)&body=\(encoded)") {
            UIApplication.shared.open(url)
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    // MARK: - Private Async Wrappers

    private func rebuildIndex() {
        var map: [PhoneNumberID: CallRule] = [:]
        map.reserveCapacity(rules.count)
        for rule in rules {
            map[rule.number] = rule
        }
        rulesIndex = map
    }

    private func reloadCallDirectoryExtension() async throws {
        let extID = SharedContainer.callDirectoryExtensionBundleID
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            CXCallDirectoryManager.sharedInstance.reloadExtension(withIdentifier: extID) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private func fetchExtensionEnabledStatus() async -> CXCallDirectoryManager.EnabledStatus {
        let extID = SharedContainer.callDirectoryExtensionBundleID
        return await withCheckedContinuation { continuation in
            CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(withIdentifier: extID) { status, _ in
                continuation.resume(returning: status)
            }
        }
    }
}
