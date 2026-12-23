import Foundation

public enum SMSCategory: String, Sendable, Equatable {
    case allow = "Hợp lệ"
    case junk = "Tin nhắn rác / Lừa đảo"
    case transactionFinance = "Giao dịch · Tài chính / OTP"
    case transactionOrders = "Giao dịch · Đơn hàng"
    case transactionCarrier = "Giao dịch · Nhà mạng"
    case transactionGovernment = "Giao dịch · Hành chính công"
    case transactionOther = "Giao dịch · Khác"
    case promotionOffers = "Quảng cáo · Ưu đãi"
    case promotionCoupons = "Quảng cáo · Mã giảm giá"
    case promotionOther = "Quảng cáo · Khác"
}

public struct SMSVerdict: Sendable, Equatable {
    public let category: SMSCategory
    public let score: Int
    public let reason: String

    public var isJunk: Bool { category == .junk }
}

/// Engine phân loại SMS 100% offline (zero data rời khỏi máy) tối ưu cho tiếng Việt & quốc tế.
/// Dùng chung cho cả `SMSFilterExtension` và bộ kiểm thử trực tiếp trong App.
public enum SMSFilterEngine {

    private static let phishingSignals: [(keyword: String, weight: Int, label: String)] = [
        ("cap nhat sinh trac hoc", 45, "Giả mạo cập nhật sinh trắc học"),
        ("dong bo vneid", 50, "Giả mạo VNeID"),
        ("dinh danh muc 2", 45, "Giả mạo định danh điện tử"),
        ("tai khoan se bi khoa", 45, "Đe dọa khóa tài khoản"),
        ("khoa tai khoan trong", 45, "Đe dọa khóa tài khoản"),
        ("truy cap lien ket", 30, "Dụ bấm liên kết lạ"),
        ("xac minh tai khoan ngay", 45, "Phishing xác minh tài khoản"),
        ("nhan qua mien phi", 35, "Dụ nhận quà miễn phí"),
        ("trung thuong iphone", 45, "Lừa đảo trúng thưởng"),
        ("trung thuong xe", 45, "Lừa đảo trúng thưởng"),
        ("viec nhe luong cao", 60, "Lừa đảo tuyển dụng việc nhẹ lương cao"),
        ("cong tac vien online", 45, "Tuyển CTV rủi ro cao"),
        ("hoa hong moi ngay", 45, "Dụ hoa hồng hàng ngày"),
        ("nop tien dien", 35, "Giả mạo cắt điện"),
        ("cat dien trong", 50, "Giả mạo dọa cắt điện"),
        ("phat nguoi", 35, "Cảnh báo giả mạo phạt nguội"),
        ("lenh bat", 60, "Giả mạo cơ quan công an")
    ]

    private static let gamblingAndLoanSignals: [(keyword: String, weight: Int, label: String)] = [
        ("no hu", 55, "Cờ bạc / Nổ hũ"),
        ("tai xiu", 55, "Cờ bạc / Tài xỉu"),
        ("casino", 50, "Cờ bạc trực tuyến"),
        ("bet88", 65, "Nhà cái cá cược"),
        ("kubet", 65, "Nhà cái cá cược"),
        ("789bet", 65, "Nhà cái cá cược"),
        ("jun88", 65, "Nhà cái cá cược"),
        ("hi88", 65, "Nhà cái cá cược"),
        ("new88", 65, "Nhà cái cá cược"),
        ("go88", 65, "Cổng game cá cược"),
        ("sunwin", 65, "Cổng game cá cược"),
        ("lo de", 50, "Lô đề trực tuyến"),
        ("keo nha cai", 60, "Cá độ trực tuyến"),
        ("vay nhanh trong 5 phut", 55, "Tín dụng đen / Vay nóng"),
        ("vay khong the chap", 45, "Quảng cáo vay nóng"),
        ("giai ngan trong 15 phut", 50, "Quảng cáo vay nóng"),
        ("ho tro no xau", 55, "Tín dụng đen hỗ trợ nợ xấu"),
        ("vay tien chi can cccd", 55, "Vay nóng qua CCCD")
    ]

