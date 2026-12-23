import Foundation

public typealias PhoneNumberID = Int64

public enum RuleAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case block = "block"
    case identify = "identify"
    case verified = "verified"
    case whitelist = "whitelist"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .block: return "Chặn"
        case .identify: return "Cảnh báo"
        case .verified: return "Xác minh"
        case .whitelist: return "Ngoại lệ"
        }
    }

    public var systemImage: String {
        switch self {
        case .block: return "hand.raised.fill"
        case .identify: return "exclamationmark.triangle.fill"
        case .verified: return "checkmark.seal.fill"
        case .whitelist: return "heart.circle.fill"
        }
    }
}

public enum RuleCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case scam = "scam"
    case telesale = "telesale"
    case robocall = "robocall"
    case debt = "debt"
    case spam = "spam"
    case bank = "bank"
    case delivery = "delivery"
    case government = "government"
    case personal = "personal"
    case other = "other"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .scam: return "Lừa đảo"
        case .telesale: return "Telesale / Quảng cáo"
        case .robocall: return "Tổng đài ảo / Nháy máy"
        case .debt: return "Đòi nợ / Tài chính"
        case .spam: return "Số rác"
        case .bank: return "Ngân hàng / Ví"
        case .delivery: return "Giao hàng"
        case .government: return "Cơ quan nhà nước"
        case .personal: return "Cá nhân"
        case .other: return "Khác"
        }
    }

    public var badgePrefix: String {
        switch self {
        case .scam: return "⚠ Lừa đảo:"
        case .telesale: return "📢 Quảng cáo:"
        case .robocall: return "🤖 Tổng đài ảo:"
        case .debt: return "💸 Tài chính:"
        case .spam: return "🚫 Spam:"
        case .bank: return "✓"
        case .delivery: return "📦"
        case .government: return "🏛"
        case .personal: return "★"
        case .other: return ""
        }
    }
}

public struct CallRule: Codable, Identifiable, Hashable, Sendable {
    public let number: PhoneNumberID
    public var action: RuleAction
    public var label: String
    public var category: RuleCategory
    public var source: String
    public var createdAt: Date

    public var id: PhoneNumberID { number }

    public init(
        number: PhoneNumberID,
        action: RuleAction,
        label: String,
        category: RuleCategory = .spam,
        source: String = "manual",
        createdAt: Date = Date()
    ) {
        self.number = number
        self.action = action
        self.label = label
        self.category = category
        self.source = source
        self.createdAt = createdAt
    }

    public var formattedCallKitLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? category.title : trimmed
        let prefix = category.badgePrefix
        if action == .verified {
            return base.hasPrefix("✓") ? base : "✓ \(base)"
        }
        if prefix.isEmpty || base.hasPrefix(prefix) || base.hasPrefix("⚠") || base.hasPrefix("✓") {
            return base
        }
        return "\(prefix) \(base)"
    }
}

public struct ProtectionPackState: Codable, Equatable, Sendable {
    public var vietnamVoIPSpamShield: Bool = true
    public var internationalWangiriShield: Bool = true
    public var verifiedHotlinesPack: Bool = true
    public var contactWhitelistEnabled: Bool = false
    /// Tự động chặn toàn bộ đầu 059 (10 số · 10.000.000 số Gmobile) qua Chunked CallKit
    public var blockPrefix059: Bool = true
    /// Tự động chặn các dải tổng đài ảo / spam đầu 028 (11 số · 600.000 số)
    public var blockPrefix028Spam: Bool = true
    /// Tự động chặn toàn bộ các dải 11 số tổng đài ảo toàn quốc (024/028/022 VoIP · 1.200.000 số)
    public var block11DigitVoIPShield: Bool = true
    /// Chặn toàn bộ 11 số đầu 028 (10 phân vùng 0280..0289 = 100 triệu số — cảnh báo tốn dung lượng iOS)
    public var blockAll028Full: Bool = false

