//
//  Zip.swift
//  Tendies Maker
//
//  Минимальный ZIP-архиватор и читатель без внешних зависимостей.
//  Нужен для упаковки .tendies и для инспектора чужих архивов.
//

import Foundation
import Compression

enum ZipError: LocalizedError {
    case invalidArchive
    case corruptEntry(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Архив повреждён или это не ZIP"
        case .corruptEntry(let name): return "Не удалось прочитать «\(name)»"
        case .unsupported(let what): return "Неподдерживаемый формат: \(what)"
        }
    }
}

// MARK: - CRC32

enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func compute(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFF_FFFF
    }
}

// MARK: - Deflate

enum RawDeflate {
    static func compress(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let source = [UInt8](data)
        let capacity = source.count + 1024 + source.count / 100
        var output = [UInt8](repeating: 0, count: capacity)
        let written = output.withUnsafeMutableBufferPointer { dst -> Int in
            source.withUnsafeBufferPointer { src -> Int in
                guard let d = dst.baseAddress, let s = src.baseAddress else { return 0 }
                return compression_encode_buffer(d, capacity, s, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output.prefix(written))
    }

    static func decompress(_ data: Data, expectedSize: Int) -> Data? {
        if expectedSize == 0 { return Data() }
        let source = [UInt8](data)
        var output = [UInt8](repeating: 0, count: expectedSize)
        let written = output.withUnsafeMutableBufferPointer { dst -> Int in
            source.withUnsafeBufferPointer { src -> Int in
                guard let d = dst.baseAddress, let s = src.baseAddress else { return 0 }
                return compression_decode_buffer(d, expectedSize, s, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output.prefix(written))
    }
}

// MARK: - Reader

struct ZipEntry: Identifiable, Hashable {
    let path: String
    let method: UInt16
    let uncompressedSize: Int
    let compressedSize: Int
    let crc32: UInt32
    let localHeaderOffset: Int
    let isDirectory: Bool

    var id: String { path }
}

struct ZipArchive {
    private let bytes: [UInt8]
    let entries: [ZipEntry]

    init(data: Data) throws {
        self.bytes = [UInt8](data)
        self.entries = try ZipArchive.parseCentralDirectory(bytes)
    }

    init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        try self.init(data: data)
    }

    var totalUncompressedSize: Int {
        entries.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.uncompressedSize) }
    }

    func data(for entry: ZipEntry) throws -> Data {
        guard !entry.isDirectory else { return Data() }
        let offset = entry.localHeaderOffset
        guard offset >= 0, offset + 30 <= bytes.count else { throw ZipError.corruptEntry(entry.path) }
        guard u32(offset) == 0x0403_4b50 else { throw ZipError.corruptEntry(entry.path) }
        let nameLen = Int(u16(offset + 26))
        let extraLen = Int(u16(offset + 28))
        let start = offset + 30 + nameLen + extraLen
        let end = start + entry.compressedSize
        guard start >= 0, end <= bytes.count, start <= end else { throw ZipError.corruptEntry(entry.path) }
        let payload = Data(bytes[start..<end])
        switch entry.method {
        case 0:
            return payload
        case 8:
            guard let out = RawDeflate.decompress(payload, expectedSize: entry.uncompressedSize) else {
                throw ZipError.corruptEntry(entry.path)
            }
            return out
        default:
            throw ZipError.unsupported("метод сжатия \(entry.method)")
        }
    }

    // MARK: Parsing

    private static func parseCentralDirectory(_ bytes: [UInt8]) throws -> [ZipEntry] {
        guard bytes.count >= 22 else { throw ZipError.invalidArchive }
        // Ищем EOCD с конца (комментарий может занимать до 65535 байт).
        let searchStart = max(0, bytes.count - 22 - 65535)
        var eocd = -1
        var i = bytes.count - 22
        while i >= searchStart {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4b, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0, eocd + 22 <= bytes.count else { throw ZipError.invalidArchive }

        func u16at(_ o: Int) -> Int { Int(bytes[o]) | (Int(bytes[o + 1]) << 8) }
        func u32at(_ o: Int) -> Int {
            let a = UInt32(bytes[o]) | (UInt32(bytes[o + 1]) << 8) | (UInt32(bytes[o + 2]) << 16) | (UInt32(bytes[o + 3]) << 24)
            return Int(a)
        }

        var cdOffset = u32at(eocd + 16)
        var cdEnd = eocd
        let countCap = 200_000

        // ZIP64: локатор ZIP64 EOCD стоит вплотную перед обычным EOCD.
        if eocd >= 20, u32at(eocd - 20) == 0x0706_4b50 {
            let z64Off = u64at(bytes, eocd - 20 + 8)
            if z64Off >= 0, z64Off + 56 <= bytes.count, u32at(z64Off) == 0x0606_4b50 {
                cdOffset = u64at(bytes, z64Off + 48)
                cdEnd = z64Off
            }
        }

        // Идём по цепочке записей каталога, пока она валидна: число записей в EOCD
        // у некоторых сборщиков неверное (бывает 0), поэтому доверяем подписям
        // записей и границе каталога.
        func parseEntries(from start: Int, stopAt end: Int) -> (entries: [ZipEntry], end: Int) {
            var cursor = start
            var result: [ZipEntry] = []
            result.reserveCapacity(256)
            while cursor >= 0, cursor + 46 <= end, result.count < countCap, u32at(cursor) == 0x0201_4b50 {
                let method = u16at(cursor + 10)
                let crc = UInt32(u32at(cursor + 16))
                var compSize = u32at(cursor + 20)
                var uncompSize = u32at(cursor + 24)
                let nameLen = u16at(cursor + 28)
                let extraLen = u16at(cursor + 30)
                let commentLen = u16at(cursor + 32)
                var localOffset = u32at(cursor + 42)
                let nameStart = cursor + 46
                guard nameLen >= 0, nameStart + nameLen <= end else { break }
                let nameBytes = Array(bytes[nameStart..<(nameStart + nameLen)])
                var name = String(decoding: nameBytes, as: UTF8.self)
                // Архивы, собранные на Windows, иногда пишут обратные слэши.
                if name.contains("\\") { name = name.replacingOccurrences(of: "\\", with: "/") }

                // ZIP64: разбираем поле 0x0001, если размеры не влезли в 32 бита.
                if compSize == 0xFFFF_FFFF || uncompSize == 0xFFFF_FFFF || localOffset == 0xFFFF_FFFF {
                    var p = nameStart + nameLen
                    let extraEnd = min(p + extraLen, end)
                    while p + 4 <= extraEnd {
                        let headerID = u16at(p)
                        let size = u16at(p + 2)
                        if headerID == 0x0001 {
                            var q = p + 4
                            if uncompSize == 0xFFFF_FFFF, q + 8 <= extraEnd {
                                uncompSize = u64at(bytes, q); q += 8
                            }
                            if compSize == 0xFFFF_FFFF, q + 8 <= extraEnd {
                                compSize = u64at(bytes, q); q += 8
                            }
                            if localOffset == 0xFFFF_FFFF, q + 8 <= extraEnd {
                                localOffset = u64at(bytes, q); q += 8
                            }
                            break
                        }
                        p += 4 + size
                    }
                }

                result.append(ZipEntry(
                    path: name,
                    method: UInt16(method),
                    uncompressedSize: uncompSize,
                    compressedSize: compSize,
                    crc32: crc,
                    localHeaderOffset: localOffset,
                    isDirectory: name.hasSuffix("/")
                ))
                cursor = nameStart + nameLen + extraLen + commentLen
            }
            return (result, cursor)
        }

        let primary = parseEntries(from: cdOffset, stopAt: cdEnd)
        if !primary.entries.isEmpty, primary.end <= cdEnd, cdEnd - primary.end <= 64 {
            return primary.entries
        }

        // Каталог по смещению из EOCD не прочитался (архив с префиксом данных или битым
        // смещением) — ищем цепочку записей, которая заканчивается ровно на границе каталога.
        var candidate = cdEnd - 46
        while candidate >= 0 {
            if u32at(candidate) == 0x0201_4b50 {
                let attempt = parseEntries(from: candidate, stopAt: cdEnd)
                if !attempt.entries.isEmpty, attempt.end <= cdEnd, cdEnd - attempt.end <= 64 {
                    return attempt.entries
                }
            }
            candidate -= 1
        }
        // Каталог так и не прочитался — идём по локальным заголовкам записей с начала файла.
        return scanLocalHeaders(bytes)
    }

    /// Аварийное чтение ZIP: по локальным заголовкам (PK\x03\x04) с начала файла.
    private static func scanLocalHeaders(_ bytes: [UInt8]) -> [ZipEntry] {
        var result: [ZipEntry] = []
        let count = bytes.count
        var i = 0
        while i + 30 <= count, result.count < 100_000 {
            guard bytes[i] == 0x50, bytes[i + 1] == 0x4b, bytes[i + 2] == 0x03, bytes[i + 3] == 0x04 else {
                i += 1
                continue
            }
            let flags = Int(bytes[i + 6]) | (Int(bytes[i + 7]) << 8)
            let method = Int(bytes[i + 8]) | (Int(bytes[i + 9]) << 8)
            var compSize = Int(bytes[i + 18]) | (Int(bytes[i + 19]) << 8) | (Int(bytes[i + 20]) << 16) | (Int(bytes[i + 21]) << 24)
            let uncompSize = Int(bytes[i + 22]) | (Int(bytes[i + 23]) << 8) | (Int(bytes[i + 24]) << 16) | (Int(bytes[i + 25]) << 24)
            let nameLen = Int(bytes[i + 26]) | (Int(bytes[i + 27]) << 8)
            let extraLen = Int(bytes[i + 28]) | (Int(bytes[i + 29]) << 8)
            let nameStart = i + 30
            guard nameLen > 0, nameStart + nameLen <= count else {
                i += 1
                continue
            }
            let nameBytes = Array(bytes[nameStart..<(nameStart + nameLen)])
            var name = String(decoding: nameBytes, as: UTF8.self)
            if name.contains("\\") { name = name.replacingOccurrences(of: "\\", with: "/") }
            let dataStart = nameStart + nameLen + extraLen
            guard dataStart <= count else {
                i += 1
                continue
            }
            if (flags & 0x08) != 0 || compSize == 0 {
                // Размер в локальном заголовке не записан (data descriptor) — границу ищем по следующей записи.
                var next = dataStart
                while next + 4 <= count {
                    if bytes[next] == 0x50, bytes[next + 1] == 0x4b,
                       bytes[next + 2] == 0x03 || bytes[next + 2] == 0x01 || bytes[next + 2] == 0x05 {
                        break
                    }
                    next += 1
                }
                compSize = next - dataStart
            }
            result.append(ZipEntry(path: name,
                                   method: UInt16(method),
                                   uncompressedSize: uncompSize,
                                   compressedSize: compSize,
                                   crc32: 0,
                                   localHeaderOffset: i,
                                   isDirectory: name.hasSuffix("/")))
            i = dataStart + max(compSize, 0)
            if compSize <= 0 { i = dataStart + 1 }
        }
        return result
    }

    // MARK: Диагностика

    struct Diagnostics {
        let size: Int
        let headHex: String
        let tailHex: String
        let localHeaders: Int
        let firstLocalHeader: Int
        let cdRecords: Int
        let eocdRecords: Int
        let eocdOffset: Int
        let totalField: Int
        let cdOffsetField: Int
        let cdSizeField: Int
        let zip64: Bool
        let parsedEntries: Int
        let sample: [String]
    }

    /// Полный отчёт о файле: если каталог архива так и не разобрался, по нему видно,
    /// что это на самом деле за файл, какие в нём сигнатуры ZIP и что написано в EOCD.
    static func diagnose(url: URL) -> Diagnostics {
        let fm = FileManager.default
        let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        let bytes: [UInt8] = (try? Data(contentsOf: url)).map { [UInt8]($0) } ?? []

        var localHeaders = 0
        var firstLocal = -1
        var cdRecords = 0
        var eocdRecords = 0
        var eocdLast = -1
        var i = 0
        let count = bytes.count
        while i + 4 <= count {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4b {
                let b2 = bytes[i + 2], b3 = bytes[i + 3]
                if b2 == 0x03 && b3 == 0x04 {
                    localHeaders += 1
                    if firstLocal < 0 { firstLocal = i }
                } else if b2 == 0x01 && b3 == 0x02 {
                    cdRecords += 1
                } else if b2 == 0x05 && b3 == 0x06 {
                    eocdRecords += 1
                    eocdLast = i
                }
            }
            i += 1
        }

        var total = 0
        var cdSize = 0
        var cdOffset = 0
        var zip64 = false
        if eocdLast >= 0, eocdLast + 22 <= count {
            total = Int(bytes[eocdLast + 10]) | (Int(bytes[eocdLast + 11]) << 8)
            cdSize = Int(UInt32(bytes[eocdLast + 12]) | (UInt32(bytes[eocdLast + 13]) << 8) | (UInt32(bytes[eocdLast + 14]) << 16) | (UInt32(bytes[eocdLast + 15]) << 24))
            cdOffset = Int(UInt32(bytes[eocdLast + 16]) | (UInt32(bytes[eocdLast + 17]) << 8) | (UInt32(bytes[eocdLast + 18]) << 16) | (UInt32(bytes[eocdLast + 19]) << 24))
            zip64 = eocdLast >= 20 && bytes[eocdLast - 20] == 0x50 && bytes[eocdLast - 19] == 0x4b && bytes[eocdLast - 18] == 0x06 && bytes[eocdLast - 17] == 0x07
        }

        let entries = (try? ZipArchive(url: url))?.entries ?? []
        return Diagnostics(size: size,
                           headHex: hexBytes(Array(bytes.prefix(24))),
                           tailHex: hexBytes(Array(bytes.suffix(24))),
                           localHeaders: localHeaders,
                           firstLocalHeader: firstLocal,
                           cdRecords: cdRecords,
                           eocdRecords: eocdRecords,
                           eocdOffset: eocdLast,
                           totalField: total,
                           cdOffsetField: cdOffset,
                           cdSizeField: cdSize,
                           zip64: zip64,
                           parsedEntries: entries.count,
                           sample: entries.prefix(6).map { $0.path })
    }

    private static func hexBytes(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined()
    }

    private func u16(_ o: Int) -> UInt16 { UInt16(bytes[o]) | (UInt16(bytes[o + 1]) << 8) }
    private func u32(_ o: Int) -> UInt32 {
        UInt32(bytes[o]) | (UInt32(bytes[o + 1]) << 8) | (UInt32(bytes[o + 2]) << 16) | (UInt32(bytes[o + 3]) << 24)
    }
}

private func u64at(_ bytes: [UInt8], _ o: Int) -> Int {
    var v: UInt64 = 0
    for k in 0..<8 { v |= UInt64(bytes[o + k]) << (8 * UInt64(k)) }
    return Int(truncatingIfNeeded: v)
}

// MARK: - Writer

enum ZipWriter {
    /// Папки и файлы, которые не стоит сжимать: JPEG/PNG уже сжаты.
    private static let storeExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "mp4", "mov", "zip"]

    /// Упаковывает содержимое папки в ZIP-файл (потоково, чтобы не держать всё в памяти).
    static func archive(directory: URL, to destination: URL) throws {
        let fm = FileManager.default
        var files: [String] = []
        var directories: Set<String> = []
        if let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
                let isDir = values?.isDirectory ?? false
                let relative = url.path.replacingOccurrences(of: directory.path + "/", with: "")
                if isDir {
                    directories.insert(relative + "/")
                } else if !relative.isEmpty {
                    files.append(relative)
                    var parent = (relative as NSString).deletingLastPathComponent
                    while !parent.isEmpty && parent != "." {
                        directories.insert(parent + "/")
                        parent = (parent as NSString).deletingLastPathComponent
                    }
                }
            }
        }
        files.sort()
        // В инспекторе и в установщиках ожидаются и папки, и файлы.
        let dirList = directories.filter { d in !files.contains(String(d.dropLast())) }.sorted()

