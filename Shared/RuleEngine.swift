import Foundation

public enum RangeError: LocalizedError, Sendable {
    case invalidPrefix
    case prefixLongerThanTotal
    case rangeTooLarge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidPrefix:
            return "Đầu số không hợp lệ."
        case .prefixLongerThanTotal:
            return "Độ dài đầu số đang lớn hơn tổng độ dài số điện thoại."
        case .rangeTooLarge(let limit):
            return "Mỗi mẫu chỉ hỗ trợ tối đa \(limit.formatted()) số (tối đa 7 chữ số ẩn 'x')."
        }
    }
}

public enum FeedSyncError: LocalizedError, Sendable {
    case invalidURL
    case insecureProtocol
    case httpError(Int)
    case responseTooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Đường dẫn nguồn danh sách không hợp lệ."
        case .insecureProtocol: return "Chỉ hỗ trợ kết nối bảo mật HTTPS."
        case .httpError(let code): return "Máy chủ phản hồi lỗi HTTP \(code)."
        case .responseTooLarge: return "Tệp danh sách vượt quá giới hạn an toàn 5 MB."
        }
    }
}

// MARK: - Interval Algebra Engine (O(1) memory representation for 10M+ ranges)

public enum IntervalEngine {
    public static let maxWildcardDigits = 7 // 10,000,000 numbers per custom wildcard pattern

    /// Gộp các khoảng trùng lặp hoặc liền kề thành danh sách khoảng rời rạc, tăng dần tuyệt đối.
    public static func merge(_ ranges: [NumberRange]) -> [NumberRange] {
        guard !ranges.isEmpty else { return [] }
        let sorted = ranges.sorted { lhs, rhs in
            lhs.start != rhs.start ? lhs.start < rhs.start : lhs.end < rhs.end
        }

        var merged: [NumberRange] = []
        merged.reserveCapacity(sorted.count)
        var current = sorted[0]

        for next in sorted.dropFirst() {
            if next.start <= current.end + 1 {
                current = NumberRange(start: current.start, end: max(current.end, next.end))
            } else {
                merged.append(current)
                current = next
            }
        }
        merged.append(current)
        return merged
    }

    /// Tách (loại trừ) các số ngoại lệ (Danh bạ / Whitelist / Hotline Xác minh) khỏi tập khoảng chặn
    /// mà không cần bung mảng hàng chục triệu phần tử.
    public static func subtract(_ exclusions: Set<PhoneNumberID>, from mergedRanges: [NumberRange]) -> (ranges: [NumberRange], excludedCount: Int) {
        guard !exclusions.isEmpty, !mergedRanges.isEmpty else {
            return (mergedRanges, 0)
        }
        let sortedExclusions = exclusions.sorted()
        var result: [NumberRange] = []
        result.reserveCapacity(mergedRanges.count + min(sortedExclusions.count, 1024))

        var exIdx = 0
        var excludedCount = 0

        for range in mergedRanges {
            var curStart = range.start
            let rangeEnd = range.end

            while exIdx < sortedExclusions.count && sortedExclusions[exIdx] < curStart {
                exIdx += 1
            }

            while exIdx < sortedExclusions.count && sortedExclusions[exIdx] <= rangeEnd {
                let ex = sortedExclusions[exIdx]
                excludedCount += 1
                if ex > curStart {
                    result.append(NumberRange(start: curStart, end: ex - 1))
                }
                curStart = ex + 1
                exIdx += 1
            }

            if curStart <= rangeEnd {
                result.append(NumberRange(start: curStart, end: rangeEnd))
            }
        }

        return (result, excludedCount)
    }

