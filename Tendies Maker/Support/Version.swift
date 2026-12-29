//
//  Version.swift
//  Tendies Maker
//
//  Небольшая обёртка над номером версии iOS вида «27.3.1».
//

import Foundation

struct iOSVersion: Comparable, CustomStringConvertible, Hashable {
    let major: Int
    let minor: Int
    let patch: Int

    init(major: Int, minor: Int = 0, patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Разбирает строки вида «17», «17.0», «27.3.1», «18.7.5 (beta)».
    init?(_ string: String) {
        let digits = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = digits.split(whereSeparator: { $0 == "." || $0 == " " || $0 == "-" || $0 == "(" })
        guard let first = parts.first, let major = Int(first) else { return nil }
        let minor = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        let patch = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
        self.init(major: major, minor: minor, patch: patch)
    }

    static func < (lhs: iOSVersion, rhs: iOSVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static var current: iOSVersion {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return iOSVersion(major: v.majorVersion, minor: v.minorVersion, patch: v.patchVersion)
    }
}

extension iOSVersion {
    /// Попадает ли версия в диапазон (включительно). `nil` в `to` — «и новее».
    func isIn(_ from: String, _ to: String?) -> Bool {
        guard let lower = iOSVersion(from) else { return false }
        if self < lower { return false }
        if let to, let upper = iOSVersion(to) {
            return self <= upper
        }
        return true
    }
}