    private static let suspiciousDomains: [String] = [
        "bit.ly/", "tinyurl.com/", "t.ly/", "rb.gy/", "is.gd/",
        ".top/", ".xyz/", ".vip/", ".club/", ".click/", ".buzz/", ".icu/",
        "vneid-", "-vneid", "evn-", "vietcombank-", "techcombank-", "bidv-", "mbbank-"
    ]

    private static let financeKeywords = [
        "otp", "ma xac thuc", "ma xac nhan", "so du", "bien dong", "chuyen khoan",
        "rut tien", "thanh toan thanh cong", "giao dich", "vnd", "tk ", "stk "
    ]

    private static let orderKeywords = [
        "don hang", "giao hang", "buu kien", "van don", "shipper",
        "shopee", "lazada", "tiki", "ghtk", "ghn", "viettelpost", "j&t"
    ]

    private static let carrierKeywords = [
        "goi cuoc", "dung luong data", "tai khoan chinh", "gia han goi", "5g", "4g", "viettel", "vinaphone", "mobifone"
    ]

    private static let governmentKeywords = [
        "vneid", "dichvucong", "bao hiem xa hoi", "bhxh", "thue dien tu", "cccd"
    ]

    private static let couponKeywords = [
        "ma giam gia", "voucher", "coupon", "freeship", "hoan tien"
    ]

    private static let promoKeywords = [
        "khuyen mai", "uu dai", "giam gia", "flash sale", "mua 1 tang 1", "chi hom nay", "sieu sale", "qc:", "[qc]"
    ]

    public static func evaluate(
        sender: String?,
        body: String?,
        config: SMSFilterConfig,
        isBlockedPhone: (PhoneNumberID) -> Bool = { number in
            SharedContainer.isNumberInBlockedRanges(number) || SharedContainer.isNumberInBlockingBinary(number)
        }
    ) -> SMSVerdict {
        guard config.isEnabled else {
            return SMSVerdict(category: .allow, score: 0, reason: "Bộ lọc SMS đang tắt")
        }

        let rawSender = (sender ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBody = (body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedSender = foldVietnamese(rawSender)
        let normalizedBody = foldVietnamese(rawBody)

        // 1. Ưu tiên Allowlist người gửi & từ khóa an toàn
        for allowed in config.allowedSenders where !allowed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let needle = foldVietnamese(allowed)
            if !needle.isEmpty && normalizedSender.contains(needle) {
                return SMSVerdict(category: .allow, score: 0, reason: "Người gửi thuộc danh sách ngoại lệ")
            }
        }
        for allowedWord in config.customAllowKeywords where !allowedWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let needle = foldVietnamese(allowedWord)
            if !needle.isEmpty && normalizedBody.contains(needle) {
                return SMSVerdict(category: .allow, score: 0, reason: "Khớp từ khóa an toàn: \(allowedWord)")
            }
        }

        // 2. Kiểm tra danh sách chặn người gửi SMS
        for blocked in config.blockedSenders where !blocked.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let needle = foldVietnamese(blocked)
            if !needle.isEmpty && normalizedSender.contains(needle) {
                return SMSVerdict(category: .junk, score: 100, reason: "Người gửi bị chặn thủ công")
            }
        }

        // 3. Kiểm tra trùng số trong danh sách chặn CallKit (O(log N) binary lookup)
        if config.filterBlockedCallNumbers, let phoneID = PhoneNormalizer.normalize(rawSender) {
            if isBlockedPhone(phoneID) {
                return SMSVerdict(category: .junk, score: 95, reason: "Số gửi nằm trong danh sách chặn cuộc gọi")
            }
        }