    /// Xây dựng luật chặn Wildcard tùy chỉnh (VD: "059" độ dài 10 -> 10.000.000 số, chỉ tốn vài byte).
    public static func buildWildcardRule(
        name: String,
        rawPrefix: String,
        localLength: Int,
        category: RuleCategory = .robocall,
        defaultCountryCode: String = "84"
    ) -> Result<WildcardPatternRule, RangeError> {
        let rawDigits = rawPrefix.filter { $0.isASCII && $0.isNumber }
        guard !rawDigits.isEmpty else { return .failure(.invalidPrefix) }

        let missingDigits = localLength - rawDigits.count
        guard missingDigits >= 0 else { return .failure(.prefixLongerThanTotal) }
        guard missingDigits <= maxWildcardDigits else {
            return .failure(.rangeTooLarge(Int(PhoneNormalizer.powerOfTen(maxWildcardDigits))))
        }

        var normalizedPrefix = rawDigits
        if normalizedPrefix.hasPrefix("0") {
            normalizedPrefix = defaultCountryCode + normalizedPrefix.dropFirst()
        }

        guard let basePrefix = Int64(normalizedPrefix), basePrefix > 0 else {
            return .failure(.invalidPrefix)
        }

        let span = PhoneNormalizer.powerOfTen(missingDigits)
        let start = basePrefix * span
        let end = start + span - 1

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked = String(repeating: "x", count: missingDigits)
        let finalName = cleanName.isEmpty ? "Chặn mẫu \(rawDigits)\(masked)" : cleanName

        return .success(
            WildcardPatternRule(
                name: finalName,
                displayPrefix: rawDigits,
                localLength: localLength,
                startNumber: start,
                endNumber: end,
                isEnabled: true,
                category: category
            )
        )
    }

    /// Thực thi nạp 1 chunk (tối đa `plan.chunkSize` số) từ `CallKitChunkPlan` với bộ nhớ O(1).
    /// Dùng chung cho `CallDirectoryHandler` và Unit Tests để đảm bảo 0 sai sót.
    public static func consumeNextChunk(
        plan: inout CallKitChunkPlan,
        maxEntries: Int64? = nil,
        emit: (PhoneNumberID) -> Void
    ) -> Int64 {
        guard !plan.isComplete else { return 0 }
        let limit = maxEntries ?? plan.chunkSize
        var emitted: Int64 = 0

        var rIdx = plan.nextRangeIndex
        while rIdx < plan.ranges.count && emitted < limit {
            let range = plan.ranges[rIdx]
            var current = (rIdx == plan.nextRangeIndex && plan.nextNumber >= range.start)
                ? plan.nextNumber
                : range.start

            if current > range.end {
                rIdx += 1
                continue
            }

            let remainingInRange = range.end - current + 1
            let remainingBudget = limit - emitted
            let stepCount = min(remainingInRange, remainingBudget)
            let batchEnd = current + stepCount - 1

            while current <= batchEnd {
                let innerEnd = min(current + 4095, batchEnd)
                autoreleasepool {
                    while current <= innerEnd {
                        emit(current)
                        current += 1
                    }
                }
            }

            emitted += stepCount
            if batchEnd >= range.end {
                rIdx += 1
                plan.nextRangeIndex = rIdx
                plan.nextNumber = rIdx < plan.ranges.count ? plan.ranges[rIdx].start : 0
            } else {
                plan.nextRangeIndex = rIdx
                plan.nextNumber = batchEnd + 1
            }
        }

        plan.loadedBlockingCount += emitted
        if plan.nextRangeIndex >= plan.ranges.count {
            plan.isComplete = true
        }
        return emitted
    }

    public static let standaloneChunkSize: Int64 = 200_000

    /// Kế hoạch lá chắn mặc định tích hợp sẵn (059 toàn bộ + 028 Spam + 11 số VoIP + Spam/Wangiri, bảo vệ 22 tổng đài xác minh).
    /// Dùng chung cho chế độ ESign Lite (không cần App Group) và unit tests.
    public static func buildStandaloneDefaultPlan() -> CallKitChunkPlan {
        var rawRanges: [NumberRange] = []
        rawRanges.append(contentsOf: SharedContainer.prefix059Range())
        rawRanges.append(contentsOf: SharedContainer.prefix028SpamRanges())
        rawRanges.append(contentsOf: SharedContainer.elevenDigitVoIPRanges())

        for rule in SharedContainer.vietnamSpamPackRules() where rule.action == .block {
            rawRanges.append(NumberRange(start: rule.number, end: rule.number))
        }
        for rule in SharedContainer.internationalWangiriPackRules() where rule.action == .block {
            rawRanges.append(NumberRange(start: rule.number, end: rule.number))
        }

        let merged = merge(rawRanges)
        let verifiedSet = Set(SharedContainer.verifiedVietnamHotlines().map(\.number))
        let cleaned = subtract(verifiedSet, from: merged)
        let total = cleaned.ranges.reduce(Int64(0)) { $0 + $1.count }

        return CallKitChunkPlan(
            ranges: cleaned.ranges,
            chunkSize: standaloneChunkSize,
            needsReset: false,
            nextRangeIndex: 0,
            nextNumber: cleaned.ranges.first?.start ?? 0,
            loadedBlockingCount: 0,
            totalBlockingCount: total,
            identificationLoaded: false,
            isComplete: cleaned.ranges.isEmpty
        )
    }
}