        let out = try OutputStream(url: destination)
        var central: [CentralRecord] = []
        var offset: UInt64 = 0
        let timestamp = currentDosTime()

        func writeEntry(path: String, data: Data, compress: Bool) throws {
            let raw = [UInt8](data)
            let crc = CRC32.compute(raw)
            var method: UInt16 = 0
            var payload = data
            if compress && !data.isEmpty, let deflated = RawDeflate.compress(data), deflated.count < data.count {
                method = 8
                payload = deflated
            }
            let name = Array(path.utf8)
            let flags: UInt16 = 0x0800 // имена в UTF-8
            var header = Data()
            header.appendLE32(0x0403_4b50)
            header.appendLE16(20)
            header.appendLE16(flags)
            header.appendLE16(method)
            header.appendLE16(timestamp.time)
            header.appendLE16(timestamp.date)
            header.appendLE32(crc)
            header.appendLE32(UInt32(payload.count))
            header.appendLE32(UInt32(data.count))
            header.appendLE16(UInt16(name.count))
            header.appendLE16(0)
            header.append(contentsOf: name)
            try out.write(header)
            if !payload.isEmpty { try out.write(payload) }
            central.append(CentralRecord(path: path, method: method, flags: flags, crc: crc,
                                         compressedSize: UInt32(payload.count), uncompressedSize: UInt32(data.count),
                                         offset: UInt32(offset), time: timestamp.time, date: timestamp.date))
            offset += UInt64(header.count + payload.count)
        }

