//
//  PosterBoardWriter.swift
//  Tendies Maker
//
//  Применение .tendies прямо на iPhone по той же схеме, что и в mond:
//  доступ к PosterBoard даёт побег из песочницы (worse_query / bad_query из mond, затем
//  hotd0g), а дескрипторы кладутся в
//  .../PRBPosterExtensionDataStore/61/Extensions/<расширение>/descriptors/<UUID>/
//  После записи достаточно открыть ПостерБорд и закрыть его из списка приложений.
//

import Foundation

enum PosterBoardWriter {
    struct InstallResult {
        let ok: Bool
        let message: String
        let installedPath: String?
    }

    enum Method: String {
        case worseQuery = "worse_query"
        case badQuery = "bad_query"
        case hotd0g = "hotd0g"

        var mond: MondMethod? {
            switch self {
            case .worseQuery: return .worseQuery
            case .badQuery: return .badQuery
            case .hotd0g: return nil
            }
        }

        init(stored: String?) {
            self = Method(rawValue: stored ?? "") ?? .hotd0g
        }
    }

    struct Access {
        let method: Method
        let container: URL
    }

    struct LastInstall: Codable {
        let paths: [String]
        let name: String
        let date: Date
        let method: String?
        let container: String?

        init(paths: [String], name: String, date: Date, method: String? = nil, container: String? = nil) {
            self.paths = paths
            self.name = name
            self.date = date
            self.method = method
            self.container = container
        }

        private enum CodingKeys: String, CodingKey {
            case paths, path, name, date, method, container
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
            method = try c.decodeIfPresent(String.self, forKey: .method)
            container = try c.decodeIfPresent(String.self, forKey: .container)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(paths, forKey: .paths)
            try c.encode(name, forKey: .name)
            try c.encode(date, forKey: .date)
            try c.encodeIfPresent(method, forKey: .method)
            try c.encodeIfPresent(container, forKey: .container)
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
        let unpacked: (entries: Int, written: [String], note: String)
        do {
            unpacked = try extract(tendiesURL, to: tempRoot)
        } catch {
            let message = "Не удалось распаковать .tendies: \(error.localizedDescription)"
            writeReport(tendiesURL: tendiesURL, extracted: [], error: message)
            return InstallResult(ok: false,
                                 message: message + "\nОтчёт: «Файлы» → «На iPhone» → Tendies Maker → tendies-report.txt",
                                 installedPath: nil)
        }
        step("Записей в архиве: \(unpacked.entries), распаковано файлов: \(unpacked.written.count)")

        let descriptors = normalize(findDescriptors(in: tempRoot))
        let descriptorCount = descriptors.values.reduce(0) { $0 + $1.count }
        let extNames = descriptors.keys.sorted().joined(separator: ", ")
        step("Дескрипторов в архиве: \(descriptorCount) (\(extNames))")
        guard descriptorCount > 0 else {
            let d = ZipArchive.diagnose(url: tendiesURL)
            var lines: [String] = ["В архиве нет дескрипторов (папка descriptors/)."]
            lines.append("файл \(d.size) Б · распаковано \(unpacked.written.count) · записей \(d.parsedEntries)")
            lines.append("начало \(d.headHex) · конец \(d.tailHex)")
            lines.append("EOCD @\(d.eocdOffset): всего \(d.totalField), CD @\(d.cdOffsetField)/\(d.cdSizeField)\(d.zip64 ? " zip64" : "")")
            if !d.sample.isEmpty {
                lines.append("записи: " + d.sample.joined(separator: " · "))
            }
            lines.append("распаковка: \(unpacked.note)")
            writeReport(tendiesURL: tendiesURL, extracted: unpacked.written, error: lines.joined(separator: " · "), diagnostics: d)
            lines.append("Отчёт: «Файлы» → «На iPhone» → Tendies Maker → tendies-report.txt")
            return InstallResult(ok: false,
                                 message: lines.joined(separator: "\n"),
                                 installedPath: nil)
        }

        // 2. Доступ к PosterBoard: побеги из mond (worse_query, bad_query), затем hotd0g.
        step("Открываем доступ к PosterBoard…")
        let opened = openAccess()
        guard let access = opened.access else {
            ApplyLog.add("доступ не получен: \(opened.detail)")
            return InstallResult(ok: false,
                                 message: "Не удалось открыть доступ к PosterBoard (\(opened.detail)). Ограничения: bad_query — до 27.0b4, worse_query — до 27.2 и нужна App Group, hotd0g — iOS 15–27.3.",
                                 installedPath: nil)
        }
        step("Доступ: \(access.method.rawValue)")
        ApplyLog.add("PosterBoard: \(access.container.path)")

        // 3. Запись дескрипторов.
        let write: (written: [String], error: String?)
        if let mond = access.method.mond {
            write = writeViaMond(mond, container: access.container, descriptors: descriptors)
        } else {
            guard let store = extensionStore(in: access.container) else {
                return InstallResult(ok: false,
                                     message: "В PosterBoard нет папки PRBPosterExtensionDataStore. Откройте редактор экрана блокировки один раз и повторите.",
                                     installedPath: nil)
            }
            step("Хранилище расширений: \(store.lastPathComponent)")
            write = writeViaHotd0g(extensionsRoot: store.appendingPathComponent("Extensions"), descriptors: descriptors)
        }

