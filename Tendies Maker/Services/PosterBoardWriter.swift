//
//  PosterBoardWriter.swift
//  Tendies Maker
//
//  Применение .tendies прямо на iPhone: hotd0g (побег из песочницы) даёт доступ
//  к контейнеру PosterBoard, куда и копируются дескрипторы обоев.
//

import Foundation

enum PosterBoardWriter {
    struct InstallResult {
        let ok: Bool
        let message: String
        let installedPath: String?
    }

    struct LastInstall: Codable {
        let path: String
        let name: String
        let date: Date
    }

    private static let defaultsKey = "tendies.posterboard.lastInstall"

    static var lastInstall: LastInstall? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LastInstall.self, from: data)
    }

    private static func saveLastInstall(_ value: LastInstall?) {
        if let value {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(value) {
                UserDefaults.standard.set(data, forKey: defaultsKey)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }

    /// Открывает приложение PosterBoard (частный вызов LSApplicationWorkspace, безопасно).
    static func openPosterBoard() -> Bool {
        tm_open_app("com.apple.PosterBoard")
    }

    // MARK: - Установка

    static func install(tendiesURL: URL, name: String, progress: (String) -> Void) -> InstallResult {
        let fm = FileManager.default

        progress("Подключаемся к siriactionsd (hotd0g)…")
        let grant = Hotd0gBridge.shared.grantContainers()
        guard grant.ok else {
            return InstallResult(ok: false,
                                 message: "hotd0g не сработал: \(grant.detail). Побег работает на iOS 15–27.3; если только что обновлялись — перезагрузите iPhone и повторите.",
                                 installedPath: nil)
        }
        progress("Доступ к контейнерам приложений получен (\(grant.detail))")

        progress("Ищем контейнер PosterBoard…")
        guard let container = posterBoardContainer() else {
            return InstallResult(ok: false, message: "Среди контейнеров не нашёлся PosterBoard.", installedPath: nil)
        }
        progress("PosterBoard найден: \(container.lastPathComponent)")

        guard let collections = collectionsPosterDirectory(in: container) else {
            return InstallResult(ok: false,
                                 message: "В PosterBoard нет папки com.apple.WallpaperKit.CollectionsPoster. Откройте редактор экрана блокировки один раз и повторите.",
                                 installedPath: nil)
        }
        progress("Папка CollectionsPoster найдена")

        do {
            let archive = try ZipArchive(url: tendiesURL)
            let entries = archive.entries.filter { !$0.isDirectory && $0.path.hasPrefix("descriptors/") }
            guard !entries.isEmpty else {
                return InstallResult(ok: false, message: "В файле нет папки descriptors — это не .tendies формата descriptor.", installedPath: nil)
            }

            let newUUID = UUID().uuidString
            let destRoot = collections.appendingPathComponent(newUUID)
            var written = 0
            var bytes: Int64 = 0
            for entry in entries {
                let parts = entry.path.split(separator: "/")
                guard parts.count > 2 else { continue }
                let relative = parts.dropFirst(2).joined(separator: "/")
                let dest = destRoot.appendingPathComponent(relative)
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try archive.data(for: entry)
                try data.write(to: dest, options: .atomic)
                written += 1
                bytes += Int64(data.count)
            }
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: destRoot.path)
            saveLastInstall(LastInstall(path: destRoot.path, name: name, date: Date()))
            progress("Записано файлов: \(written) (\(formatBytes(bytes)))")
            return InstallResult(ok: true,
                                 message: "Обои «\(name)» установлены в PosterBoard. Перезагрузите iPhone и выберите их в редакторе экрана блокировки, раздел Collections.",
                                 installedPath: destRoot.path)
        } catch {
            return InstallResult(ok: false, message: "Не удалось записать .tendies: \(error.localizedDescription)", installedPath: nil)
        }
    }

    // MARK: - Откат

    static func undoLastInstall() -> InstallResult {
        guard let last = lastInstall else {
            return InstallResult(ok: false, message: "Нет установок для отмены.", installedPath: nil)
        }
        let grant = Hotd0gBridge.shared.grantContainers()
        guard grant.ok else {
            return InstallResult(ok: false, message: "hotd0g не сработал: \(grant.detail)", installedPath: nil)
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: last.path) {
            do {
                try fm.removeItem(atPath: last.path)
            } catch {
                return InstallResult(ok: false, message: "Не удалось удалить папку установки: \(error.localizedDescription)", installedPath: nil)
            }
        }
        saveLastInstall(nil)
        return InstallResult(ok: true, message: "Установка «\(last.name)» отменена. Перезагрузите iPhone, чтобы обои исчезли из редактора.", installedPath: nil)
    }

    // MARK: - Поиск контейнеров

    static func posterBoardContainer() -> URL? {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: Hotd0gBridge.containersRoot)
        guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { return nil }
        var fallback: URL?
        for name in entries {
            let base = root.appendingPathComponent(name)
            let meta = base.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            if let data = try? Data(contentsOf: meta),
               let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
               let plist = object as? [String: Any],
               let identifier = plist["MCMMetadataIdentifier"] as? String,
               identifier == "com.apple.PosterBoard" {
                return base
            }
            if fallback == nil {
                let support = base.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: support.path, isDirectory: &isDir), isDir.boolValue {
                    fallback = base
                }
            }
        }
        return fallback
    }

    static func collectionsPosterDirectory(in container: URL) -> URL? {
        let fm = FileManager.default
        let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
        let target = "com.apple.WallpaperKit.CollectionsPoster"

        for number in ["61", "59", "60", "62", "58"] {
            let candidate = store.appendingPathComponent(number)
                .appendingPathComponent("Extensions")
                .appendingPathComponent(target)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                return candidate
            }
        }

        if let enumerator = fm.enumerator(at: store, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                guard url.lastPathComponent == target else { continue }
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    return url
                }
            }
        }
        return nil
    }
}