        for d in dirList {
            try writeEntry(path: d, data: Data(), compress: false)
        }
        for f in files {
            let url = directory.appendingPathComponent(f)
            let data = try Data(contentsOf: url)
            let ext = (f as NSString).pathExtension.lowercased()
            try writeEntry(path: f, data: data, compress: !storeExtensions.contains(ext))
        }

        let cdStart = offset
        var centralData = Data()
        for record in central {
            let name = Array(record.path.utf8)
            centralData.appendLE32(0x0201_4b50)
            centralData.appendLE16(20)
            centralData.appendLE16(20)
            centralData.appendLE16(record.flags)
            centralData.appendLE16(record.method)
            centralData.appendLE16(record.time)
            centralData.appendLE16(record.date)
            centralData.appendLE32(record.crc)
            centralData.appendLE32(record.compressedSize)
            centralData.appendLE32(record.uncompressedSize)
            centralData.appendLE16(UInt16(name.count))
            centralData.appendLE16(0)
            centralData.appendLE16(0)
            centralData.appendLE16(0)
            centralData.appendLE16(0)
            centralData.appendLE32(0)
            centralData.appendLE32(record.offset)
            centralData.append(contentsOf: name)
        }
        try out.write(centralData)

        var eocd = Data()
        eocd.appendLE32(0x0605_4b50)
        eocd.appendLE16(0)
        eocd.appendLE16(0)
        eocd.appendLE16(UInt16(central.count))
        eocd.appendLE16(UInt16(central.count))
        eocd.appendLE32(UInt32(centralData.count))
        eocd.appendLE32(UInt32(cdStart))
        eocd.appendLE16(0)
        try out.write(eocd)
        try out.close()
    }

    private struct CentralRecord {
        let path: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let offset: UInt32
        let time: UInt16
        let date: UInt16
    }

    private static func currentDosTime() -> (time: UInt16, date: UInt16) {
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let year: Int = max(1980, comps.year ?? 2024)
        let month: Int = comps.month ?? 1
        let day: Int = comps.day ?? 1
        let hour: Int = comps.hour ?? 0
        let minute: Int = comps.minute ?? 0
        let second: Int = comps.second ?? 0

        let dateValue: Int = ((year - 1980) << 9) | (month << 5) | day
        let timeValue: Int = (hour << 11) | (minute << 5) | (second / 2)
        let time = UInt16(truncatingIfNeeded: timeValue)
        let date = UInt16(truncatingIfNeeded: dateValue)
        return (time, date)
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}

/// Потоковая запись в файл через FileHandle.
private final class OutputStream {
    private let handle: FileHandle
    private var buffer = Data()

    init(url: URL) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        fm.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
    }

    func write(_ data: Data) throws {
        buffer.append(data)
        if buffer.count > 4 * 1024 * 1024 {
            try flush()
        }
    }

    func flush() throws {
        guard !buffer.isEmpty else { return }
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    func close() throws {
        try flush()
        try handle.close()
    }
}