    public init(
        vietnamVoIPSpamShield: Bool = true,
        internationalWangiriShield: Bool = true,
        verifiedHotlinesPack: Bool = true,
        contactWhitelistEnabled: Bool = false,
        blockPrefix059: Bool = true,
        blockPrefix028Spam: Bool = true,
        block11DigitVoIPShield: Bool = true,
        blockAll028Full: Bool = false
    ) {
        self.vietnamVoIPSpamShield = vietnamVoIPSpamShield
        self.internationalWangiriShield = internationalWangiriShield
        self.verifiedHotlinesPack = verifiedHotlinesPack
        self.contactWhitelistEnabled = contactWhitelistEnabled
        self.blockPrefix059 = blockPrefix059
        self.blockPrefix028Spam = blockPrefix028Spam
        self.block11DigitVoIPShield = block11DigitVoIPShield
        self.blockAll028Full = blockAll028Full
    }
}

/// Khoảng số nguyên đóng [start, end] (inclusive) dùng cho nén O(1) hàng chục triệu số CallKit.
public struct NumberRange: Codable, Equatable, Hashable, Sendable {
    public let start: PhoneNumberID
    public let end: PhoneNumberID

    public var count: Int64 {
        end >= start ? (end - start + 1) : 0
    }

    public init(start: PhoneNumberID, end: PhoneNumberID) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    public func contains(_ value: PhoneNumberID) -> Bool {
        value >= start && value <= end
    }
}

/// Luật chặn theo mẫu đầu số / wildcard (VD: 059xxxxxxx = 10 triệu số chỉ tốn vài byte cấu hình).
public struct WildcardPatternRule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Đầu số hiển thị cục bộ (VD: "059", "028888", "024730")
    public var displayPrefix: String
    /// Tổng số chữ số ở dạng nội địa (VD: 10 cho di động 059, 11 cho cố định 028/024)
    public var localLength: Int
    public var startNumber: PhoneNumberID
    public var endNumber: PhoneNumberID
    public var isEnabled: Bool
    public var category: RuleCategory

    public var totalNumbers: Int64 {
        endNumber >= startNumber ? (endNumber - startNumber + 1) : 0
    }

    public var range: NumberRange {
        NumberRange(start: startNumber, end: endNumber)
    }

    public init(
        id: UUID = UUID(),
        name: String,
        displayPrefix: String,
        localLength: Int,
        startNumber: PhoneNumberID,
        endNumber: PhoneNumberID,
        isEnabled: Bool = true,
        category: RuleCategory = .robocall
    ) {
        self.id = id
        self.name = name
        self.displayPrefix = displayPrefix
        self.localLength = localLength
        self.startNumber = min(startNumber, endNumber)
        self.endNumber = max(startNumber, endNumber)
        self.isEnabled = isEnabled
        self.category = category
    }
}

/// Kế hoạch nạp tăng dần theo từng chunk (100.000 số/lần) giúp CallDirectoryExtension
/// nạp an toàn hàng chục triệu số (như toàn bộ đầu 059 = 10 triệu số) dưới giới hạn 12MB RAM.
public struct CallKitChunkPlan: Codable, Equatable, Sendable {
    public var planVersion: UInt64
    public var ranges: [NumberRange]
    public var chunkSize: Int64
    public var needsReset: Bool
    public var nextRangeIndex: Int
    public var nextNumber: PhoneNumberID
    public var loadedBlockingCount: Int64
    public var totalBlockingCount: Int64
    public var identificationLoaded: Bool
    public var isComplete: Bool

