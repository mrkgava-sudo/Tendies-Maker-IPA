//
//  Hotd0gBridge.swift
//  Tendies Maker
//
//  Swift-обёртка над Objective-C шимом hotd0g — побег из песочницы для iOS 15–27.3
//  (PoC: github.com/lostfnm/hotd0g, GPL-3.0, Simon Münch).
//

import Foundation

final class Hotd0gBridge {
    static let shared = Hotd0gBridge()

    static let containersRoot = "/private/var/mobile/Containers/Data/Application"
    static let libraryRoot = "/private/var/mobile/Library"

    private let lock = NSLock()
    private var connected = false

    private init() {
        hd_set_logger { line in
            ApplyLog.add("hotd0g> \(line ?? "")")
        }
    }

    private func dict(_ value: Any?) -> [String: Any] {
        if let d = value as? [String: Any] { return d }
        if let d = value as? [AnyHashable: Any] {
            var out: [String: Any] = [:]
            for (k, v) in d {
                if let key = k as? String { out[key] = v }
            }
            return out
        }
        return [:]
    }

    private func flag(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }

    private func text(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        return nil
    }

    /// Подключение к XPC-сервису Siri Shortcuts (siriactionsd).
    @discardableResult
    func connect() -> (ok: Bool, detail: String) {
        lock.lock()
        defer { lock.unlock() }
        if connected { return (true, "уже подключено") }
        let r = dict(hd_safe_connect())
        let ok = flag(r["ok"])
        if ok { connected = true }
        let detail = text(r["control"]) ?? text(r["error"]) ?? "нет ответа"
        ApplyLog.add("connect: ok=\(ok) detail=\(detail)")
        return (ok, detail)
    }

    /// Доступ к контейнерам приложений через PhotosFileProvider (path traversal).
    func grantContainers() -> (ok: Bool, detail: String) {
        ApplyLog.add("grantContainers: connect")
        let c = connect()
        guard c.ok else { return (false, "siriactionsd недоступен: \(c.detail)") }
        let r = dict(hd_safe_photos_grant(Self.containersRoot))
        if flag(r["ok"]) {
            return (true, "PhotosFileProvider, токен \(text(r["tokenClass"]) ?? "?")")
        }
        let reason = text(r["error"]) ?? text(r["state"]) ?? text(r["detail"]) ?? "доступ не выдан"
        return (false, reason)
    }

    /// Доступ к /private/var/mobile/Library через inode (LocalStorage fid=).
    func grantLibrary() -> (ok: Bool, detail: String) {
        let c = connect()
        guard c.ok else { return (false, "siriactionsd недоступен: \(c.detail)") }
        let r = dict(hd_safe_fid_grant(Self.libraryRoot))
        if flag(r["ok"]) { return (true, "LocalStorage fid=") }
        return (false, text(r["error"]) ?? text(r["detail"]) ?? "доступ не выдан")
    }

    func status(of path: String) -> (exists: Bool, readable: Bool, writable: Bool) {
        let r = dict(hd_safe_status(path))
        return (flag(r["exists"]), flag(r["readable"]), flag(r["writable"]))
    }
}