/// Bộ phân tích rủi ro cuộc gọi (0–100) kết hợp dữ liệu cục bộ, khiên 059/028/11 số, nhà mạng và dấu hiệu VoIP/Wangiri.
public enum PhoneRiskAnalyzer {
    public static func analyze(
        rawInput: String,
        rulesMap: [PhoneNumberID: CallRule],
        packs: ProtectionPackState,
        wildcardPatterns: [WildcardPatternRule] = []
    ) -> PhoneAnalysis? {
        guard let normalized = PhoneNormalizer.normalize(rawInput) else { return nil }
        let telecom = PhoneNormalizer.inspectTelecom(normalized)
        let display = PhoneNormalizer.formatDisplay(normalized)

        var matched = rulesMap[normalized]
        if matched == nil {
            if packs.verifiedHotlinesPack,
               let verified = SharedContainer.verifiedVietnamHotlines().first(where: { $0.number == normalized }) {
                matched = verified
            } else if packs.vietnamVoIPSpamShield,
                      let spam = SharedContainer.vietnamSpamPackRules().first(where: { $0.number == normalized }) {
                matched = spam
            } else if packs.internationalWangiriShield,
                      let wangiri = SharedContainer.internationalWangiriPackRules().first(where: { $0.number == normalized }) {
                matched = wangiri
            }
        }

        var score = 15
        var reasons: [String] = []

        if let rule = matched {
            switch rule.action {
            case .verified:
                score = 0
                reasons.append("Số tổng đài chính thức đã xác minh: \(rule.label)")
            case .whitelist:
                score = 0
                reasons.append("Thuộc danh sách Ngoại lệ (luôn cho phép)")
            case .block:
                score = 95
                reasons.append("Đang nằm trong danh sách Chặn (\(rule.label.isEmpty ? rule.category.title : rule.label))")
            case .identify:
                score = 72
                reasons.append("Có nhãn Cảnh báo: \(rule.label.isEmpty ? rule.category.title : rule.label)")
            }
        }

        // Số chưa có luật hoặc chỉ có nhãn cảnh báo: vẫn kiểm tra các khiên chặn tự động để phản ánh đúng thực tế.
        if matched == nil || matched?.action == .identify {
            // Kiểm tra khớp các khiên đầu số tự động (059 / 028 / 11 số / Wildcard)
            let s = String(normalized)
            let localVN = s.hasPrefix("84") ? ("0" + s.dropFirst(2)) : s

            if packs.blockPrefix059 && SharedContainer.prefix059Range().contains(where: { $0.contains(normalized) }) {
                score = max(score, 92)
                reasons.append("Tự động chặn bởi Khiên đầu số 059 (10 số)")
            }
            if (packs.blockAll028Full && SharedContainer.prefix028FullRanges().contains(where: { $0.contains(normalized) }))
                || (packs.blockPrefix028Spam && SharedContainer.prefix028SpamRanges().contains(where: { $0.contains(normalized) })) {
                score = max(score, 90)
                reasons.append("Tự động chặn bởi Khiên đầu số 028 (11 số)")
            }
            if packs.block11DigitVoIPShield && SharedContainer.elevenDigitVoIPRanges().contains(where: { $0.contains(normalized) }) {
                score = max(score, 88)
                reasons.append("Tự động chặn bởi Khiên tổng đài ảo 11 số (024/028/022)")
            }
            if let customMatch = wildcardPatterns.first(where: { $0.isEnabled && $0.range.contains(normalized) }) {
                score = max(score, 92)
                reasons.append("Tự động chặn bởi mẫu Wildcard: \(customMatch.name)")
            }
            if localVN.hasPrefix("02") && localVN.count == 11 && score < 55 {
                score = max(score, 55)
                reasons.append("Số cố định 11 chữ số (02x) — lưu ý cuộc gọi nháy máy / quảng cáo")
            }
            if telecom.isHighRiskInternational {
                score = max(score, 88)
                reasons.append("Mã vùng quốc tế thường xuất hiện cuộc gọi nháy máy Wangiri / lừa đảo")
            }
            if telecom.isVoIP {
                score = max(score, 68)
                reasons.append("Đầu số tổng đài ảo VoIP — thường dùng cho telesale, gọi tự động AI")
            }
            if telecom.isHotline && s.hasPrefix("841900") {
                score = max(score, 58)
                reasons.append("Đầu số 1900 tính cước khi gọi lại — kiểm tra kỹ trước khi liên hệ")
            }
            if reasons.isEmpty {
                reasons.append("Chưa có báo cáo xấu trong cơ sở dữ liệu cục bộ")
            }
        }

        let level: RiskLevel
        switch score {
        case 0...10: level = .safe
        case 11...35: level = .neutral
        case 36...65: level = .caution
        case 66...84: level = .high
        default: level = .critical
        }

        return PhoneAnalysis(
            normalizedNumber: normalized,
            formattedDisplay: display,
            countryName: telecom.countryName,
            carrierOrRegion: telecom.carrierOrRegion,
            isVoIP: telecom.isVoIP,
            isHighRiskInternational: telecom.isHighRiskInternational,
            matchedRule: matched,
            riskScore: score,
            riskLevel: level,
            reasons: reasons
        )
    }
}

