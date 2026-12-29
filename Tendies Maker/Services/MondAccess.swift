//
//  MondAccess.swift
//  Tendies Maker
//
//  Доступ к контейнерам PosterBoard через побеги из mond (github.com/rooootdev/mond, GPL-3.0):
//  worse_query — iOS 26.0–26.7.2 / 27.2, нужна App Group из entitlements;
//  bad_query   — iOS 26.0–26.6.1 / 27.0b4, без entitlements (systemgroup.com.apple.mobilegestaltcache).
//

import Foundation

enum MondMethod: String {
    case worseQuery = "worse_query"
    case badQuery = "bad_query"
}

enum MondAccess {
    /// App Group приложения: group.<bundle id>, как в entitlements.
    static let appGroup = "group." + (Bundle.main.bundleIdentifier ?? "com.organizationName.Tendies-Maker")

    private static let roots = [
        "/var/mobile/Containers/Data/Application",
        "/var/mobile/Containers/Data/InternalDaemon",
        "/var/mobile/Containers/Data/PluginKitPlugin",
    ]

    private static let cacheLock = NSLock()
    private static var listCache: [String: [String]] = [:]

    /// Можно ли пробовать способ на этом устройстве.
    static func isAvailable(_ method: MondMethod) -> Bool {
        switch method {
        case .badQuery:
            return true
        case .worseQuery:
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
        }
    }

    private static func cString(_ value: String) -> [CChar] {
        Array(value.utf8CString)
    }

    /// Каталоги контейнеров в root (через fsgetpath, без доступа к самому каталогу).
    static func list(_ root: String) -> [String] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = listCache[root] { return cached }
        var path = cString(root)
        var result: [String] = []
        if let raw = bad_query_list(&path, 2_000_000) {
            result = String(cString: raw).split(whereSeparator: \.isNewline).map(String.init)
            free(raw)
        }
        listCache[root] = result
        return result
    }

    /// Выдаёт песочное расширение на путь. Возвращает handle ≥ 0 или код ошибки < 0.
    static func grant(_ path: String, method: MondMethod, create: Bool) -> Int64 {
        switch method {
        case .worseQuery:
            let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            return worse_query(path, appGroup, major == 26, create)
        case .badQuery:
            var p = cString(path)
            return bad_query(&p, create, nil, false, nil)
        }
    }

    static func release(_ handle: Int64, method: MondMethod) {
        guard handle >= 0 else { return }
        switch method {
        case .worseQuery: worse_query_release(handle)
        case .badQuery: bad_query_release(handle)
        }
    }

    /// Ищет контейнер com.apple.PosterBoard: перечисляет контейнеры и читает их метаданные
    /// по одному выданному расширению — как find_pb_container в mond.
    static func findPosterBoardContainer(method: MondMethod) -> URL? {
        let metaNames = [
            ".com.apple.mobile_container_manager.metadata.plist",
            "com.apple.mobile_container_manager.metadata.plist",
        ]
        for root in roots {
            for child in list(root) {
                for metaName in metaNames {
                    let meta = child + "/" + metaName
                    let handle = grant(meta, method: method, create: true)
                    guard handle >= 0 else { continue }
                    var identifier: String?
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: meta)),
                       let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
                       let plist = object as? [String: Any] {
                        identifier = plist["MCMMetadataIdentifier"] as? String
                    }
                    release(handle, method: method)
                    if identifier == "com.apple.PosterBoard" {
                        return URL(fileURLWithPath: child, isDirectory: true)
                    }
                    if identifier != nil { break }
                }
            }
        }
        return nil
    }
}
