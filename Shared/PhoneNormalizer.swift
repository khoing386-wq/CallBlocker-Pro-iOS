import Foundation

public enum PhoneNormalizer {

    /// Chuẩn hóa số điện thoại về dạng Int64 E.164 không dấu '+' (VD: 0912 345 678 -> 84912345678).
    /// Hỗ trợ 00xxx, +xxx, số di động/cố định Việt Nam, đầu số 1900/1800.
    public static func normalize(_ raw: String, defaultCountryCode: String = "84") -> PhoneNumberID? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let hasPlus = trimmed.hasPrefix("+")
        var digits = trimmed.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }

        if !hasPlus {
            if digits.hasPrefix("00") && digits.count > 4 {
                digits = String(digits.dropFirst(2))
            } else if digits.hasPrefix("0") {
                digits = defaultCountryCode + digits.dropFirst()
            } else if (digits.hasPrefix("1900") || digits.hasPrefix("1800")) && (digits.count == 8 || digits.count == 10) {
                digits = defaultCountryCode + digits
            } else if defaultCountryCode == "84" && digits.count == 9 && isVietnamMobileStem(digits) {
                digits = "84" + digits
            }
        }

        // E.164 cho phép 7..15 chữ số; CallKit yêu cầu số dương Int64.
        guard digits.count >= 7, digits.count <= 15 else { return nil }
        guard let value = Int64(digits), value > 0 else { return nil }
        return value
    }

    public static func formatDisplay(_ number: PhoneNumberID) -> String {
        let s = String(number)
        if s.hasPrefix("84") {
            let national = String(s.dropFirst(2))
            if national.hasPrefix("1900") || national.hasPrefix("1800") {
                return groupDigits(national, pattern: [4, 4, 2])
            }
            let local = "0" + national
            if local.count == 10 {
                return groupDigits(local, pattern: [4, 3, 3])
            } else if local.count == 11 {
                return groupDigits(local, pattern: [3, 4, 4])
            }
            return local
        }
        return "+\(s)"
    }

    public static func powerOfTen(_ exponent: Int) -> Int64 {
        guard exponent > 0 else { return 1 }
        var result: Int64 = 1
        for _ in 0..<exponent {
            result &*= 10
        }
        return result
    }

    public static func isVietnamMobileStem(_ nineDigits: String) -> Bool {
        guard let first = nineDigits.first else { return false }
        return first == "3" || first == "5" || first == "7" || first == "8" || first == "9"
    }

    private static func groupDigits(_ s: String, pattern: [Int]) -> String {
        var result: [String] = []
        var idx = s.startIndex
        for size in pattern {
            guard idx < s.endIndex else { break }
            let end = s.index(idx, offsetBy: size, limitedBy: s.endIndex) ?? s.endIndex
            result.append(String(s[idx..<end]))
            idx = end
        }
        if idx < s.endIndex {
            result.append(String(s[idx...]))
        }
        return result.joined(separator: " ")
    }

    // MARK: - Vietnam & International Telecom Intelligence

    public struct TelecomInfo: Sendable, Equatable {
        public let countryName: String
        public let carrierOrRegion: String
        public let isVoIP: Bool
        public let isHighRiskInternational: Bool
        public let isHotline: Bool
    }

    private static let highRiskWangiriCodes: [(prefix: String, country: String)] = [
        ("224", "Guinea (+224)"),
        ("226", "Burkina Faso (+226)"),
        ("232", "Sierra Leone (+232)"),
        ("240", "Equatorial Guinea (+240)"),
        ("247", "Ascension Island (+247)"),
        ("252", "Somalia (+252)"),
        ("255", "Tanzania (+255)"),
        ("216", "Tunisia (+216)"),
        ("371", "Latvia (+371)"),
        ("373", "Moldova (+373)"),
        ("375", "Belarus (+375)"),
        ("381", "Serbia (+381)"),
        ("563", "Valparaiso / Chile (+563)"),
        ("674", "Nauru (+674)"),
        ("881", "Vệ tinh toàn cầu (+881)"),
        ("882", "Mạng quốc tế (+882)")
    ]

    private static let vnVoIPPrefixes: [String] = [
        "024730", "028730",
        "024710", "028710",
        "024888", "028888",
        "024999", "028999",
        "024445", "028445",
        "024777", "028777",
        "024567", "028567",
        "024668", "028668",
        "022888", "022999"
    ]

    private static let vnMobileCarriers: [(prefixes: [String], carrier: String)] = [
        (["086", "096", "097", "098", "032", "033", "034", "035", "036", "037", "038", "039"], "Viettel"),
        (["088", "091", "094", "081", "082", "083", "084", "085"], "VinaPhone"),
        (["089", "090", "093", "070", "076", "077", "078", "079"], "MobiFone"),
        (["092", "056", "058", "052"], "Vietnamobile"),
        (["099", "059"], "Gmobile"),
        (["087"], "iTel (MVNO)"),
        (["055"], "Wintel (MVNO)")
    ]

    private static let vnAreaCodes: [(prefix: String, province: String)] = [
        ("024", "Cố định Hà Nội"),
        ("028", "Cố định TP. Hồ Chí Minh"),
        ("0236", "Cố định Đà Nẵng"),
        ("0225", "Cố định Hải Phòng"),
        ("0292", "Cố định Cần Thơ"),
        ("0251", "Cố định Đồng Nai"),
        ("0274", "Cố định Bình Dương"),
        ("0254", "Cố định Bà Rịa - Vũng Tàu"),
        ("0258", "Cố định Khánh Hòa"),
        ("0234", "Cố định Thừa Thiên Huế"),
        ("0238", "Cố định Nghệ An"),
        ("0237", "Cố định Thanh Hóa"),
        ("0203", "Cố định Quảng Ninh"),
        ("0222", "Cố định Bắc Ninh"),
        ("0204", "Cố định Bắc Giang"),
        ("0220", "Cố định Hải Dương"),
        ("0221", "Cố định Hưng Yên"),
        ("0227", "Cố định Thái Bình"),
        ("0228", "Cố định Nam Định"),
        ("0229", "Cố định Ninh Bình"),
        ("0210", "Cố định Phú Thọ"),
        ("0211", "Cố định Vĩnh Phúc"),
        ("0208", "Cố định Thái Nguyên"),
        ("0263", "Cố định Lâm Đồng"),
        ("0262", "Cố định Đắk Lắk"),
        ("0269", "Cố định Gia Lai"),
        ("0256", "Cố định Bình Định"),
        ("0235", "Cố định Quảng Nam"),
        ("0255", "Cố định Quảng Ngãi"),
        ("0272", "Cố định Long An"),
        ("0273", "Cố định Tiền Giang"),
        ("0275", "Cố định Bến Tre"),
        ("0277", "Cố định Đồng Tháp"),
        ("0296", "Cố định An Giang"),
        ("0297", "Cố định Kiên Giang"),
        ("0290", "Cố định Cà Mau"),
        ("022", "Cố định khu vực phía Bắc (022x)")
    ]

    public static func inspectTelecom(_ number: PhoneNumberID) -> TelecomInfo {
        let s = String(number)
        if s.hasPrefix("84") {
            let national = String(s.dropFirst(2))
            if national.hasPrefix("1900") {
                return TelecomInfo(countryName: "Việt Nam (+84)", carrierOrRegion: "Tổng đài dịch vụ 1900 (tính phí)", isVoIP: true, isHighRiskInternational: false, isHotline: true)
            }
            if national.hasPrefix("1800") {
                return TelecomInfo(countryName: "Việt Nam (+84)", carrierOrRegion: "Tổng đài miễn phí 1800", isVoIP: false, isHighRiskInternational: false, isHotline: true)
            }

            let local = "0" + national
            let isVoIP = vnVoIPPrefixes.contains { local.hasPrefix($0) }

            for item in vnMobileCarriers {
                if item.prefixes.contains(where: { local.hasPrefix($0) }) {
                    return TelecomInfo(countryName: "Việt Nam (+84)", carrierOrRegion: "Di động \(item.carrier)", isVoIP: false, isHighRiskInternational: false, isHotline: false)
                }
            }

            for area in vnAreaCodes {
                if local.hasPrefix(area.prefix) {
                    let region = isVoIP ? "\(area.province) · Tổng đài ảo VoIP" : area.province
                    return TelecomInfo(countryName: "Việt Nam (+84)", carrierOrRegion: region, isVoIP: isVoIP, isHighRiskInternational: false, isHotline: false)
                }
            }

            return TelecomInfo(countryName: "Việt Nam (+84)", carrierOrRegion: isVoIP ? "Tổng đài ảo VoIP" : "Thuê bao Việt Nam", isVoIP: isVoIP, isHighRiskInternational: false, isHotline: false)
        }

        for wangiri in highRiskWangiriCodes {
            if s.hasPrefix(wangiri.prefix) {
                return TelecomInfo(
                    countryName: wangiri.country,
                    carrierOrRegion: "Mã vùng quốc tế rủi ro cao (Wangiri)",
                    isVoIP: false,
                    isHighRiskInternational: true,
                    isHotline: false
                )
            }
        }

        let countryGuess: String
        if s.hasPrefix("1") { countryGuess = "Mỹ / Canada (+1)" }
        else if s.hasPrefix("44") { countryGuess = "Anh (+44)" }
        else if s.hasPrefix("65") { countryGuess = "Singapore (+65)" }
        else if s.hasPrefix("81") { countryGuess = "Nhật Bản (+81)" }
        else if s.hasPrefix("82") { countryGuess = "Hàn Quốc (+82)" }
        else if s.hasPrefix("86") { countryGuess = "Trung Quốc (+86)" }
        else if s.hasPrefix("855") { countryGuess = "Campuchia (+855)" }
        else if s.hasPrefix("66") { countryGuess = "Thái Lan (+66)" }
        else if s.hasPrefix("60") { countryGuess = "Malaysia (+60)" }
        else if s.hasPrefix("61") { countryGuess = "Úc (+61)" }
        else { countryGuess = "Số quốc tế (+\(s.prefix(3)))" }

        return TelecomInfo(
            countryName: countryGuess,
            carrierOrRegion: "Cuộc gọi quốc tế",
            isVoIP: false,
            isHighRiskInternational: s.hasPrefix("855"),
            isHotline: false
        )
    }
}
