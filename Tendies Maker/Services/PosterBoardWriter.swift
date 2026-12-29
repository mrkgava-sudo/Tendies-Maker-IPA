//
//  PosterBoardWriter.swift
//  Tendies Maker
//
//  Применение .tendies прямо на iPhone по той же схеме, что и в mond:
//  hotd0g (побег из песочницы) даёт доступ к контейнеру PosterBoard, а дескрипторы
//  кладутся в .../PRBPosterExtensionDataStore/<версия>/Extensions/<расширение>/descriptors/<UUID>/
//

import Foundation

enum PosterBoardWriter {
    struct InstallResult {
        let ok: Bool
        let message: String
        let installedPath: String?
    }

    struct LastInstall: Codable {
        let paths: [String]
        let name: String
        let date: Date

        init(paths: [String], name: String, date: Date) {
            self.paths = paths
            self.name = name
            self.date = date
        }

        private enum CodingKeys: String, CodingKey {
            case paths, path, name, date
        }

        // Старая запись хранила одну папку в поле path — читаем и её.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let list = try c.decodeIfPresent([String].self, forKey: .paths) {
                paths = list
            } else if let single = try c.decodeIfPresent(String.self, forKey: .path) {
                paths = [single]
            } else {
                paths = []
            }
            name = try c.decode(String.self, forKey: .name)
            date = try c.decode(Date.self, forKey: .date)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(paths, forKey: .paths)
            try c.encode(name, forKey: .name)
            try c.encode(date, forKey: .date)
        }
    }

    private static let defaultsKey = "tendies.posterboard.lastInstall"

    private static let collectionsExt = "com.apple.WallpaperKit.CollectionsPoster"
    private static let photosExt = "com.apple.PhotosUIPrivate.PhotosPosterProvider"
    private static let containerRoots = [
        "/private/var/mobile/Containers/Data/Application",
        "/private/var/mobile/Containers/Data/InternalDaemon",
        "/private/var/mobile/Containers/Data/PluginKitPlugin",
    ]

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
        func step(_ line: String) {
            ApplyLog.add(line)
            progress(line)
        }

        step("Файл: \(tendiesURL.lastPathComponent)")

        // 1. Распаковываем архив во временную папку (свою, без побега).
        step("Распаковываем .tendies…")
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("tendies-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }
        let extracted: [String]
        do {
            extracted = try extract(tendiesURL, to: tempRoot)
        } catch {
            return InstallResult(ok: false,
                                 message: "Не удалось распаковать .tendies: \(error.localizedDescription)",
                                 installedPath: nil)
        }
        step("Распаковано файлов: \(extracted.count)")

        let descriptors = normalize(findDescriptors(in: tempRoot))
        let descriptorCount = descriptors.values.reduce(0) { $0 + $1.count }
        let extNames = descriptors.keys.sorted().joined(separator: ", ")
        step("Дескрипторов в архиве: \(descriptorCount) (\(extNames))")
        guard descriptorCount > 0 else {
            let d = ZipArchive.diagnose(url: tendiesURL)
            var lines: [String] = ["В архиве нет дескрипторов (папка descriptors/)."]
            lines.append("файл \(d.size) Б · распаковано \(extracted.count) · записей \(d.parsedEntries)")
            lines.append("начало \(d.headHex) · конец \(d.tailHex)")
            lines.append("EOCD @\(d.eocdOffset): всего \(d.totalField), CD @\(d.cdOffsetField)/\(d.cdSizeField)\(d.zip64 ? " zip64" : "")")
            if !d.sample.isEmpty {
                lines.append("записи: " + d.sample.joined(separator: " · "))
            }
            return InstallResult(ok: false,
                                 message: lines.joined(separator: "\n"),
                                 installedPath: nil)
        }

        // 2. Побег из песочницы.
        step("hotd0g: подключаемся к siriactionsd…")
        let grant = Hotd0gBridge.shared.grantContainers()
        guard grant.ok else {
            return InstallResult(ok: false,
                                 message: "hotd0g не сработал: \(grant.detail). Побег работает на iOS 15–27.3; если только что обновлялись — перезагрузите iPhone и повторите.",
                                 installedPath: nil)
        }
        step("hotd0g: доступ к контейнерам получен (\(grant.detail))")

        // 3. Контейнер PosterBoard.
        step("Ищем контейнер PosterBoard…")
        guard let container = posterBoardContainer() else {
            return InstallResult(ok: false,
                                 message: "Среди контейнеров не нашёлся PosterBoard. Откройте приложение PosterBoard один раз и повторите.",
                                 installedPath: nil)
        }
        ApplyLog.add("PosterBoard: \(container.path)")

        guard let store = extensionStore(in: container) else {
            return InstallResult(ok: false,
                                 message: "В PosterBoard нет папки PRBPosterExtensionDataStore. Откройте редактор экрана блокировки один раз и повторите.",
                                 installedPath: nil)
        }
        step("Хранилище расширений: \(store.lastPathComponent)")

        let extensionsRoot = store.appendingPathComponent("Extensions")
        var writtenPaths: [String] = []
        var written = 0
        var lastError: String?

        for (ext, folders) in descriptors.sorted(by: { $0.key < $1.key }) {
            let destRoot = extensionsRoot.appendingPathComponent(ext).appendingPathComponent("descriptors")
            do {
                try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
                let existing = (try? fm.contentsOfDirectory(atPath: destRoot.path))?.count ?? -1
                ApplyLog.add("\(ext): дескрипторов до записи \(existing)")
                for folder in folders {
                    let dest = destRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                    try copyContents(of: folder, into: dest)
                    randomizeIDs(in: dest)
                    written += 1
                    writtenPaths.append(dest.path)
                    ApplyLog.add("записан \(ext)/descriptors/\(dest.lastPathComponent)")
                }
            } catch {
                lastError = "\(ext): \(error.localizedDescription)"
                ApplyLog.add("ошибка записи — \(lastError ?? "")")
            }
        }

        guard written > 0 else {
            return InstallResult(ok: false,
                                 message: "Не удалось записать дескрипторы\(lastError.map { ": \($0)" } ?? ""). Откройте PosterBoard один раз и повторите.",
                                 installedPath: nil)
        }

        if let first = writtenPaths.first {
            let descriptorsDir = (first as NSString).deletingLastPathComponent
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: descriptorsDir)
        }
        saveLastInstall(LastInstall(paths: writtenPaths, name: name, date: Date()))
        step("Записано дескрипторов: \(written)")
        return InstallResult(ok: true,
                             message: "Готово: обои «\(name)» записаны (\(written)). Откройте PosterBoard и закройте его из списка приложений, затем перезагрузите iPhone и выберите обои в редакторе экрана блокировки, раздел Collections.",
                             installedPath: writtenPaths.first)
    }

    // MARK: - Откат

    static func undoLastInstall() -> InstallResult {
        guard let last = lastInstall else {
            return InstallResult(ok: false, message: "Нет установок для отмены.", installedPath: nil)
        }
        ApplyLog.add("отмена установки: \(last.paths.count) папок")
        let grant = Hotd0gBridge.shared.grantContainers()
        guard grant.ok else {
            return InstallResult(ok: false, message: "hotd0g не сработал: \(grant.detail)", installedPath: nil)
        }
        let fm = FileManager.default
        var removed = 0
        for path in last.paths where fm.fileExists(atPath: path) {
            do {
                try fm.removeItem(atPath: path)
                removed += 1
            } catch {
                return InstallResult(ok: false, message: "Не удалось удалить папку установки: \(error.localizedDescription)", installedPath: nil)
            }
        }
        saveLastInstall(nil)
        return InstallResult(ok: true,
                             message: "Установка «\(last.name)» отменена (удалено папок: \(removed)). Откройте PosterBoard и закройте его из списка приложений, чтобы обои исчезли.",
                             installedPath: nil)
    }

    // MARK: - Архив

    private static func extract(_ archiveURL: URL, to destination: URL) throws -> [String] {
        let fm = FileManager.default
        let archive = try ZipArchive(url: archiveURL)
        ApplyLog.add("записей в архиве: \(archive.entries.count)")
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let base = destination.standardizedFileURL.path
        var written: [String] = []
        for entry in archive.entries where !entry.isDirectory {
            let parts = entry.path.split(separator: "/").map(String.init)
            if parts.isEmpty || parts.contains("..") { continue }
            if parts.contains("__MACOSX") || parts.last == ".DS_Store" { continue }
            let fileURL = destination.appendingPathComponent(entry.path)
            guard fileURL.standardizedFileURL.path.hasPrefix(base + "/") else { continue }
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try archive.data(for: entry)
            try data.write(to: fileURL, options: .atomic)
            written.append(entry.path)
        }
        ApplyLog.add("распаковано файлов: \(written.count)")
        return written
    }

    // MARK: - Поиск дескрипторов в архиве

    private static func findDescriptors(in root: URL) -> [String: [URL]] {
        let fm = FileManager.default
        var result: [String: [URL]] = [:]
        let top = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []

        // 1. Раскладка «container/…» — копия хранилища PosterBoard.
        if let container = top.first(where: { $0.lastPathComponent.lowercased() == "container" }) {
            let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
            if let extRoot = storeRoot(in: store)?.appendingPathComponent("Extensions") {
                let extDirs = (try? fm.contentsOfDirectory(at: extRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                for ext in extDirs {
                    let d = ext.appendingPathComponent("descriptors")
                    if isDirectory(d) {
                        result[ext.lastPathComponent, default: []].append(contentsOf: descriptorFolders(in: d))
                    }
                }
            }
            if !result.isEmpty { return result }
        }

        // 2. Обычная раскладка .tendies: descriptor(s)/, ordered-descriptor(s)/, video-descriptor(s)/.
        for dir in top where isDirectory(dir) {
            switch dir.lastPathComponent.lowercased() {
            case "video-descriptor", "video-descriptors":
                result[photosExt, default: []].append(contentsOf: descriptorFolders(in: dir))
            case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors":
                result[collectionsExt, default: []].append(contentsOf: descriptorFolders(in: dir))
            default:
                continue
            }
        }
        if !result.isEmpty { return result }

        // 3. Любая глубина: папки с com.apple.posterkit.provider.descriptor.identifier.
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let dir as URL in enumerator where isDirectory(dir) {
                guard dir.lastPathComponent != "__MACOSX" else { continue }
                let ext = dir.lastPathComponent.lowercased().hasPrefix("video") ? photosExt : collectionsExt
                if isDescriptorContainer(dir) || isDescriptor(dir) {
                    result[ext, default: []].append(contentsOf: descriptorFolders(in: dir))
                }
            }
        }
        return result
    }

    private static func descriptorFolders(in dir: URL) -> [URL] {
        if isDescriptor(dir) { return [dir] }
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return children.filter { $0.lastPathComponent != "__MACOSX" && isDirectory($0) }
    }

    private static func isDescriptorContainer(_ dir: URL) -> Bool {
        switch dir.lastPathComponent.lowercased() {
        case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors",
             "video-descriptor", "video-descriptors":
            return true
        default:
            return false
        }
    }

    private static func isDescriptor(_ dir: URL) -> Bool {
        let child = dir.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
        return FileManager.default.fileExists(atPath: child.path)
    }

    /// Убирает повторы и вложенные папки из найденных дескрипторов.
    private static func normalize(_ map: [String: [URL]]) -> [String: [URL]] {
        var out: [String: [URL]] = [:]
        for (ext, urls) in map {
            var seen = Set<String>()
            var kept: [URL] = []
            for url in urls {
                let path = url.standardizedFileURL.path
                if seen.insert(path).inserted { kept.append(url) }
            }
            let paths = kept.map { $0.standardizedFileURL.path }
            out[ext] = kept.filter { url in
                let p = url.standardizedFileURL.path
                return !paths.contains { other in other != p && p.hasPrefix(other + "/") }
            }
        }
        return out
    }

    // MARK: - Запись дескриптора

    private static func copyContents(of source: URL, into destination: URL) throws {
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        for child in children {
            let target = destination.appendingPathComponent(child.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
            try fm.copyItem(at: child, to: target)
        }
    }

    /// Как в mond: свои номера у идентификаторов, чтобы не совпасть с уже установленными обоями.
    private static func randomizeIDs(in folder: URL) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return }
        let id = Int.random(in: 10_000...99_999)
        for case let file as URL in enumerator {
            let isFile = (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isFile else { continue }
            switch file.lastPathComponent {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try? Data("\(id)".utf8).write(to: file, options: .atomic)
            case "com.apple.posterkit.provider.contents.userInfo":
                setPlistValue(key: "wallpaperRepresentingIdentifier", value: id, at: file)
            case "Wallpaper.plist":
                setPlistValue(key: "identifier", value: id, at: file)
            default:
                break
            }
        }
    }

    private static func setPlistValue(key: String, value: Any, at url: URL) {
        guard let data = try? Data(contentsOf: url),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              var plist = object as? [String: Any] else { return }
        plist[key] = value
        guard let updated = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
        try? updated.write(to: url, options: .atomic)
    }

    // MARK: - Поиск контейнеров

    private static func metadataIdentifier(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let plist = object as? [String: Any] else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }

    static func posterBoardContainer() -> URL? {
        let fm = FileManager.default
        var candidate: URL?
        for root in containerRoots {
            guard let names = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for name in names {
                let base = URL(fileURLWithPath: root).appendingPathComponent(name, isDirectory: true)
                let store = base.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
                guard isDirectory(store) else { continue }
                let hidden = base.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
                let plain = base.appendingPathComponent("com.apple.mobile_container_manager.metadata.plist")
                if let id = metadataIdentifier(at: hidden) ?? metadataIdentifier(at: plain) {
                    if id == "com.apple.PosterBoard" { return base }
                }
                if candidate == nil { candidate = base }
            }
        }
        return candidate
    }

    /// .../PRBPosterExtensionDataStore/<версия> — версия 61, как в mond, либо та, что есть.
    private static func extensionStore(in container: URL) -> URL? {
        let base = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
        guard isDirectory(base) else { return nil }
        if let found = storeRoot(in: base) { return found }
        let preferred = base.appendingPathComponent("61")
        return preferred
    }

    private static func storeRoot(in base: URL) -> URL? {
        let fm = FileManager.default
        guard isDirectory(base) else { return nil }
        let preferred = base.appendingPathComponent("61")
        if isDirectory(preferred.appendingPathComponent("Extensions")) { return preferred }
        let names = (try? fm.contentsOfDirectory(atPath: base.path)) ?? []
        let versions = names.compactMap { name -> (Int, String)? in
            guard let number = Int(name) else { return nil }
            return (number, name)
        }.sorted { $0.0 > $1.0 }
        for (_, name) in versions {
            let candidate = base.appendingPathComponent(name)
            if isDirectory(candidate.appendingPathComponent("Extensions")) { return candidate }
        }
        if let first = versions.first { return base.appendingPathComponent(first.1) }
        return nil
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
