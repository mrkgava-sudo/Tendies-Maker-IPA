//
//  DeviceInfo.swift
//  Tendies Maker
//
//  Сведения об устройстве: модель, версия iOS, экран.
//

import UIKit

struct DeviceInfo {
    static var machineIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 256) {
                String(cString: $0)
            }
        }
    }

    private static let modelNames: [String: String] = [
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE (2-го поколения)",
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE (3-го поколения)",
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        "iPad13,4": "iPad Pro 11 (M1)",
        "iPad13,8": "iPad Pro 12.9 (M1)",
        "iPad13,17": "iPad Air 5",
        "iPad14,3": "iPad Pro 11 (M2)",
        "iPad14,5": "iPad Pro 12.9 (M2)",
        "iPad14,8": "iPad Air 11 (M2)",
        "iPad14,10": "iPad Air 13 (M2)"
    ]

    private static let dynamicIslandIDs: Set<String> = [
        "iPhone15,2", "iPhone15,3", "iPhone16,1", "iPhone16,2",
        "iPhone17,1", "iPhone17,2", "iPhone17,3", "iPhone17,4", "iPhone17,5"
    ]

    static var modelName: String {
        modelNames[machineIdentifier] ?? machineIdentifier
    }

    static var systemVersion: String {
        UIDevice.current.systemVersion
    }

    static var iOS: iOSVersion {
        iOSVersion.current
    }

    static var deviceClass: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    /// Экран в пикселях (портретная ориентация).
    static var pixelSize: (width: Int, height: Int) {
        let bounds = UIScreen.main.nativeBounds.size
        let w = Int(max(bounds.width, bounds.height).rounded())
        let h = Int(min(bounds.width, bounds.height).rounded())
        return (w, h)
    }

    static var pixelWidth: Int { pixelSize.width }
    static var pixelHeight: Int { pixelSize.height }

    static var scale: Int {
        let s = Int(UIScreen.main.nativeScale.rounded())
        return max(1, s)
    }

    static var hasDynamicIsland: Bool {
        dynamicIslandIDs.contains(machineIdentifier)
    }
}
