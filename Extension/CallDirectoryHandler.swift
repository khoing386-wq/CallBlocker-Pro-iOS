import Foundation
import CallKit
import OSLog

/// CallKit Directory Extension tương thích 100% cả 2 chế độ:
/// 1) Có App Group (AltStore / SideStore / TrollStore / chứng chỉ hỗ trợ App Group): đồng bộ tùy chỉnh từ App chính.
/// 2) Standalone Lite không cần App Group (ESign / chứng chỉ free): tự chứa sẵn lá chắn 059 + 028 Spam + 11 số VoIP + Wangiri + 22 tổng đài xác minh.
///
/// Tối ưu O(1) RAM (< 3MB) bằng nạp tăng dần theo từng chunk 200.000 số, không bao giờ gọi removeAll khi isIncremental == false.
final class CallDirectoryHandler: CXCallDirectoryProvider {
    private let logger = Logger(subsystem: "com.callblocker.app", category: "CallDirectoryExtension")

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self
        let startTime = Date()

        let standaloneMode = !SharedContainer.isAppGroupAvailable
        var plan = SharedContainer.loadSyncPlan()
        let identifyURL = SharedContainer.callKitIdentifyBinURL

        // Trong chế độ ESign Lite (không có App Group), tự dựng kế hoạch chặn 059 + 028 Spam + 11 số VoIP + Spam/Wangiri ngay trong Extension
        if standaloneMode && plan.ranges.isEmpty {
            plan = IntervalEngine.buildStandaloneDefaultPlan()
        }

        var identifiedCount = 0
        var syncError: String?

        // QUAN TRỌNG: Apple CallKit CẤM gọi removeAllBlockingEntries/removeAllIdentificationEntries khi context.isIncremental == false!
        if context.isIncremental {
            if plan.needsReset {
                context.removeAllBlockingEntries()
                context.removeAllIdentificationEntries()
                plan.needsReset = false
                plan.nextRangeIndex = 0
                plan.nextNumber = plan.ranges.first?.start ?? 0
                plan.loadedBlockingCount = 0
                plan.identificationLoaded = false
                plan.isComplete = plan.ranges.isEmpty
            }
        } else {
            // Lần kích hoạt đầu tiên từ Cài đặt iPhone (non-incremental): luôn nạp từ đầu, KHÔNG gọi removeAll*
            plan.needsReset = false
            plan.nextRangeIndex = 0
            plan.nextNumber = plan.ranges.first?.start ?? 0
            plan.loadedBlockingCount = 0
            plan.identificationLoaded = false
            plan.isComplete = plan.ranges.isEmpty
        }

        // 1. Nạp danh sách nhận diện Caller ID / 22 Tổng đài xác minh (chỉ nạp ở chunk đầu tiên)
        if !plan.identificationLoaded {
            if standaloneMode {
                identifiedCount = Self.emitStandaloneIdentifications(to: context)
                plan.identificationLoaded = true
            } else {
                do {
                    identifiedCount = try BinaryCallKitCodec.streamIdentificationFile(at: identifyURL) { phoneNumber, label in
                        context.addIdentificationEntry(withNextSequentialPhoneNumber: phoneNumber, label: label)
                    }
                    if identifiedCount == 0 {
                        identifiedCount = Self.emitStandaloneIdentifications(to: context)
                    }
                    plan.identificationLoaded = true
                } catch {
                    syncError = error.localizedDescription
                    logger.error("Identification streaming error: \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        // 2. Nạp 1 chunk số chặn trực tiếp từ khoảng [start, end] (tăng dần nghiêm ngặt, O(1) RAM)
        var addedInChunk: Int64 = 0
        if !plan.isComplete {
            let chunkLimit: Int64 = (!context.isIncremental && plan.totalBlockingCount <= 250_000)
                ? max(plan.totalBlockingCount, 1)
                : plan.chunkSize

            addedInChunk = IntervalEngine.consumeNextChunk(plan: &plan, maxEntries: chunkLimit) { phoneNumber in
                context.addBlockingEntry(withNextSequentialPhoneNumber: phoneNumber)
            }
        }

        SharedContainer.saveSyncPlan(plan)

        let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
        var diag = SharedContainer.loadSyncDiagnostics()
        diag.lastSyncDate = Date()
        diag.blockedCount = Int(plan.loadedBlockingCount)
        if identifiedCount > 0 {
            diag.identifiedCount = identifiedCount
        }
        diag.durationMs = elapsedMs
        diag.lastError = syncError
        SharedContainer.saveSyncDiagnostics(diag)

        logger.info("Chunk synced (standalone=\(standaloneMode)): +\(addedInChunk) blocked (\(plan.loadedBlockingCount)/\(plan.totalBlockingCount)), id=\(identifiedCount), complete=\(plan.isComplete) in \(elapsedMs)ms")
        context.completeRequest()
    }

    private static func emitStandaloneIdentifications(to context: CXCallDirectoryExtensionContext) -> Int {
        var entries: [(PhoneNumberID, String)] = []
        for rule in SharedContainer.verifiedVietnamHotlines() {
            entries.append((rule.number, "✓ \(rule.label)"))
        }
        for rule in SharedContainer.vietnamSpamPackRules() where rule.action == .identify {
            entries.append((rule.number, "⚠ \(rule.label)"))
        }
        entries.sort { $0.0 < $1.0 }

        var count = 0
        var prev: PhoneNumberID = -1
        for (number, label) in entries where number > prev {
            prev = number
            context.addIdentificationEntry(withNextSequentialPhoneNumber: number, label: label)
            count += 1
        }
        return count
    }
}

extension CallDirectoryHandler: CXCallDirectoryExtensionContextDelegate {
    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        logger.error("CallDirectory requestFailed: \(error.localizedDescription, privacy: .public)")
        var diag = SharedContainer.loadSyncDiagnostics()
        diag.lastError = error.localizedDescription
        SharedContainer.saveSyncDiagnostics(diag)
    }
}
