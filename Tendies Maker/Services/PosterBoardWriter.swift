//
//  PosterBoardWriter.swift
//  Tendies Maker
//
//  Экспериментальная запись .tendies в контейнер PosterBoard.
//  Работает только если приложению доступны чужие контейнеры
//  (побег из песочницы вроде hotd0g/worse_query, jailbreak или симулятор).
//

import Foundation

enum PosterBoardWriter {
    struct WriteResult {
        let ok: Bool
        let message: String
        let installedPath: String?
    }

    static func attemptInstall(tendiesURL: URL) -> WriteResult {
        let fm = FileManager.default
        let containersBase = "/private/var/mobile/Containers/Data/Application"

        guard let appFolders = try? fm.contentsOfDirectory(atPath: containersBase) else {
            return WriteResult(ok: false,
                               message: "Нет доступа к /private/var/mobile/Containers/Data/Application. Обычное приложение видит только свой контейнер — нужна сборка с побегом из песочницы (hotd0g / worse_query) или jailbreak. Файл .tendies можно применить через Nugget, AirCard или TendiesWallpaper.",
                               installedPath: nil)
        }

        // Ищем контейнер PosterBoard с хранилищем расширений.
        var posterStore: URL?
        for app in appFolders {
            let support = URL(fileURLWithPath: containersBase)
                .appendingPathComponent(app)
                .appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: support.path, isDirectory: &isDir), isDir.boolValue {
                posterStore = support
                break
            }
        }
        guard let store = posterStore else {
            return WriteResult(ok: false,
                               message: "Контейнер PosterBoard не найден. Скорее всего, приложение работает в своей песочнице без побега наружу.",
                               installedPath: nil)
        }

        // Ищем папку CollectionsPoster (номер может отличаться: 59 на iOS 16, 61 на iOS 17+).
        let extensionName = "com.apple.WallpaperKit.CollectionsPoster"
        var collectionsDir: URL?
        if let enumerator = fm.enumerator(at: store, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                if url.lastPathComponent == extensionName {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                        collectionsDir = url
                        break
                    }
                }
            }
        }
        guard let target = collectionsDir else {
            return WriteResult(ok: false,
                               message: "В контейнере PosterBoard нет папки \(extensionName). Возможно, обои ещё ни разу не открывались.",
                               installedPath: nil)
        }

        do {
            let archive = try ZipArchive(url: tendiesURL)
            let descriptorFiles = archive.entries.filter { entry in
                !entry.isDirectory && entry.path.hasPrefix("descriptors/")
            }
            guard !descriptorFiles.isEmpty else {
                return WriteResult(ok: false, message: "В файле нет папки descriptors — это не .tendies формата descriptor.", installedPath: nil)
            }

            // random UUID для установки, чтобы не конфликтовать с существующими.
            let newUUID = UUID().uuidString
            var written = 0
            for entry in descriptorFiles {
                let parts = entry.path.split(separator: "/")
                guard parts.count > 2 else { continue }
                let relative = parts.dropFirst(2).joined(separator: "/")
                let dest = target.appendingPathComponent(newUUID).appendingPathComponent(relative)
                let dir = dest.deletingLastPathComponent()
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try archive.data(for: entry)
                try data.write(to: dest, options: .atomic)
                written += 1
            }
            return WriteResult(ok: true,
                               message: "Записано файлов: \(written). Перезагрузите устройство (или перезапустите PosterBoard) и выберите обои в редакторе экрана блокировки.",
                               installedPath: target.appendingPathComponent(newUUID).path)
        } catch {
            return WriteResult(ok: false, message: "Не удалось распаковать .tendies: \(error.localizedDescription)", installedPath: nil)
        }
    }
}
