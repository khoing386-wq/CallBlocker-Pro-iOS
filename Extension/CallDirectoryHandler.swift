import Foundation
import CallKit
import OSLog

/// Standalone Call Directory extension.
/// It intentionally contains its protection data inside the extension so the IPA
/// does not depend on App Groups or shared files when re-signed by ESign.
final class CallDirectoryHandler: CXCallDirectoryProvider {
    private let logger = Logger(subsystem: "com.callblocker.app", category: "CallDirectoryExtension")

    private let builtInBlockedNumbers: [Int64] = [
        8419003439, 8419004510, 8419001199, 8419002191,
        8419004562, 8419003440,
        842499950060, 842499954266, 84249997041,
        842899964437, 842899964438, 842899964439,
        842488860888, 842888860888,
        2245520001, 2327700001, 2402220001,
        2527000001, 3736000001, 3752500001,
        2162000001, 2267000001
    ].sorted()

    private let builtInIdentifications: [(Int64, String)] = [
        (841900545413, "✓ Vietcombank CSKH"),
        (8419009247, "✓ BIDV CSKH"),
        (84180058822, "✓ Techcombank CSKH"),
        (8418008098, "✓ Viettel CSKH"),
        (8418001091, "✓ VinaPhone CSKH"),
        (8418001090, "✓ MobiFone CSKH"),
        (8419001221, "✓ Shopee CSKH")
    ].sorted { $0.0 < $1.0 }

    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        context.delegate = self
        let started = Date()

        if !context.isIncremental {
            context.removeAllBlockingEntries()
            context.removeAllIdentificationEntries()
        }

        for (number, label) in builtInIdentifications {
            context.addIdentificationEntry(withNextSequentialPhoneNumber: number, label: label)
        }
        for number in builtInBlockedNumbers {
            context.addBlockingEntry(withNextSequentialPhoneNumber: number)
        }

        logger.info("Loaded standalone protection: \(self.builtInBlockedNumbers.count) blocked, \(self.builtInIdentifications.count) identified in \(Int(Date().timeIntervalSince(started) * 1000))ms")
        context.completeRequest()
    }
}

extension CallDirectoryHandler: CXCallDirectoryExtensionContextDelegate {
    func requestFailed(for extensionContext: CXCallDirectoryExtensionContext, withError error: Error) {
        logger.error("CallDirectory request failed: \(error.localizedDescription, privacy: .public)")
    }
}
