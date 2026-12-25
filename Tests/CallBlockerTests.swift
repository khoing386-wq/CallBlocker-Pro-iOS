import XCTest
@testable import CallBlocker

final class CallBlockerTests: XCTestCase {

    // MARK: - PhoneNormalizer

    func testVietnamMobileNormalizationAndFormatting() {
        XCTAssertEqual(PhoneNormalizer.normalize("0912 345 678"), 84912345678)
        XCTAssertEqual(PhoneNormalizer.normalize("+84 912-345-678"), 84912345678)
        XCTAssertEqual(PhoneNormalizer.normalize("0084912345678"), 84912345678)
        XCTAssertEqual(PhoneNormalizer.normalize("0598123456"), 84598123456)
        XCTAssertEqual(PhoneNormalizer.normalize("02888860888"), 842888860888)
        XCTAssertEqual(PhoneNormalizer.normalize("1900545413"), 841900545413)
        XCTAssertEqual(PhoneNormalizer.formatDisplay(84912345678), "0912 345 678")
        XCTAssertEqual(PhoneNormalizer.formatDisplay(842888860888), "028 8886 0888")
        XCTAssertNil(PhoneNormalizer.normalize("123"))
    }

    func testTelecomVoIPAndWangiriDetection() {
        let voip = PhoneNormalizer.inspectTelecom(84248881234)
        XCTAssertTrue(voip.isVoIP)
        XCTAssertTrue(voip.carrierOrRegion.contains("Hà Nội"))

        let wangiri = PhoneNormalizer.inspectTelecom(2245520001)
        XCTAssertTrue(wangiri.isHighRiskInternational)

        let viettel = PhoneNormalizer.inspectTelecom(84988112233)
        XCTAssertTrue(viettel.carrierOrRegion.contains("Viettel"))
        XCTAssertFalse(viettel.isVoIP)
    }

    // MARK: - BinaryCallKitCodec Round-Trip & Strict Ascending Guarantee

    func testBinaryBlockingCodecRoundTripAndLookup() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("block.bin")
        let input: [PhoneNumberID] = [84248880001, 84248880001, 84248880005, 84912345678]
        try BinaryCallKitCodec.writeBlockingFile(numbers: input, to: fileURL)

        var streamed: [PhoneNumberID] = []
        let count = try BinaryCallKitCodec.streamBlockingFile(at: fileURL) { streamed.append($0) }
        XCTAssertEqual(count, 3)
        XCTAssertEqual(streamed, [84248880001, 84248880005, 84912345678])

