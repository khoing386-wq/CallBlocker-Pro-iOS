import Foundation

/// Codec nhị phân siêu nhẹ dành riêng cho CallKit CallDirectoryExtension.
/// Giúp extension đọc tuần tự từng chunk vài KB và tiêu thụ < 2MB RAM ngay cả với 200.000+ số,
/// tránh hoàn toàn lỗi bị iOS kill vì vượt giới hạn 12MB RAM của CallDirectoryExtension.
///
/// Format `callkit_block.bin`:
///   [4B magic "CBK1"] [4B count UInt32 LE] [count * 8B Int64 LE strictly ascending]
///
/// Format `callkit_identify.bin`:
///   [4B magic "CID1"] [4B count UInt32 LE]
///   Repeated `count` times (strictly ascending Int64):
///     [8B Int64 LE] [2B UTF-8 label byte length UInt16 LE] [label UTF-8 bytes]
public enum BinaryCallKitCodec {
    private static let blockMagic: [UInt8] = [0x43, 0x42, 0x4B, 0x31]    // "CBK1"
    private static let identifyMagic: [UInt8] = [0x43, 0x49, 0x44, 0x31] // "CID1"
    private static let headerSize = 8

    // MARK: - Write (called by Main App off the main thread)

    public static func writeBlockingFile(numbers: [PhoneNumberID], to url: URL) throws {
        var uniqueSorted: [PhoneNumberID] = []
        uniqueSorted.reserveCapacity(numbers.count)
        var previous: PhoneNumberID = -1
        for number in numbers where number > previous {
            previous = number
            uniqueSorted.append(number)
        }

        var data = Data()
        data.reserveCapacity(headerSize + uniqueSorted.count * 8)
        data.append(contentsOf: blockMagic)

        var countLE = UInt32(uniqueSorted.count).littleEndian
        withUnsafeBytes(of: &countLE) { data.append(contentsOf: $0) }

        for number in uniqueSorted {
            var numLE = number.littleEndian
            withUnsafeBytes(of: &numLE) { data.append(contentsOf: $0) }
        }

        try data.write(to: url, options: [.atomic])
    }

    public static func writeIdentificationFile(entries: [(PhoneNumberID, String)], to url: URL) throws {
        var data = Data()
        data.reserveCapacity(headerSize + entries.count * 32)
        data.append(contentsOf: identifyMagic)

        // Lọc trước để count khớp chính xác số bản ghi thực sự ghi ra
        var validEntries: [(PhoneNumberID, Data)] = []
        validEntries.reserveCapacity(entries.count)
        // CallKit yêu cầu thứ tự tăng dần nghiêm ngặt: sắp xếp ổn định để không đánh rơi nhãn khi đầu vào lộn xộn.
        let sortedEntries = entries.enumerated()
            .sorted { $0.element.0 != $1.element.0 ? $0.element.0 < $1.element.0 : $0.offset < $1.offset }
            .map { $0.element }
        var previous: PhoneNumberID = -1
        for (number, label) in sortedEntries {
            guard number > previous else { continue }
            let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalLabel = clean.isEmpty ? "Cảnh báo số rác" : String(clean.prefix(120))
            let utf8 = Data(finalLabel.utf8)
            guard utf8.count <= Int(UInt16.max) else { continue }
            previous = number
            validEntries.append((number, utf8))
        }

        var countLE = UInt32(validEntries.count).littleEndian
        withUnsafeBytes(of: &countLE) { data.append(contentsOf: $0) }

        for (number, utf8) in validEntries {
            var numLE = number.littleEndian
            withUnsafeBytes(of: &numLE) { data.append(contentsOf: $0) }
            var lenLE = UInt16(utf8.count).littleEndian
            withUnsafeBytes(of: &lenLE) { data.append(contentsOf: $0) }
            data.append(utf8)
        }

        try data.write(to: url, options: [.atomic])
    }

    // MARK: - Streaming Read (O(1) RAM inside CallDirectoryExtension)

    @discardableResult
    public static func streamBlockingFile(at url: URL, chunkSize: Int = 4096, handler: (PhoneNumberID) -> Void) throws -> Int {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard let header = try handle.read(upToCount: headerSize), header.count == headerSize else {
            return 0
        }
        guard Array(header.prefix(4)) == blockMagic else { return 0 }

        var count = 0
        let byteChunk = max(8, chunkSize * 8)
        var previous: PhoneNumberID = -1

        while true {
            var finished = false
            try autoreleasepool {
                guard let chunk = try handle.read(upToCount: byteChunk), !chunk.isEmpty else {
                    finished = true
                    return
                }
                let entriesInChunk = chunk.count / 8
                chunk.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.baseAddress else { return }
                    for i in 0..<entriesInChunk {
                        var rawValue: Int64 = 0
                        memcpy(&rawValue, base.advanced(by: i * 8), 8)
                        let number = Int64(littleEndian: rawValue)
                        if number > previous {
                            previous = number
                            handler(number)
                            count += 1
                        }
                    }
                }
            }
            if finished { break }
        }
        return count
    }

    @discardableResult
    public static func streamIdentificationFile(at url: URL, handler: (PhoneNumberID, String) -> Void) throws -> Int {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        guard let header = try handle.read(upToCount: headerSize), header.count == headerSize else {
            return 0
        }
        guard Array(header.prefix(4)) == identifyMagic else { return 0 }

        var count = 0
        var previous: PhoneNumberID = -1

        while true {
            var keepGoing = true
            try autoreleasepool {
                for _ in 0..<512 {
                    guard let meta = try handle.read(upToCount: 10), meta.count == 10 else {
                        keepGoing = false
                        return
                    }
                    var rawNumber: Int64 = 0
                    var rawLength: UInt16 = 0
                    meta.withUnsafeBytes { buf in
                        guard let base = buf.baseAddress else { return }
                        memcpy(&rawNumber, base, 8)
                        memcpy(&rawLength, base.advanced(by: 8), 2)
                    }
                    let number = Int64(littleEndian: rawNumber)
                    let length = Int(UInt16(littleEndian: rawLength))

                    guard let labelData = try handle.read(upToCount: length), labelData.count == length else {
                        keepGoing = false
                        return
                    }

                    if number > previous, let label = String(data: labelData, encoding: .utf8), !label.isEmpty {
                        previous = number
                        handler(number, label)
                        count += 1
                    }
                }
            }
            if !keepGoing { break }
        }
        return count
    }
}