        let writtenPaths = write.written
        let written = writtenPaths.count
        guard written > 0 else {
            return InstallResult(ok: false,
                                 message: "Не удалось записать дескрипторы\(write.error.map { ": \($0)" } ?? ""). Откройте PosterBoard один раз и повторите.",
                                 installedPath: nil)
        }
        if access.method == .hotd0g, let first = writtenPaths.first {
            let descriptorsDir = (first as NSString).deletingLastPathComponent
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: descriptorsDir)
        }
        let methodName = access.method.rawValue
        saveLastInstall(LastInstall(paths: writtenPaths, name: name, date: Date(),
                                    method: methodName, container: access.container.path))
        step("Записано дескрипторов: \(written) (\(methodName))")
        return InstallResult(ok: true,
                             message: "Готово: обои «\(name)» записаны (\(written), способ: \(methodName)). Откройте ПостерБорд и закройте его из списка приложений — перезагрузка не нужна. Затем выберите обои в редакторе экрана блокировки, раздел Collections.",
                             installedPath: writtenPaths.first)
    }

    // MARK: - Доступ

    private static func openAccess() -> (access: Access?, detail: String) {
        var notes: [String] = []

        // 1. hotd0g — быстрый путь (iOS 15.0–27.3): сразу даёт доступ ко всему дереву контейнеров.
        let grant = Hotd0gBridge.shared.grantContainers()
        if grant.ok, let container = posterBoardContainer() {
            ApplyLog.add("hotd0g: контейнер \(container.path)")
            return (Access(method: .hotd0g, container: container), "hotd0g (\(grant.detail))")
        }
        notes.append("hotd0g: \(grant.detail)")

        // 2. Побеги из mond: worse_query (нужна App Group), затем bad_query.
        //    Они перечисляют контейнеры обходом inode, поэтому только как запасной путь.
        for method in [Method.worseQuery, Method.badQuery] {
            guard let mond = method.mond, MondAccess.isAvailable(mond) else {
                notes.append("\(method.rawValue): нет App Group")
                continue
            }
            if let container = MondAccess.findPosterBoardContainer(method: mond) {
                ApplyLog.add("\(method.rawValue): контейнер \(container.path)")
                return (Access(method: method, container: container), method.rawValue)
            }
            notes.append("\(method.rawValue): не сработал")
        }

        return (nil, notes.joined(separator: "; "))
    }

    // MARK: - Запись через mond (worse_query / bad_query)

    private static func writeViaMond(_ method: MondMethod, container: URL, descriptors: [String: [URL]]) -> (written: [String], error: String?) {
        let fm = FileManager.default
        // Как в mond: версия хранилища 61, папку descriptors создаём при необходимости.
        let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore/61")
        var written: [String] = []
        var lastError: String?

        for (ext, folders) in descriptors.sorted(by: { $0.key < $1.key }) {
            let destRoot = store.appendingPathComponent("Extensions").appendingPathComponent(ext).appendingPathComponent("descriptors")
            let handle = MondAccess.grant(destRoot.path, method: method, create: true)
            guard handle >= 0 else {
                lastError = "\(ext): нет доступа, код \(handle)"
                ApplyLog.add("grant \(destRoot.path) -> \(handle)")
                continue
            }
            do {
                try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
                for folder in folders {
                    let dest = destRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                    try copyContents(of: folder, into: dest)
                    randomizeIDs(in: dest)
                    written.append(dest.path)
                    ApplyLog.add("записан \(ext)/descriptors/\(dest.lastPathComponent) [\(method.rawValue)]")
                }
            } catch {
                lastError = "\(ext): \(error.localizedDescription)"
                ApplyLog.add("ошибка записи — \(lastError ?? "")")
            }
            MondAccess.release(handle, method: method)
        }
        return (written, lastError)
    }

    // MARK: - Запись через hotd0g