        XCTAssertTrue(SharedContainer.isNumberInBlockingBinary(84248880005, fileURL: fileURL))
        XCTAssertFalse(SharedContainer.isNumberInBlockingBinary(84999999999, fileURL: fileURL))
    }

    func testBinaryIdentificationCodecRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("identify.bin")
        let entries: [(PhoneNumberID, String)] = [
            (841900545413, "✓ Vietcombank CSKH"),
            (84248881111, "⚠ Lừa đảo: Giả danh công an")
        ]
        try BinaryCallKitCodec.writeIdentificationFile(entries: entries, to: fileURL)

        var decoded: [(PhoneNumberID, String)] = []
        let count = try BinaryCallKitCodec.streamIdentificationFile(at: fileURL) { decoded.append(($0, $1)) }
        XCTAssertEqual(count, 2)
        guard decoded.count == 2 else { return XCTFail("Expected 2 decoded entries, got \(decoded.count)") }
        // Output luôn tăng dần: 84248881111 (11 chữ số) < 841900545413 (12 chữ số)
        XCTAssertEqual(decoded[0].0, 84248881111)
        XCTAssertEqual(decoded[0].1, "⚠ Lừa đảo: Giả danh công an")
        XCTAssertEqual(decoded[1].0, 841900545413)
        XCTAssertEqual(decoded[1].1, "✓ Vietcombank CSKH")
    }

    // MARK: - 059, 028, 11-Digit Intervals & Chunked Streaming

    func testPrefix059And028RangesAndWhitelistSubtraction() {
        let ranges059 = SharedContainer.prefix059Range()
        XCTAssertEqual(ranges059.count, 1)
        XCTAssertEqual(ranges059[0].start, 84590000000)
        XCTAssertEqual(ranges059[0].end, 84599999999)
        XCTAssertEqual(ranges059[0].count, 10_000_000)

        let friend059: PhoneNumberID = 84591234567
        let sub = IntervalEngine.subtract([friend059], from: ranges059)
        XCTAssertEqual(sub.excludedCount, 1)
        XCTAssertEqual(sub.ranges.count, 2)
        XCTAssertFalse(SharedContainer.isNumber(friend059, inSortedRanges: sub.ranges))
        XCTAssertTrue(SharedContainer.isNumber(84591234566, inSortedRanges: sub.ranges))
        XCTAssertTrue(SharedContainer.isNumber(84591234568, inSortedRanges: sub.ranges))
    }

    func testChunkedConsumerEmitsStrictlyAscendingWithoutDuplicates() {
        let ranges = IntervalEngine.merge([
            NumberRange(start: 100, end: 109),
            NumberRange(start: 105, end: 114),
            NumberRange(start: 200, end: 204)
        ])
        XCTAssertEqual(ranges, [
            NumberRange(start: 100, end: 114),
            NumberRange(start: 200, end: 204)
        ])

        var plan = CallKitChunkPlan(
            ranges: ranges,
            chunkSize: 6,
            needsReset: false,
            nextRangeIndex: 0,
            nextNumber: ranges[0].start,
            loadedBlockingCount: 0,
            totalBlockingCount: 20,
            identificationLoaded: true,
            isComplete: false
        )

        var allEmitted: [PhoneNumberID] = []
        var chunks = 0
        while !plan.isComplete {
            chunks += 1
            _ = IntervalEngine.consumeNextChunk(plan: &plan) { number in
                if let last = allEmitted.last {
                    XCTAssertGreaterThan(number, last)
                }
                allEmitted.append(number)
            }
            XCTAssertLessThan(chunks, 10)
        }

        XCTAssertEqual(allEmitted.count, 20)
        XCTAssertEqual(plan.loadedBlockingCount, 20)
        XCTAssertEqual(plan.progress, 1.0, accuracy: 0.0001)
    }

    // MARK: - RuleRepository Contact & Verified Hotline Protection

    func testCompileBinariesProtectsContactWhitelistAndVerifiedMoMo() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = RuleRepository(baseDirectory: tempDir)
        let friend059: PhoneNumberID = 84591234567
        let momoOfficial: PhoneNumberID = 842899995555

        let packs = ProtectionPackState(
            vietnamVoIPSpamShield: false,
            internationalWangiriShield: false,
            verifiedHotlinesPack: true,
            contactWhitelistEnabled: true,
            blockPrefix059: true,
            blockPrefix028Spam: true,
            block11DigitVoIPShield: true,
            blockAll028Full: false
        )

        let stats = try await repo.compileCallKitBinaries(
            userRules: [],
            wildcardPatterns: [],
            packs: packs,
            contactWhitelist: [friend059]
        )

        // 10,000,000 (059) + 1,400,000 (11-digit VoIP including 028 spam) - 1 (friend059) - 1 (MoMo 02899995555)
        XCTAssertEqual(stats.blockedCount, 11_399_998)
        XCTAssertEqual(stats.excludedContactsCount, 2)
        XCTAssertFalse(SharedContainer.isNumber(friend059, inSortedRanges: stats.plan.ranges))
        XCTAssertFalse(SharedContainer.isNumber(momoOfficial, inSortedRanges: stats.plan.ranges))
        XCTAssertTrue(SharedContainer.isNumber(84599999999, inSortedRanges: stats.plan.ranges))
        XCTAssertTrue(SharedContainer.isNumber(842888860888, inSortedRanges: stats.plan.ranges))
    }

    // MARK: - SMSFilterEngine

    func testSMSFilterDetectsVietnamesePhishingAndOTP() {
        let config = SMSFilterConfig()

        let scamVerdict = SMSFilterEngine.evaluate(
            sender: "+84911223344",
            body: "Tai khoan VNeID cua ban se bi khoa, truy cap bit.ly/cap-nhat ngay",
            config: config,
            isBlockedPhone: { _ in false }
        )
        XCTAssertEqual(scamVerdict.category, .junk)
        XCTAssertGreaterThanOrEqual(scamVerdict.score, 50)

        let otpVerdict = SMSFilterEngine.evaluate(
            sender: "Vietcombank",
            body: "Ma OTP xac thuc giao dich cua quy khach la 482910. Khong chia se cho bat ky ai.",
            config: config,
            isBlockedPhone: { _ in false }
        )
        XCTAssertEqual(otpVerdict.category, .transactionFinance)

        let blockedCallerSMS = SMSFilterEngine.evaluate(
            sender: "0598123456",
            body: "Xin chao ban",
            config: config,
            isBlockedPhone: { $0 == 84598123456 }
        )
        XCTAssertEqual(blockedCallerSMS.category, .junk)
    }

    // MARK: - PhoneRiskAnalyzer

    func testRiskAnalyzerVerifiedVs059Vs028() {
        let packs = ProtectionPackState()
        let verified = PhoneRiskAnalyzer.analyze(rawInput: "1900545413", rulesMap: [:], packs: packs)
        XCTAssertEqual(verified?.riskScore, 0)
        XCTAssertEqual(verified?.riskLevel, .safe)

        let num059 = PhoneRiskAnalyzer.analyze(rawInput: "0598123456", rulesMap: [:], packs: packs)
        XCTAssertGreaterThanOrEqual(num059?.riskScore ?? 0, 90)

        let num028 = PhoneRiskAnalyzer.analyze(rawInput: "02888860888", rulesMap: [:], packs: packs)
        XCTAssertGreaterThanOrEqual(num028?.riskScore ?? 0, 88)
    }

    // MARK: - Signer-Agnostic App Group & Standalone Lite Plan

    func testExtractAppGroupsFromMobileProvisionData() {
        let fakeCMSPrefix = Data([0x30, 0x82, 0x01, 0x02, 0x00, 0xFF])
        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>ApplicationIdentifierPrefix</key>
            <array>
                <string>ABCDE12345</string>
            </array>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array>
                    <string>group.com.callblocker.app.ABCDE12345</string>
                </array>
            </dict>
        </dict>
        </plist>
        """
        var combined = fakeCMSPrefix
        combined.append(Data(plistXML.utf8))
        combined.append(Data([0xDE, 0xAD, 0xBE, 0xEF]))

        let extracted = SharedContainer.extractAppGroups(fromMobileProvisionData: combined)
        XCTAssertEqual(extracted.groups, ["group.com.callblocker.app.ABCDE12345"])
        XCTAssertEqual(extracted.teamPrefixes, ["ABCDE12345"])
    }

    func testStandaloneDefaultPlanProtectsMoMoAndBlocks059And028() {
        var plan = IntervalEngine.buildStandaloneDefaultPlan()
        XCTAssertEqual(plan.chunkSize, 200_000)
        XCTAssertGreaterThan(plan.totalBlockingCount, 11_000_000)
        // Bảo vệ tổng đài MoMo 02899995555, chặn đầu 059 và 028 spam
        XCTAssertFalse(SharedContainer.isNumber(842899995555, inSortedRanges: plan.ranges))
        XCTAssertTrue(SharedContainer.isNumber(84598123456, inSortedRanges: plan.ranges))
        XCTAssertTrue(SharedContainer.isNumber(842888860888, inSortedRanges: plan.ranges))

        var last: PhoneNumberID = -1
        let emitted = IntervalEngine.consumeNextChunk(plan: &plan, maxEntries: 5_000) { num in
            XCTAssertGreaterThan(num, last)
            last = num
        }
        XCTAssertEqual(emitted, 5_000)
        XCTAssertEqual(plan.loadedBlockingCount, 5_000)
        XCTAssertFalse(plan.isComplete)
    }
}
