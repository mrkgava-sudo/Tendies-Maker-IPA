//
//  PairingStore.swift
//  Tendies Maker
//
//  Pairing-файл (mobile device pairing record): импорт, проверка, хранение.
//  Нужен для SideStore, StikDebug, AirCard и других инструментов доступа к устройству.
//

import Foundation
import Security
import Combine

struct PairingCheck: Codable, Hashable {
    let title: String
    let ok: Bool
    let detail: String
}

struct PairingRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let storedName: String
    let originalName: String
    let importedAt: Date
    let fileSize: Int64
    let udid: String?
    let certSummary: String?
    let checks: [PairingCheck]
    let extraKeys: [String]
    let isValid: Bool
}

struct PairingInspection {
    let udid: String?
    let certSummary: String?
    let checks: [PairingCheck]
    let extraKeys: [String]
    let isValid: Bool
}

enum PairingParser {
    private static let requiredKeys: [(key: String, title: String)] = [
        ("devicecertificate", "DeviceCertificate"),
        ("hostcertificate", "HostCertificate"),
        ("hostprivatekey", "HostPrivateKey"),
        ("rootcertificate", "RootCertificate"),
        ("rootprivatekey", "RootPrivateKey")
    ]

    static func inspect(data: Data, fileName: String) -> PairingInspection {
        var checks: [PairingCheck] = []
        var extraKeys: [String] = []
        var udid: String?
        var certSummary: String?

        guard let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let plist = object as? [String: Any], !plist.isEmpty else {
            checks.append(PairingCheck(title: "Формат файла", ok: false, detail: "Не plist или файл повреждён"))
            return PairingInspection(udid: udidFromName(fileName), certSummary: nil, checks: checks, extraKeys: extraKeys, isValid: false)
        }

        let lowered = Dictionary(plist.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        checks.append(PairingCheck(title: "Формат файла", ok: true, detail: "plist с \(plist.count) ключами"))

        var allRequiredPresent = true
        for (key, title) in requiredKeys {
            let value = lowered[key]
            let present = value != nil
            var ok = present
            var detail = present ? "найден" : "отсутствует"
            if let data = value as? Data {
                if data.isEmpty {
                    ok = false
                    detail = "пустой"
                } else if key.hasSuffix("certificate") {
                    if SecCertificateCreateWithData(nil, data as CFData) == nil {
                        ok = false
                        detail = "данные не похожи на сертификат"
                    } else {
                        detail = "сертификат корректен (\(data.count) байт)"
                        if key == "devicecertificate", certSummary == nil,
                           let cert = SecCertificateCreateWithData(nil, data as CFData) {
                            certSummary = SecCertificateCopySubjectSummary(cert) as String?
                        }
                    }
                } else {
                    detail = "ключ на месте (\(data.count) байт)"
                }
            } else if let string = value as? String {
                if string.isEmpty {
                    ok = false
                    detail = "пустое значение"
                } else {
                    detail = "ключ на месте (строка, \(string.count) симв.)"
                }
            } else if present {
                detail = "значение другого типа"
            }
            if !ok { allRequiredPresent = false }
            checks.append(PairingCheck(title: title, ok: ok, detail: detail))
        }

        // EscrowBag — необязательный, но полезный
        if let escrow = lowered["escrowbag"] as? Data {
            checks.append(PairingCheck(title: "EscrowBag", ok: !escrow.isEmpty,
                                       detail: escrow.isEmpty ? "пустой" : "на месте (\(escrow.count) байт)"))
        } else {
            checks.append(PairingCheck(title: "EscrowBag", ok: true, detail: "необязателен, отсутствует"))
        }

        // UDID: ищем в значениях и в имени файла
        for key in ["udid", "uniquedeviceid", "deviceudid"] {
            if let id = lowered[key] as? String, !id.isEmpty {
                udid = id
                break
            }
        }
        if udid == nil { udid = udidFromName(fileName) }
        if let udid {
            checks.append(PairingCheck(title: "UDID", ok: true, detail: udid))
        } else {
            checks.append(PairingCheck(title: "UDID", ok: true, detail: "не указан (обычно есть в имени файла)"))
        }

        let known = Set(requiredKeys.map { $0.key } + ["escrowbag", "udid", "uniquedeviceid", "deviceudid", "systembuid", "hostid"])
        extraKeys = plist.keys.filter { !known.contains($0.lowercased()) }.sorted()

        return PairingInspection(udid: udid, certSummary: certSummary, checks: checks,
                                 extraKeys: extraKeys, isValid: allRequiredPresent)
    }

    static func udidFromName(_ fileName: String) -> String? {
        let name = (fileName as NSString).deletingPathExtension
        let patterns = [
            "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}",
            "\\b[0-9A-Fa-f]{40}\\b",
            "\\b[0-9A-Fa-f]{24}\\b"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
               let range = Range(match.range, in: name) {
                return String(name[range]).uppercased()
            }
        }
        return nil
    }
}

@MainActor
final class PairingStore: ObservableObject {
    @Published private(set) var records: [PairingRecord] = []

    private let fm = FileManager.default
    private var directory: URL
    private var indexURL: URL

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = docs.appendingPathComponent("Pairing", isDirectory: true)
        indexURL = directory.appendingPathComponent("index.json")
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([PairingRecord].self, from: data) {
            records = decoded.filter { fm.fileExists(atPath: directory.appendingPathComponent($0.storedName).path) }
                .sorted { $0.importedAt > $1.importedAt }
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(records) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    func fileURL(for record: PairingRecord) -> URL {
        directory.appendingPathComponent(record.storedName)
    }

    @discardableResult
    func importFile(at url: URL) throws -> PairingRecord {
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let original = url.lastPathComponent
        let inspection = PairingParser.inspect(data: data, fileName: original)
        let id = UUID()
        let ext = url.pathExtension.isEmpty ? "plist" : url.pathExtension
        let storedName = "pairing-\(id.uuidString.prefix(8)).\(ext)"
        let dest = directory.appendingPathComponent(storedName)
        try data.write(to: dest, options: .atomic)

        let record = PairingRecord(
            id: id,
            storedName: storedName,
            originalName: original,
            importedAt: Date(),
            fileSize: Int64(data.count),
            udid: inspection.udid,
            certSummary: inspection.certSummary,
            checks: inspection.checks,
            extraKeys: inspection.extraKeys,
            isValid: inspection.isValid
        )
        records.insert(record, at: 0)
        save()
        return record
    }

    func delete(_ record: PairingRecord) {
        try? fm.removeItem(at: fileURL(for: record))
        records.removeAll { $0.id == record.id }
        save()
    }
}