/// Quản lý dữ liệu thread-safe bằng Swift Concurrency (`actor`).
/// Biên dịch tập khoảng rời rạc + `CallKitChunkPlan` nạp tăng dần 100.000 số/chunk (< 4MB RAM).
public actor RuleRepository {
    public static let shared = RuleRepository()

    private let baseDirectory: URL?

    public init(baseDirectory: URL? = nil) {
        self.baseDirectory = baseDirectory
    }

    private var rulesURL: URL {
        baseDirectory?.appendingPathComponent("call_rules_v3.json") ?? SharedContainer.rulesFileURL
    }

    private var legacyRulesURL: URL {
        baseDirectory?.appendingPathComponent("call_rules.json") ?? SharedContainer.legacyRulesFileURL
    }

    private var blockBinURL: URL {
        baseDirectory?.appendingPathComponent("callkit_block.bin") ?? SharedContainer.callKitBlockBinURL
    }

    private var identifyBinURL: URL {
        baseDirectory?.appendingPathComponent("callkit_identify.bin") ?? SharedContainer.callKitIdentifyBinURL
    }

    private var syncPlanURL: URL {
        baseDirectory?.appendingPathComponent("callkit_sync_plan.json") ?? SharedContainer.callKitSyncPlanURL
    }

    private var wildcardPatternsURL: URL {
        baseDirectory?.appendingPathComponent("wildcard_patterns.json") ?? SharedContainer.wildcardPatternsURL
    }

    private var packsURL: URL {
        baseDirectory?.appendingPathComponent("packs_state.json") ?? SharedContainer.packsStateFileURL
    }

    private var feedsURL: URL {
        baseDirectory?.appendingPathComponent("remote_feeds.json") ?? SharedContainer.feedsFileURL
    }

    private var historyURL: URL {
        baseDirectory?.appendingPathComponent("lookup_history.json") ?? SharedContainer.lookupHistoryFileURL
    }

    // MARK: - Load & Save

    public func loadUserRules() -> [CallRule] {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: rulesURL),
           let decoded = try? decoder.decode([CallRule].self, from: data) {
            return deduplicateAndSort(decoded)
        }
        if let legacyData = try? Data(contentsOf: legacyRulesURL) {
            struct LegacyRule: Decodable {
                let number: Int64
                let action: String
                let label: String
            }
            if let legacy = try? decoder.decode([LegacyRule].self, from: legacyData) {
                let migrated = legacy.map { item in
                    CallRule(
                        number: item.number,
                        action: RuleAction(rawValue: item.action) ?? .block,
                        label: item.label,
                        category: .spam,
                        source: "migrated_v2"
                    )
                }
                let sorted = deduplicateAndSort(migrated)
                _ = saveUserRules(sorted)
                return sorted
            }
        }
        return []
    }

    @discardableResult
    public func saveUserRules(_ rules: [CallRule]) -> Bool {
        let sorted = deduplicateAndSort(rules)
        guard let data = try? JSONEncoder().encode(sorted) else { return false }
        do {
            try data.write(to: rulesURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    public func loadWildcardPatterns() -> [WildcardPatternRule] {
        guard let data = try? Data(contentsOf: wildcardPatternsURL),
              let decoded = try? JSONDecoder().decode([WildcardPatternRule].self, from: data) else {
            return []
        }
        return decoded
    }

    public func saveWildcardPatterns(_ patterns: [WildcardPatternRule]) {
        if let data = try? JSONEncoder().encode(patterns) {
            try? data.write(to: wildcardPatternsURL, options: [.atomic])
        }
    }

    public func loadPackState() -> ProtectionPackState {
        guard let data = try? Data(contentsOf: packsURL),
              let state = try? JSONDecoder().decode(ProtectionPackState.self, from: data) else {
            return ProtectionPackState()
        }
        return state
    }

    public func savePackState(_ state: ProtectionPackState) {
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: packsURL, options: [.atomic])
        }
    }

    public func loadFeeds() -> [RemoteFeed] {
        guard let data = try? Data(contentsOf: feedsURL),
              let feeds = try? JSONDecoder().decode([RemoteFeed].self, from: data) else {
            return []
        }
        return feeds
    }

    public func saveFeeds(_ feeds: [RemoteFeed]) {
        if let data = try? JSONEncoder().encode(feeds) {
            try? data.write(to: feedsURL, options: [.atomic])
        }
    }

    public func loadLookupHistory() -> [LookupHistoryItem] {
        guard let data = try? Data(contentsOf: historyURL),
              let items = try? JSONDecoder().decode([LookupHistoryItem].self, from: data) else {
            return []
        }
        return items
    }

    public func saveLookupHistory(_ items: [LookupHistoryItem]) {
        let trimmed = Array(items.prefix(40))
        if let data = try? JSONEncoder().encode(trimmed) {
            try? data.write(to: historyURL, options: [.atomic])
        }
    }

    // MARK: - Compile CallKit Sync Plan (Intervals + Chunked Streaming)

    public struct CompiledCallKitStats: Sendable, Equatable {
        public let blockedCount: Int
        public let identifiedCount: Int
        public let excludedContactsCount: Int
        public let plan: CallKitChunkPlan
    }

    /// Hợp nhất luật cá nhân + gói khiên + dải đầu số (059 / 028 / 11 số / Wildcard),
    /// tách danh bạ & hotline xác minh khỏi khoảng chặn, rồi lưu `CallKitChunkPlan` siêu nhẹ.
    public func compileCallKitBinaries(
        userRules: [CallRule],
        wildcardPatterns: [WildcardPatternRule] = [],
        packs: ProtectionPackState,
        contactWhitelist: Set<PhoneNumberID>
    ) throws -> CompiledCallKitStats {
        var merged: [PhoneNumberID: CallRule] = [:]
        merged.reserveCapacity(userRules.count + 64)

        if packs.vietnamVoIPSpamShield {
            for rule in SharedContainer.vietnamSpamPackRules() {
                merged[rule.number] = rule
            }
        }
        if packs.internationalWangiriShield {
            for rule in SharedContainer.internationalWangiriPackRules() {
                merged[rule.number] = rule
            }
        }
        if packs.verifiedHotlinesPack {
            for rule in SharedContainer.verifiedVietnamHotlines() {
                merged[rule.number] = rule
            }
        }
        for rule in userRules {
            merged[rule.number] = rule
        }

        var rawRanges: [NumberRange] = []
        var individualBlocked: [PhoneNumberID] = []
        var identificationEntries: [(PhoneNumberID, String)] = []
        var exclusions = Set<PhoneNumberID>()

        if packs.contactWhitelistEnabled {
            exclusions.formUnion(contactWhitelist)
        }

        let sortedRules = merged.values.sorted { $0.number < $1.number }
        for rule in sortedRules {
            switch rule.action {
            case .whitelist:
                exclusions.insert(rule.number)
            case .verified:
                // Luôn bảo vệ hotline chính thức (VD: MoMo 028 9999 5555) khỏi bị chặn nhầm bởi dải 028999
                exclusions.insert(rule.number)
                identificationEntries.append((rule.number, rule.formattedCallKitLabel))
            case .identify:
                identificationEntries.append((rule.number, rule.formattedCallKitLabel))
            case .block:
                if !(packs.contactWhitelistEnabled && contactWhitelist.contains(rule.number)) {
                    individualBlocked.append(rule.number)
                    rawRanges.append(NumberRange(start: rule.number, end: rule.number))
                }
            }
        }

        // Gộp các dải khiên tự động (059, 028, 11 số VoIP, và Wildcard tùy chỉnh)
        if packs.blockPrefix059 {
            rawRanges.append(contentsOf: SharedContainer.prefix059Range())
        }
        if packs.blockAll028Full {
            rawRanges.append(contentsOf: SharedContainer.prefix028FullRanges())
        } else if packs.blockPrefix028Spam {
            rawRanges.append(contentsOf: SharedContainer.prefix028SpamRanges())
        }
        if packs.block11DigitVoIPShield {
            rawRanges.append(contentsOf: SharedContainer.elevenDigitVoIPRanges())
        }
        for pattern in wildcardPatterns where pattern.isEnabled {
            rawRanges.append(pattern.range)
        }

        let mergedRanges = IntervalEngine.merge(rawRanges)
        let subtracted = IntervalEngine.subtract(exclusions, from: mergedRanges)
        let finalRanges = subtracted.ranges

        let totalBlocked64 = finalRanges.reduce(Int64(0)) { $0 + $1.count }
        let existingPlan = SharedContainer.loadSyncPlan(at: syncPlanURL)

        let newPlan = CallKitChunkPlan(
            planVersion: existingPlan.planVersion &+ 1,
            ranges: finalRanges,
            chunkSize: 100_000,
            needsReset: true,
            nextRangeIndex: 0,
            nextNumber: finalRanges.first?.start ?? 0,
            loadedBlockingCount: 0,
            totalBlockingCount: totalBlocked64,
            identificationLoaded: false,
            isComplete: finalRanges.isEmpty && identificationEntries.isEmpty
        )

        SharedContainer.saveSyncPlan(newPlan, to: syncPlanURL)
        try BinaryCallKitCodec.writeBlockingFile(numbers: individualBlocked, to: blockBinURL)
        try BinaryCallKitCodec.writeIdentificationFile(entries: identificationEntries, to: identifyBinURL)

        return CompiledCallKitStats(
            blockedCount: Int(totalBlocked64),
            identifiedCount: identificationEntries.count,
            excludedContactsCount: subtracted.excludedCount,
            plan: newPlan
        )
    }

    // MARK: - Range Generator & Bulk Parsing

    public nonisolated static func generateRange(
        rawPrefix: String,
        totalLength: Int,
        action: RuleAction,
        label: String,
        category: RuleCategory = .robocall,
        defaultCountryCode: String = "84"
    ) -> Result<[CallRule], RangeError> {
        let rawDigits = rawPrefix.filter { $0.isASCII && $0.isNumber }
        guard !rawDigits.isEmpty else { return .failure(.invalidPrefix) }

        let missingDigits = totalLength - rawDigits.count
        guard missingDigits >= 0 else { return .failure(.prefixLongerThanTotal) }
        guard missingDigits <= 4 else { return .failure(.rangeTooLarge(SharedContainer.maxBatchRange)) }

        var normalizedPrefix = rawDigits
        if normalizedPrefix.hasPrefix("0") {
            normalizedPrefix = defaultCountryCode + normalizedPrefix.dropFirst()
        }

        guard let basePrefix = Int64(normalizedPrefix), basePrefix > 0 else {
            return .failure(.invalidPrefix)
        }

        let multiplier = PhoneNormalizer.powerOfTen(missingDigits)
        let count = Int(multiplier)
        guard count <= SharedContainer.maxBatchRange else {
            return .failure(.rangeTooLarge(SharedContainer.maxBatchRange))
        }

        let start = basePrefix * multiplier
        var result: [CallRule] = []
        result.reserveCapacity(count)
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)

        for offset in 0..<multiplier {
            result.append(
                CallRule(
                    number: start + offset,
                    action: action,
                    label: cleanLabel,
                    category: category,
                    source: "range:\(rawDigits)"
                )
            )
        }
        return .success(result)
    }

    public nonisolated static func parseBulkInput(
        _ text: String,
        defaultAction: RuleAction,
        defaultLabel: String,
        defaultCategory: RuleCategory = .spam,
        source: String = "import"
    ) -> [CallRule] {
        let trimmedAll = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { return [] }

        if trimmedAll.hasPrefix("["), let data = trimmedAll.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([CallRule].self, from: data) {
            return decoded
        }

        var parsed: [CallRule] = []
        let lines = trimmedAll.components(separatedBy: .newlines)
        let cleanDefaultLabel = defaultLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("//") else { continue }

            let parts = trimmed.split(whereSeparator: { $0 == "," || $0 == "|" || $0 == ";" || $0 == "\t" })
            guard let rawPhone = parts.first,
                  let number = PhoneNormalizer.normalize(String(rawPhone)) else { continue }

            let customLabel = parts.count > 1
                ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                : cleanDefaultLabel

            var resolvedAction = defaultAction
            if parts.count > 2 {
                let rawAction = parts[2].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let parsedAction = RuleAction(rawValue: rawAction) {
                    resolvedAction = parsedAction
                }
            }

            parsed.append(
                CallRule(
                    number: number,
                    action: resolvedAction,
                    label: customLabel,
                    category: defaultCategory,
                    source: source
                )
            )
        }
        return parsed
    }

    public nonisolated static func exportCSV(from rules: [CallRule]) -> String {
        var lines: [String] = ["# CallBlocker Pro Export (phone,label,action)"]
        lines.reserveCapacity(rules.count + 1)
        for rule in rules {
            let safeLabel = rule.label.replacingOccurrences(of: ",", with: " ")
            lines.append("+\(rule.number),\(safeLabel),\(rule.action.rawValue)")
        }
        return lines.joined(separator: "\n")
    }

    public nonisolated static func exportJSON(from rules: [CallRule]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(rules),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }

    // MARK: - Remote HTTPS Community Blocklist Feed

    public func fetchRemoteFeed(_ feed: RemoteFeed) async throws -> (rules: [CallRule], newETag: String?, notModified: Bool) {
        guard let url = URL(string: feed.urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw FeedSyncError.invalidURL
        }
        guard url.scheme?.lowercased() == "https" else {
            throw FeedSyncError.insecureProtocol
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("CallBlockerPro-iOS/3.0", forHTTPHeaderField: "User-Agent")
        if let etag = feed.lastETag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FeedSyncError.httpError(0)
        }
        if http.statusCode == 304 {
            return ([], feed.lastETag, true)
        }
        guard (200...299).contains(http.statusCode) else {
            throw FeedSyncError.httpError(http.statusCode)
        }
        guard data.count <= 5 * 1024 * 1024 else {
            throw FeedSyncError.responseTooLarge
        }

        let text = String(decoding: data, as: UTF8.self)
        let parsed = Self.parseBulkInput(
            text,
            defaultAction: feed.defaultAction,
            defaultLabel: feed.name,
            defaultCategory: .spam,
            source: "feed:\(feed.id.uuidString)"
        )
        let etag = http.value(forHTTPHeaderField: "ETag")
        return (parsed, etag, false)
    }

    private func deduplicateAndSort(_ rules: [CallRule]) -> [CallRule] {
        var uniqueMap: [PhoneNumberID: CallRule] = [:]
        uniqueMap.reserveCapacity(rules.count)
        for rule in rules {
            uniqueMap[rule.number] = rule
        }
        return uniqueMap.values.sorted { $0.number < $1.number }
    }
}
