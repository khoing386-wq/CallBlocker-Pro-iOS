import Foundation
import CallKit
import OSLog

/// CallKit Directory Extension tối ưu O(1) RAM với cơ chế nạp tăng dần theo từng chunk (100.000 số/lần).
/// Hỗ trợ nạp an toàn hàng chục triệu số (như toàn bộ đầu 059 = 10 triệu số, các dải 028 & 11 số)
/// mà không bao giờ vượt giới hạn 12MB RAM của iOS CallDirectoryExtension.
final class CallDirectoryHandler: CXCallDirectoryProvider {
    private let logger = Logger(subsystem: "com.callblocker.app", category: "CallDirectoryExtension")

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self
        let startTime = Date()

        var plan = SharedContainer.loadSyncPlan()
        let identifyURL = SharedContainer.callKitIdentifyBinURL

        var identifiedCount = 0
        var syncError: String?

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
            // Lần nạp đầu tiên từ Cài đặt iPhone (non-incremental)
            plan.needsReset = false
            plan.nextRangeIndex = 0
            plan.nextNumber = plan.ranges.first?.start ?? 0
            plan.loadedBlockingCount = 0
            plan.identificationLoaded = false
            plan.isComplete = plan.ranges.isEmpty
        }

        // 1. Nạp danh sách nhận diện Caller ID / Hotline xác minh (chỉ nạp ở chunk đầu tiên)
        if !plan.identificationLoaded {
            do {
                identifiedCount = try BinaryCallKitCodec.streamIdentificationFile(at: identifyURL) { phoneNumber, label in
                    context.addIdentificationEntry(withNextSequentialPhoneNumber: phoneNumber, label: label)
                }
                plan.identificationLoaded = true
            } catch {
                syncError = error.localizedDescription
                logger.error("Identification streaming error: \(error.localizedDescription, privacy: .public)")
            }
        }

        // 2. Nạp 1 chunk an toàn (100.000 số) trực tiếp từ khoảng [start, end] không tốn RAM mảng
        let chunkLimit: Int64 = (!context.isIncremental && plan.totalBlockingCount <= 250_000)
            ? max(plan.totalBlockingCount, 1)
            : plan.chunkSize

        let addedInChunk = IntervalEngine.consumeNextChunk(plan: &plan, maxEntries: chunkLimit) { phoneNumber in
            context.addBlockingEntry(withNextSequentialPhoneNumber: phoneNumber)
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

        logger.info("Chunk synced: +\(addedInChunk) blocked (\(plan.loadedBlockingCount)/\(plan.totalBlockingCount)), complete=\(plan.isComplete) in \(elapsedMs)ms")
        context.completeRequest()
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