    public init(
        planVersion: UInt64 = 1,
        ranges: [NumberRange] = [],
        chunkSize: Int64 = 100_000,
        needsReset: Bool = true,
        nextRangeIndex: Int = 0,
        nextNumber: PhoneNumberID = 0,
        loadedBlockingCount: Int64 = 0,
        totalBlockingCount: Int64 = 0,
        identificationLoaded: Bool = false,
        isComplete: Bool = true
    ) {
        self.planVersion = planVersion
        self.ranges = ranges
        self.chunkSize = chunkSize
        self.needsReset = needsReset
        self.nextRangeIndex = nextRangeIndex
        self.nextNumber = nextNumber
        self.loadedBlockingCount = loadedBlockingCount
        self.totalBlockingCount = totalBlockingCount
        self.identificationLoaded = identificationLoaded
        self.isComplete = isComplete
    }

    public var progress: Double {
        guard totalBlockingCount > 0 else { return 1.0 }
        return min(1.0, Double(loadedBlockingCount) / Double(totalBlockingCount))
    }
}

public struct SMSFilterConfig: Codable, Equatable, Sendable {
    public var isEnabled: Bool = true
    public var smartVietnameseHeuristics: Bool = true
    public var filterBlockedCallNumbers: Bool = true
    public var filterPhishingLinks: Bool = true
    public var filterGamblingAndLoan: Bool = true
    public var classifyTransactionsAndPromos: Bool = true
    public var customJunkKeywords: [String] = []
    public var customAllowKeywords: [String] = []
    public var blockedSenders: [String] = []
    public var allowedSenders: [String] = []

    public init() {}
}

public struct RemoteFeed: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var urlString: String
    public var defaultAction: RuleAction
    public var isEnabled: Bool
    public var lastSyncedAt: Date?
    public var lastEntryCount: Int
    public var lastETag: String?

    public init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        defaultAction: RuleAction = .block,
        isEnabled: Bool = true,
        lastSyncedAt: Date? = nil,
        lastEntryCount: Int = 0,
        lastETag: String? = nil
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.defaultAction = defaultAction
        self.isEnabled = isEnabled
        self.lastSyncedAt = lastSyncedAt
        self.lastEntryCount = lastEntryCount
        self.lastETag = lastETag
    }
}

public struct SyncDiagnostics: Codable, Equatable, Sendable {
    public var lastSyncDate: Date?
    public var blockedCount: Int
    public var identifiedCount: Int
    public var excludedContactsCount: Int
    public var durationMs: Int
    public var lastError: String?

    public init(
        lastSyncDate: Date? = nil,
        blockedCount: Int = 0,
        identifiedCount: Int = 0,
        excludedContactsCount: Int = 0,
        durationMs: Int = 0,
        lastError: String? = nil
    ) {
        self.lastSyncDate = lastSyncDate
        self.blockedCount = blockedCount
        self.identifiedCount = identifiedCount
        self.excludedContactsCount = excludedContactsCount
        self.durationMs = durationMs
        self.lastError = lastError
    }
}

public struct LookupHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var rawInput: String
    public var normalizedNumber: PhoneNumberID
    public var riskScore: Int
    public var summary: String
    public var lookedUpAt: Date

    public init(
        id: UUID = UUID(),
        rawInput: String,
        normalizedNumber: PhoneNumberID,
        riskScore: Int,
        summary: String,
        lookedUpAt: Date = Date()
    ) {
        self.id = id
        self.rawInput = rawInput
        self.normalizedNumber = normalizedNumber
        self.riskScore = riskScore
        self.summary = summary
        self.lookedUpAt = lookedUpAt
    }
}

public enum RiskLevel: String, Sendable {
    case safe = "An toàn / Xác minh"
    case neutral = "Bình thường"
    case caution = "Cần cảnh giác"
    case high = "Nguy cơ cao"
    case critical = "Lừa đảo / Chặn ngay"
}

public struct PhoneAnalysis: Sendable, Equatable {
    public let normalizedNumber: PhoneNumberID
    public let formattedDisplay: String
    public let countryName: String
    public let carrierOrRegion: String
    public let isVoIP: Bool
    public let isHighRiskInternational: Bool
    public let matchedRule: CallRule?
    public let riskScore: Int
    public let riskLevel: RiskLevel
    public let reasons: [String]
}
