//
//  ApplyLog.swift
//  Tendies Maker
//
//  Журнал применения обоев и чтение crash.log, который пишут обработчики из Hotd0gSafe.m.
//  Оба файла лежат в Documents — их видно в приложении «Файлы».
//

import Foundation

enum ApplyLog {
    private static let lock = NSLock()
    private static let maxBytes = 128 * 1024

    private static var documentsURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    static var logURL: URL? {
        documentsURL?.appendingPathComponent("apply.log")
    }

    static var crashLogURL: URL {
        if let url = documentsURL?.appendingPathComponent("crash.log") { return url }
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("crash.log")
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }

    /// Дописывает строку в Documents/apply.log.
    static func add(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = logURL else { return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil)
        }
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxBytes {
            trim(url, keepingBytes: 48 * 1024)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        let text = "[\(stamp())] \(line)\n"
        try? handle.write(contentsOf: Data(text.utf8))
    }

    private static func trim(_ url: URL, keepingBytes keep: Int) {
        guard let data = try? Data(contentsOf: url), data.count > keep else { return }
        let tail = data.suffix(keep)
        // начинаем с целой строки
        if let newline = tail.firstIndex(of: 0x0A) {
            let slice = tail[tail.index(after: newline)...]
            try? Data(slice).write(to: url, options: .atomic)
        } else {
            try? Data(tail).write(to: url, options: .atomic)
        }
    }

    /// Последние строки журнала (для показа в окне «Применить»).
    static func recent(_ count: Int) -> [String] {
        guard let url = logURL, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").suffix(count).map(String.init)
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        if let url = logURL { try? FileManager.default.removeItem(at: url) }
    }

    /// Строки применения, начатого после последнего запуска приложения и не доведённого до конца
    /// (приложение убили без сигнала — например, из-за нехватки памяти).
    static var interruptedAttemptLines: [String] {
        guard let url = logURL, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n").map(String.init)
        guard let marker = lines.lastIndex(where: { $0.contains("--- запуск приложения ---") }) else { return [] }
        let after = Array(lines.suffix(from: lines.index(after: marker)))
        guard !after.isEmpty else { return [] }
        if after.contains(where: { $0.contains("Записано дескрипторов") || $0.contains("отмена установки") }) {
            return []
        }
        guard after.contains(where: { $0.contains("Распаковываем") || $0.contains("Файл:") || $0.contains("hotd0g:") }) else { return [] }
        return Array(after.suffix(16))
    }

    /// Текст последнего падения из Documents/crash.log, если он есть.
    static var crashLogText: String? {
        let url = crashLogURL
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count > 1400 {
            return String(trimmed.suffix(1400))
        }
        return trimmed
    }

    static func clearCrashLog() {
        try? FileManager.default.removeItem(at: crashLogURL)
    }

    /// Отчёт о разборе .tendies — его можно приложить в чат из приложения «Файлы».
    static var reportURL: URL {
        if let url = documentsURL?.appendingPathComponent("tendies-report.txt") { return url }
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tendies-report.txt")
    }

    static func writeReport(_ text: String) {
        try? Data(text.utf8).write(to: reportURL, options: .atomic)
    }
}