    private static func writeViaHotd0g(extensionsRoot: URL, descriptors: [String: [URL]]) -> (written: [String], error: String?) {
        let fm = FileManager.default
        var written: [String] = []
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
                    written.append(dest.path)
                    ApplyLog.add("записан \(ext)/descriptors/\(dest.lastPathComponent) [hotd0g]")
                }
            } catch {
                lastError = "\(ext): \(error.localizedDescription)"
                ApplyLog.add("ошибка записи — \(lastError ?? "")")
            }
        }
        return (written, lastError)
    }

    // MARK: - Откат

    static func undoLastInstall() -> InstallResult {
        guard let last = lastInstall else {
            return InstallResult(ok: false, message: "Нет установок для отмены.", installedPath: nil)
        }
        let method = Method(stored: last.method)
        ApplyLog.add("отмена установки (\(method.rawValue)): \(last.paths.count) папок")
        let fm = FileManager.default
        var removed = 0

        if let mond = method.mond {
            for path in last.paths {
                let handle = MondAccess.grant(path, method: mond, create: true)
                guard handle >= 0 else { continue }
                if fm.fileExists(atPath: path) {
                    do {
                        try fm.removeItem(atPath: path)
                        removed += 1
                    } catch {
                        MondAccess.release(handle, method: mond)
                        return InstallResult(ok: false, message: "Не удалось удалить папку установки: \(error.localizedDescription)", installedPath: nil)
                    }
                }
                MondAccess.release(handle, method: mond)
            }
        } else {
            let grant = Hotd0gBridge.shared.grantContainers()
            guard grant.ok else {
                return InstallResult(ok: false, message: "hotd0g не сработал: \(grant.detail)", installedPath: nil)
            }
            for path in last.paths where fm.fileExists(atPath: path) {
                do {
                    try fm.removeItem(atPath: path)
                    removed += 1
                } catch {
                    return InstallResult(ok: false, message: "Не удалось удалить папку установки: \(error.localizedDescription)", installedPath: nil)
                }
            }
        }

        saveLastInstall(nil)
        return InstallResult(ok: true,
                             message: "Установка «\(last.name)» отменена (удалено папок: \(removed)). Откройте ПостерБорд и закройте его из списка приложений, чтобы обои исчезли.",
                             installedPath: nil)
    }

    // MARK: - Отчёт о разборе

    private static func writeReport(tendiesURL: URL, extracted: [String], error: String, diagnostics: ZipArchive.Diagnostics? = nil) {
        let d = diagnostics ?? ZipArchive.diagnose(url: tendiesURL)
        var lines: [String] = []
        lines.append("Tendies Maker — отчёт о разборе .tendies")
        lines.append("дата: \(ISO8601DateFormatter().string(from: Date()))")
        lines.append("iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("файл: \(tendiesURL.lastPathComponent), \(d.size) Б")
        lines.append("ошибка: \(error)")
        lines.append("")
        lines.append("EOCD: @\(d.eocdOffset) всего \(d.totalField) CD @\(d.cdOffsetField) размер \(d.cdSizeField) zip64 \(d.zip64)")
        lines.append("сигнатуры: локальных заголовков \(d.localHeaders) (первый @\(d.firstLocalHeader)), записей каталога \(d.cdRecords), EOCD \(d.eocdRecords)")
        lines.append("начало: \(d.headHex)")
        lines.append("конец: \(d.tailHex)")
        lines.append("прочитано записей: \(d.parsedEntries)")
        for path in d.sample { lines.append("  запись: \(path)") }
        lines.append("")
        lines.append("распаковано файлов: \(extracted.count)")
        for path in extracted.prefix(400) { lines.append("  \(path)") }
        ApplyLog.writeReport(lines.joined(separator: "\n"))
    }

    // MARK: - Архив

    private static func extract(_ archiveURL: URL, to destination: URL) throws -> (entries: Int, written: [String], note: String) {
        let fm = FileManager.default
        let archive = try ZipArchive(url: archiveURL)
        ApplyLog.add("записей в архиве: \(archive.entries.count)")
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var base = destination.path
        while base.hasSuffix("/") { base.removeLast() }
        var written: [String] = []
        var dirs = 0
        var skipped = 0
        var firstSkip = ""
        var firstFile = ""
        for entry in archive.entries {
            if entry.isDirectory {
                dirs += 1
                continue
            }
            if firstFile.isEmpty { firstFile = entry.path }
            let parts = entry.path.split(separator: "/").map(String.init)
            if parts.isEmpty || parts.contains("..") {
                skipped += 1
                if firstSkip.isEmpty { firstSkip = "путь «\(entry.path)»" }
                continue
            }
            if parts.contains("__MACOSX") || parts.last == ".DS_Store" {
                skipped += 1
                continue
            }
            let full = base + "/" + entry.path
            let parent = (full as NSString).deletingLastPathComponent
            try fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
            let data = try archive.data(for: entry)
            try data.write(to: URL(fileURLWithPath: full), options: .atomic)
            written.append(entry.path)
        }
        ApplyLog.add("распаковано файлов: \(written.count)")
        let files = archive.entries.count - dirs
        var note = "файловых записей \(files), папок \(dirs), пропущено \(skipped)"
        if !firstSkip.isEmpty { note += ", первый пропуск: \(firstSkip)" }
        if !firstFile.isEmpty { note += ", первый файл: \(firstFile)" }
        return (archive.entries.count, written, note)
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
        let fm = FileManager.default
        // Основной признак дескриптора PosterBoard — identifier-файл; у части сборщиков
        // его нет, поэтому смотрим и на структуру versions/1/contents и Wallpaper.plist.
        let markers = [
            "com.apple.posterkit.provider.descriptor.identifier",
            "versions/1/contents",
            "Wallpaper.plist",
        ]
        for marker in markers {
            if fm.fileExists(atPath: dir.appendingPathComponent(marker).path) { return true }
        }
        return false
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
        // Скрытые файлы тоже нужны (например .com.apple.posterkit.provider.contents.configurableOptions.plist) — как в mond.
        let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [])
        for child in children {
            if child.lastPathComponent == ".DS_Store" { continue }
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
