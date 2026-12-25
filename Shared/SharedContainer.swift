import Foundation

public enum SharedContainer {
    public static let maxTotalRules = 200_000
    public static let maxBatchRange = 20_000
    public static let requiredAppGroupID = "group.com.callblocker.app"

    public struct AppGroupResolution: Sendable, Equatable {
        public let groupID: String
        public let containerURL: URL?
        public let checkedCandidates: [String]
    }

    public static let appGroupResolution: AppGroupResolution = resolveAppGroup()

    public static var appGroupID: String {
        appGroupResolution.groupID
    }

    public static let callDirectoryExtensionBundleID: String = resolveCallDirectoryExtensionBundleID()

    public static var containerURL: URL? {
        appGroupResolution.containerURL
    }

    public static var isAppGroupAvailable: Bool {
        guard let url = containerURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
            || (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)) != nil
    }

    /// Trích xuất App Group và Team Prefix từ `embedded.mobileprovision` (hỗ trợ AltStore/SideStore/Sideloadly/ESign).
    public static func extractAppGroups(fromMobileProvisionData data: Data) -> (groups: [String], teamPrefixes: [String]) {
        guard let startTag = "<plist".data(using: .ascii),
              let endTag = "</plist>".data(using: .ascii),
              let startRange = data.range(of: startTag),
              let endRange = data.range(of: endTag, in: startRange.lowerBound..<data.endIndex) else {
            return ([], [])
        }
        let plistData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let rawPlist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let dict = rawPlist as? [String: Any] else {
            return ([], [])
        }
        let entitlements = dict["Entitlements"] as? [String: Any]
        let groups = (entitlements?["com.apple.security.application-groups"] as? [String]) ?? []
        let prefixes = (dict["ApplicationIdentifierPrefix"] as? [String]) ?? []
        return (groups, prefixes)
    }

    private static func resolveAppGroup() -> AppGroupResolution {
        let mainBundle = Bundle.main
        let isExtension = mainBundle.bundleURL.pathExtension == "appex"
        let containingAppURL: URL? = isExtension
            ? mainBundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            : nil
        let containingAppBundle = containingAppURL.flatMap { Bundle(url: $0) }

        let hostBundleID: String = {
            if let hostID = containingAppBundle?.bundleIdentifier, !hostID.isEmpty {
                return hostID
            }
            let current = mainBundle.bundleIdentifier ?? "com.callblocker.app"
            if isExtension, let dotIdx = current.lastIndex(of: ".") {
                return String(current[..<dotIdx])
            }
            return current
        }()

        var candidates: [String] = []
        var seen = Set<String>()
        func appendCandidate(_ raw: String?) {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  seen.insert(trimmed).inserted else { return }
            candidates.append(trimmed)
        }

        var teamPrefixes: [String] = []
        var profileGroups: [String] = []
        let profileURLs: [URL] = [
            containingAppURL?.appendingPathComponent("embedded.mobileprovision"),
            mainBundle.bundleURL.appendingPathComponent("embedded.mobileprovision")
        ].compactMap { $0 }

        for url in profileURLs {
            if let data = try? Data(contentsOf: url) {
                let extracted = extractAppGroups(fromMobileProvisionData: data)
                profileGroups.append(contentsOf: extracted.groups)
                teamPrefixes.append(contentsOf: extracted.teamPrefixes)
            }
        }
        for group in profileGroups.sorted() { appendCandidate(group) }

        for bundle in [containingAppBundle, mainBundle].compactMap({ $0 }) {
            if let altGroups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
                for group in altGroups.sorted() { appendCandidate(group) }
            }
        }

        appendCandidate("group.\(hostBundleID)")
        for bundle in [containingAppBundle, mainBundle].compactMap({ $0 }) {
            appendCandidate(bundle.object(forInfoDictionaryKey: "AppGroupID") as? String)
        }
        appendCandidate(requiredAppGroupID)

        for teamID in Set(teamPrefixes).sorted() where !teamID.isEmpty {
            appendCandidate("\(requiredAppGroupID).\(teamID)")
            appendCandidate("group.\(hostBundleID).\(teamID)")
        }

        for candidate in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return AppGroupResolution(groupID: candidate, containerURL: url, checkedCandidates: candidates)
            }
        }

        return AppGroupResolution(groupID: candidates.first ?? requiredAppGroupID, containerURL: nil, checkedCandidates: candidates)
    }

    /// Tự động dò Bundle ID thực tế của CallDirectoryExtension trong PlugIns (không bị lỗi khi ESign/AltStore đổi Bundle ID).
    private static func resolveCallDirectoryExtensionBundleID() -> String {
        if let plugInsURL = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(
               at: plugInsURL,
               includingPropertiesForKeys: nil,
               options: [.skipsHiddenFiles]
           ) {
            for url in items where url.pathExtension == "appex" {
                if let extBundle = Bundle(url: url),
                   let nsExt = extBundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                   (nsExt["NSExtensionPointIdentifier"] as? String) == "com.apple.callkit.call-directory",
                   let extID = extBundle.bundleIdentifier, !extID.isEmpty {
                    return extID
                }
            }
        }
        let baseID = Bundle.main.bundleIdentifier ?? "com.callblocker.app"
        return "\(baseID).CallBlockerExtension"
    }

    /// Fallback chỉ dành cho test/dev. App và extension không thể chia sẻ fallback này.
    public static var workingDirectoryURL: URL {
        if let groupURL = containerURL {
            return groupURL
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = fallback.appendingPathComponent("CallBlockerStore", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var rulesFileURL: URL { workingDirectoryURL.appendingPathComponent("call_rules_v3.json") }
    public static var legacyRulesFileURL: URL { workingDirectoryURL.appendingPathComponent("call_rules.json") }
    public static var callKitBlockBinURL: URL { workingDirectoryURL.appendingPathComponent("callkit_block.bin") }
    public static var callKitIdentifyBinURL: URL { workingDirectoryURL.appendingPathComponent("callkit_identify.bin") }
    public static var callKitSyncPlanURL: URL { workingDirectoryURL.appendingPathComponent("callkit_sync_plan.json") }
    public static var wildcardPatternsURL: URL { workingDirectoryURL.appendingPathComponent("wildcard_patterns.json") }
    public static var smsConfigFileURL: URL { workingDirectoryURL.appendingPathComponent("sms_config.json") }
    public static var packsStateFileURL: URL { workingDirectoryURL.appendingPathComponent("packs_state.json") }
    public static var feedsFileURL: URL { workingDirectoryURL.appendingPathComponent("remote_feeds.json") }
    public static var syncDiagnosticsFileURL: URL { workingDirectoryURL.appendingPathComponent("sync_diagnostics.json") }
    public static var lookupHistoryFileURL: URL { workingDirectoryURL.appendingPathComponent("lookup_history.json") }

    public static func loadSyncPlan(at url: URL? = nil) -> CallKitChunkPlan {
        let target = url ?? callKitSyncPlanURL
        guard let data = try? Data(contentsOf: target),
              let plan = try? JSONDecoder().decode(CallKitChunkPlan.self, from: data) else {
            return CallKitChunkPlan()
        }
        return plan
    }

    public static func saveSyncPlan(_ plan: CallKitChunkPlan, to url: URL? = nil) {
        let target = url ?? callKitSyncPlanURL
        guard let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: target, options: [.atomic])
    }

    public static func loadSMSConfig() -> SMSFilterConfig {
        guard let data = try? Data(contentsOf: smsConfigFileURL),
              let config = try? JSONDecoder().decode(SMSFilterConfig.self, from: data) else {
            return SMSFilterConfig()
        }
        return config
    }

    public static func saveSMSConfig(_ config: SMSFilterConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        try? data.write(to: smsConfigFileURL, options: [.atomic])
    }

    public static func loadSyncDiagnostics() -> SyncDiagnostics {
        guard let data = try? Data(contentsOf: syncDiagnosticsFileURL),
              let diag = try? JSONDecoder().decode(SyncDiagnostics.self, from: data) else {
            return SyncDiagnostics()
        }
        return diag
    }

    public static func saveSyncDiagnostics(_ diag: SyncDiagnostics) {
        guard let data = try? JSONEncoder().encode(diag) else { return }
        try? data.write(to: syncDiagnosticsFileURL, options: [.atomic])
    }

    public static func isNumberInBlockedRanges(_ target: PhoneNumberID, planURL: URL? = nil) -> Bool {
        let plan = loadSyncPlan(at: planURL)
        return isNumber(target, inSortedRanges: plan.ranges)
    }

    public static func isNumber(_ target: PhoneNumberID, inSortedRanges ranges: [NumberRange]) -> Bool {
        var low = 0
        var high = ranges.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let range = ranges[mid]
            if target < range.start { high = mid - 1 }
            else if target > range.end { low = mid + 1 }
            else { return true }
        }
        return false
    }

    public static func isNumberInBlockingBinary(_ target: PhoneNumberID, fileURL: URL? = nil) -> Bool {
        let url = fileURL ?? callKitBlockBinURL
        guard FileManager.default.fileExists(atPath: url.path),
              let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 8), header.count == 8 else { return false }
        var rawCount: UInt32 = 0
        header.withUnsafeBytes { buf in
            guard let base = buf.baseAddress else { return }
            memcpy(&rawCount, base.advanced(by: 4), 4)
        }
        let count = Int(UInt32(littleEndian: rawCount))
        guard count > 0 else { return false }
        var low = 0
        var high = count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            do {
                try handle.seek(toOffset: UInt64(8 + mid * 8))
                guard let bytes = try handle.read(upToCount: 8), bytes.count == 8 else { return false }
                var rawVal: Int64 = 0
                bytes.withUnsafeBytes { buf in
                    guard let base = buf.baseAddress else { return }
                    memcpy(&rawVal, base, 8)
                }
                let val = Int64(littleEndian: rawVal)
                if val == target { return true }
                if val < target { low = mid + 1 } else { high = mid - 1 }
            } catch { return false }
        }
        return false
    }

    public static func makeVietnamRange(localPrefix: String, localLength: Int) -> NumberRange? {
        let digits = localPrefix.filter { $0.isASCII && $0.isNumber }
        guard digits.hasPrefix("0"), digits.count <= localLength else { return nil }
        let missing = localLength - digits.count
        guard missing >= 0, missing <= 8 else { return nil }
        let e164Prefix = "84" + digits.dropFirst()
        guard let base = Int64(e164Prefix), base > 0 else { return nil }
        let span = PhoneNormalizer.powerOfTen(missing)
        return NumberRange(start: base * span, end: base * span + span - 1)
    }

    public static func prefix059Range() -> [NumberRange] { makeVietnamRange(localPrefix: "059", localLength: 10).map { [$0] } ?? [] }
    public static func prefix028SpamRanges() -> [NumberRange] {
        ["028730", "028888", "028999", "028710", "028445", "028567"].compactMap { makeVietnamRange(localPrefix: $0, localLength: 11) }
    }
    public static func prefix028FullRanges() -> [NumberRange] { makeVietnamRange(localPrefix: "028", localLength: 11).map { [$0] } ?? [] }
    public static func elevenDigitVoIPRanges() -> [NumberRange] {
        ["024730", "024888", "024999", "024710", "024445", "024567", "028730", "028888", "028999", "028710", "028445", "028567", "022888", "022999"].compactMap { makeVietnamRange(localPrefix: $0, localLength: 11) }
    }

    public static func verifiedVietnamHotlines() -> [CallRule] {
        let items: [(String, String, RuleCategory)] = [("1900545413", "Vietcombank CSKH", .bank), ("19009247", "BIDV CSKH", .bank), ("1900558868", "VietinBank CSKH", .bank), ("1900558818", "Agribank CSKH", .bank), ("1800588822", "Techcombank CSKH", .bank), ("1900545426", "MB Bank CSKH", .bank), ("1900545486", "ACB CSKH", .bank), ("1900545415", "VPBank CSKH", .bank), ("1900585885", "TPBank CSKH", .bank), ("1800585888", "Sacombank CSKH", .bank), ("1900545441", "MoMo CSKH", .bank), ("02899995555", "MoMo Tổng đài xác thực", .bank), ("1900545436", "ZaloPay CSKH", .bank), ("18008098", "Viettel CSKH", .government), ("18001091", "VinaPhone CSKH", .government), ("18001090", "MobiFone CSKH", .government), ("18001096", "Cổng DVC Quốc Gia", .government), ("19001221", "Shopee CSKH", .delivery), ("19006035", "Tiki CSKH", .delivery), ("19008095", "Viettel Post", .delivery), ("1900636677", "Giao Hàng Nhanh (GHN)", .delivery), ("19006092", "GHTK CSKH", .delivery)]
        return items.compactMap { raw, label, category in guard let num = PhoneNormalizer.normalize(raw) else { return nil }; return CallRule(number: num, action: .verified, label: label, category: category, source: "pack:verified_vn") }
    }

    public static func vietnamSpamPackRules() -> [CallRule] {
        let items: [(String, String, RuleAction, RuleCategory)] = [("02499950060", "Nháy máy / Spam tổng đài ảo", .block, .robocall), ("02499954266", "Nháy máy / Spam tổng đài ảo", .block, .robocall), ("0249997041", "Cảnh báo lừa đảo giả danh", .block, .scam), ("02499997044", "Cảnh báo lừa đảo giả danh", .block, .scam), ("02899964437", "Nháy máy / Telesale tự động", .identify, .robocall), ("02899964438", "Nháy máy / Telesale tự động", .identify, .robocall), ("02899964439", "Nháy máy / Telesale tự động", .identify, .robocall), ("02488860888", "Telesale / Quấy rối", .identify, .telesale), ("02888860888", "Telesale / Quấy rối", .identify, .telesale), ("19003439", "Cảnh báo đầu số 1900 tính phí cao", .identify, .scam), ("19004510", "Cảnh báo đầu số 1900 tính phí cao", .identify, .scam), ("19001199", "Cảnh báo đầu số 1900 rủi ro", .identify, .scam), ("19002191", "Cảnh báo đầu số 1900 rủi ro", .identify, .scam), ("19004562", "Cảnh báo đầu số 1900 rủi ro", .identify, .scam), ("19003440", "Cảnh báo đầu số 1900 rủi ro", .identify, .scam)]
        return items.compactMap { raw, label, action, category in guard let num = PhoneNormalizer.normalize(raw) else { return nil }; return CallRule(number: num, action: action, label: label, category: category, source: "pack:spam_vn") }
    }

    public static func internationalWangiriPackRules() -> [CallRule] {
        let items: [(String, String)] = [("+2245520001", "Wangiri Guinea (+224) — Không gọi lại"), ("+2327700001", "Wangiri Sierra Leone (+232) — Không gọi lại"), ("+2402220001", "Wangiri Equatorial Guinea (+240)"), ("+2527000001", "Wangiri Somalia (+252) — Không gọi lại"), ("+3736000001", "Wangiri Moldova (+373) — Không gọi lại"), ("+3752500001", "Wangiri Belarus (+375) — Không gọi lại"), ("+2162000001", "Wangiri Tunisia (+216) — Không gọi lại"), ("+2267000001", "Wangiri Burkina Faso (+226)")]
        return items.compactMap { raw, label in guard let num = PhoneNormalizer.normalize(raw) else { return nil }; return CallRule(number: num, action: .block, label: label, category: .scam, source: "pack:wangiri") }
    }
}
