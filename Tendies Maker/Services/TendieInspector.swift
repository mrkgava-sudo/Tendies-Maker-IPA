//
//  TendieInspector.swift
//  Tendies Maker
//
//  Разбор чужого .tendies: что внутри, правильно ли он собран.
//

import Foundation

struct TendieInspection {
    let url: URL
    let fileSize: Int64
    let entries: [ZipEntry]
    let totalUncompressed: Int
    let kind: String
    let wallpaperName: String?
    let wallpaperIdentifier: String?
    let screenClass: String?
    let wallpaperType: String?
    let bundleNames: [String]
    let frameCount: Int
    let camlCount: Int
    let assetCount: Int
    let issues: [String]
    let isValid: Bool
    let firstFrameData: Data?
    let displayName: String
    let descriptorCount: Int
}

enum TendieInspector {

    static func inspect(url: URL) async throws -> TendieInspection {
        let archive = try ZipArchive(url: url)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        var issues: [String] = []
        let entries = archive.entries
        let files = entries.filter { !$0.isDirectory }

        // Формат архива
        let kind: String
        let descriptorFolders: [String]
        if files.contains(where: { $0.path.hasPrefix("descriptors/") }) {
            kind = "descriptors"
            descriptorFolders = uniqueFolders(files, prefix: "descriptors/")
        } else if files.contains(where: { $0.path.hasPrefix("descriptor/") }) {
            kind = "descriptor"
            descriptorFolders = uniqueFolders(files, prefix: "descriptor/")
        } else if files.contains(where: { $0.path.hasPrefix("container/") || $0.path.contains("/Container/") }) {
            kind = "container"
            descriptorFolders = []
        } else {
            kind = "unknown"
            descriptorFolders = []
            issues.append("В архиве нет папки descriptors/ — установщик может не найти обои")
        }

        // Wallpaper.plist
        var wallpaperName: String?
        var identifier: String?
        var screenClass: String?
        var wallpaperType: String?
        var bundleNames: [String] = []
        if let plistEntry = files.first(where: { $0.path.hasSuffix("Wallpaper.plist") }) {
            if let data = try? archive.data(for: plistEntry),
               let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
               let plist = object as? [String: Any] {
                wallpaperName = plist["name"] as? String
                if let id = plist["identifier"] as? Int {
                    identifier = String(id)
                } else if let id = plist["identifier"] as? String {
                    identifier = id
                }
                screenClass = plist["logicalScreenClass"] as? String
                if let assets = plist["assets"] as? [String: Any],
                   let lockAndHome = assets["lockAndHome"] as? [String: Any],
                   let value = lockAndHome["default"] as? [String: Any] {
                    wallpaperType = value["type"] as? String
                    for key in ["backgroundAnimationFileName", "floatingAnimationFileNameKey", "foregroundAnimationFileName", "assetFileName"] {
                        if let name = value[key] as? String { bundleNames.append(name) }
                    }
                }
            } else {
                issues.append("Wallpaper.plist не читается как plist")
            }
        } else {
            issues.append("Нет Wallpaper.plist — обои неполные")
        }

        // CAML: считаем кадры и проверяем бандлы
        var frameCount = 0
        var camlCount = 0
        for entry in files where entry.path.hasSuffix("main.caml") {
            camlCount += 1
            if let data = try? archive.data(for: entry) {
                let text = String(decoding: data, as: UTF8.self)
                frameCount += text.components(separatedBy: "<CGImage src=").count - 1
            }
        }
        if camlCount == 0 {
            issues.append("В архиве нет ни одного main.caml — PosterBoard нечего рисовать")
        } else if camlCount > 0 && frameCount == 0 && wallpaperType == "LayeredAnimation" {
            // Не ошибка: статичные обои тоже бывают LayeredAnimation.
        }
        if frameCount > 400 {
            issues.append("Кадров \(frameCount) — больше лимита PosterBoard (400)")
        }
        if wallpaperName == nil && kind == "descriptors" {
            issues.append("Не удалось прочитать имя обоев из Wallpaper.plist")
        }

        // Ассеты и первый кадр
        let assetEntries = files.filter { $0.path.contains("/assets/") }
        var firstFrameData: Data?
        if let first = assetEntries.first(where: { $0.path.lowercased().hasSuffix(".jpg") || $0.path.lowercased().hasSuffix(".jpeg") }),
           first.uncompressedSize > 0, first.uncompressedSize < 4_000_000,
           let data = try? archive.data(for: first) {
            firstFrameData = data
        }

        let displayName = wallpaperName ?? url.deletingPathExtension().lastPathComponent
        let isValid = kind != "unknown" && wallpaperName != nil && camlCount > 0

        return TendieInspection(
            url: url,
            fileSize: fileSize,
            entries: entries,
            totalUncompressed: archive.totalUncompressedSize,
            kind: kind,
            wallpaperName: wallpaperName,
            wallpaperIdentifier: identifier,
            screenClass: screenClass,
            wallpaperType: wallpaperType,
            bundleNames: bundleNames,
            frameCount: frameCount,
            camlCount: camlCount,
            assetCount: assetEntries.count,
            issues: issues,
            isValid: isValid,
            firstFrameData: firstFrameData,
            displayName: displayName,
            descriptorCount: descriptorFolders.count
        )
    }

    private static func uniqueFolders(_ files: [ZipEntry], prefix: String) -> [String] {
        var set = Set<String>()
        for f in files where f.path.hasPrefix(prefix) {
            let rest = f.path.dropFirst(prefix.count)
            if let slash = rest.firstIndex(of: "/") {
                set.insert(String(rest[..<slash]))
            }
        }
        return set.sorted()
    }
}