        // 4. Từ khóa rác do người dùng tự cấu hình
        for junkWord in config.customJunkKeywords where !junkWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let needle = foldVietnamese(junkWord)
            if !needle.isEmpty && (normalizedBody.contains(needle) || normalizedSender.contains(needle)) {
                return SMSVerdict(category: .junk, score: 90, reason: "Khớp từ khóa chặn: \(junkWord)")
            }
        }

        // 5. Bộ phân tích heuristic tiếng Việt (Lừa đảo, Cờ bạc, Link độc hại)
        if config.smartVietnameseHeuristics {
            var riskScore = 0
            var reasons: [String] = []

            for signal in phishingSignals where normalizedBody.contains(signal.keyword) {
                riskScore += signal.weight
                reasons.append(signal.label)
            }

            if config.filterGamblingAndLoan {
                for signal in gamblingAndLoanSignals where normalizedBody.contains(signal.keyword) {
                    riskScore += signal.weight
                    reasons.append(signal.label)
                }
            }

            if config.filterPhishingLinks {
                let lowerBody = rawBody.lowercased()
                let hasURL = lowerBody.contains("http://") || lowerBody.contains("https://") || lowerBody.contains("www.")
                let hasSuspiciousDomain = suspiciousDomains.contains { lowerBody.contains($0) }
                if hasSuspiciousDomain {
                    riskScore += 50
                    reasons.append("Chứa liên kết rút gọn / tên miền giả mạo")
                } else if hasURL && riskScore >= 30 {
                    riskScore += 25
                    reasons.append("Chứa liên kết kèm dấu hiệu thúc giục")
                }
            }

            // Số quốc tế gửi tin nhắn tiếng Việt kèm link => cực kỳ khả nghi
            if let phoneID = PhoneNormalizer.normalize(rawSender),
               !String(phoneID).hasPrefix("84"),
               rawBody.lowercased().contains("http") {
                riskScore += 35
                reasons.append("Số quốc tế gửi liên kết")
            }

            if riskScore >= 50 {
                let finalScore = min(100, riskScore)
                return SMSVerdict(
                    category: .junk,
                    score: finalScore,
                    reason: reasons.first ?? "Phát hiện dấu hiệu tin nhắn rác/lừa đảo"
                )
            }
        }

        // 6. Phân loại Giao dịch (Transaction) & Quảng cáo (Promotion) chuẩn iOS 16+
        if config.classifyTransactionsAndPromos {
            if financeKeywords.contains(where: { normalizedBody.contains($0) }) {
                return SMSVerdict(category: .transactionFinance, score: 5, reason: "Tin nhắn tài chính / OTP")
            }
            if orderKeywords.contains(where: { normalizedBody.contains($0) }) {
                return SMSVerdict(category: .transactionOrders, score: 5, reason: "Tin nhắn đơn hàng / giao vận")
            }
            if governmentKeywords.contains(where: { normalizedBody.contains($0) }) {
                return SMSVerdict(category: .transactionGovernment, score: 5, reason: "Tin nhắn hành chính / dịch vụ công")
            }
            if couponKeywords.contains(where: { normalizedBody.contains($0) }) {
                return SMSVerdict(category: .promotionCoupons, score: 15, reason: "Tin nhắn mã giảm giá / voucher")
            }
            if promoKeywords.contains(where: { normalizedBody.contains($0) }) {
                return SMSVerdict(category: .promotionOffers, score: 20, reason: "Tin nhắn quảng cáo / ưu đãi")
            }
            if carrierKeywords.contains(where: { normalizedBody.contains($0) || normalizedSender.contains($0) }) {
                return SMSVerdict(category: .transactionCarrier, score: 5, reason: "Thông báo nhà mạng")
            }
        }

        return SMSVerdict(category: .allow, score: 0, reason: "Tin nhắn bình thường")
    }

    public static func foldVietnamese(_ text: String) -> String {
        text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "vi_VN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
