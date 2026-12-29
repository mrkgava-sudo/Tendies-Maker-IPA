//
//  SelfPairing.swift
//  Tendies Maker
//
//  Самопейринг iPhone на iOS 27+ (RPPairing-хост) и Loopback-сервер (WireGuard).
//  Ядро — SideInstallerFFI из SideInstaller (FrizzleM), MIT-подобная лицензия:
//  https://github.com/FrizzleM/SideInstaller (rust-core, idevice by jkcoxson).
//

import Foundation
import Combine
import UIKit
import AVFoundation
import UserNotifications
import SideInstallerFFI

struct SelfPairingSuccess: Equatable {
    let deviceName: String
    let deviceModel: String
    let udid: String
    let path: String
    let address: String
}

// MARK: - Журнал ядра

final class FFILog {
    static let shared = FFILog()
    private let lock = NSLock()
    private var storage: [String] = []
    private var initialized = false

    func ensureInit() {
        lock.lock()
        let already = initialized
        initialized = true
        lock.unlock()
        guard !already else { return }
        si_log_init({ _, msg in
            guard let msg else { return }
            FFILog.shared.append(String(cString: msg))
        }, nil)
    }

    func append(_ line: String) {
        lock.lock()
        storage.append(line)
        if storage.count > 400 { storage.removeFirst(storage.count - 400) }
        lock.unlock()
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var text: String { lines.joined(separator: "\n") }
}

// MARK: - Тихий звук, чтобы приложение не уснуло, пока пользователь в Настройках

enum SilentWAV {
    static func make(seconds: Double = 1.0, sampleRate: Int = 8000) -> Data {
        let samples = max(1, Int(Double(sampleRate) * seconds))
        var data = Data()

        func le32(_ v: UInt32) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        }
        func le16(_ v: UInt16) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        le32(UInt32(36 + samples))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        le32(16)
        le16(1)                       // PCM
        le16(1)                       // mono
        le32(UInt32(sampleRate))
        le32(UInt32(sampleRate))      // byte rate (8-bit mono)
        le16(1)                       // block align
        le16(8)                       // bits per sample
        data.append(contentsOf: Array("data".utf8))
        le32(UInt32(samples))
        data.append(Data(repeating: 0x80, count: samples))
        return data
    }
}

final class SilentAudioKeepAlive {
    static let shared = SilentAudioKeepAlive()
    private var player: AVAudioPlayer?

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("tm-silence.wav")
            if !FileManager.default.fileExists(atPath: url.path) {
                try SilentWAV.make().write(to: url, options: .atomic)
            }
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1
            p.volume = 0.01
            p.play()
            player = p
        } catch {
            // не критично: спаривание всё равно попробуем
        }
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - Контроллер

@MainActor
final class SelfPairingController: ObservableObject {
    static let shared = SelfPairingController()

    @Published var isRunning = false
    @Published var status = ""
    @Published var pin: String?
    @Published var codeRefused = false
    @Published var errorMessage: String?
    @Published var success: SelfPairingSuccess?
    @Published var loopbackStatus: Int = 0
    @Published var loopbackSeenMs: Int64 = -1

    private var netService: NetService?
    private var cancelHandle: OpaquePointer?
    private var ctxPointer: UnsafeMutableRawPointer?
    private let altIRKKey = "tendies.selfPairing.altIRK"

    private init() {}

    static var isSupported: Bool { DeviceInfo.iOS.major >= 27 }

    private static var pairingsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Pairing", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: Спаривание

    func start() {
        guard !isRunning else { return }
        FFILog.shared.ensureInit()

        let hostName = "Tendies Maker"
        let hostModel = "Mac17,7"
        let outPath = Self.pairingsDirectory.appendingPathComponent("selfpairing.plist").path
        let altIRK = UserDefaults.standard.string(forKey: altIRKKey) ?? ""

        errorMessage = nil
        success = nil
        pin = nil
        codeRefused = false
        status = "Подготовка…"
        isRunning = true

        requestNotificationsIfNeeded()
        SilentAudioKeepAlive.shared.start()

        guard let cancel = si_pairing_cancel_new() else {
            isRunning = false
            errorMessage = "Не удалось создать хэндл отмены (FFI)"
            return
        }
        cancelHandle = cancel
        let ctx = Unmanaged.passRetained(self).toOpaque()
        ctxPointer = ctx

        status = "Запускаем RPPairing-хост…"
        DispatchQueue.global(qos: .userInitiated).async {
            var result = SIPairResult()
            let rc: Int32 = "::".withCString { bindC in
                hostName.withCString { nameC in
                    hostModel.withCString { modelC in
                        outPath.withCString { outC in
                            altIRK.withCString { irkC in
                                "".withCString { idC in
                                    si_pairing_run_host(bindC, 0, nameC, modelC, outC, irkC, idC,
                                                        siPairReadyCallback, siPairPinCallback, ctx,
                                                        cancel, &result)
                                }
                            }
                        }
                    }
                }
            }
            let deviceName = result.device_name.map { String(cString: $0) } ?? ""
            let deviceModel = result.device_model.map { String(cString: $0) } ?? ""
            let deviceUDID = result.device_udid.map { String(cString: $0) } ?? ""
            let filePath = result.pairing_file_path.map { String(cString: $0) } ?? ""
            let address = result.device_address.map { String(cString: $0) } ?? ""
            let altIRKOut = result.host_alt_irk_hex.map { String(cString: $0) } ?? ""
            let errorText = result.error.map { String(cString: $0) } ?? ""
            si_pairing_result_free(&result)

            Task { @MainActor in
                Self.shared.finish(rc: rc,
                                   deviceName: deviceName,
                                   deviceModel: deviceModel,
                                   udid: deviceUDID,
                                   path: filePath,
                                   address: address,
                                   altIRK: altIRKOut,
                                   error: errorText)
            }
        }
    }

    func cancel() {
        if let handle = cancelHandle {
            si_pairing_cancel(handle)
        }
    }

    fileprivate func startAdvertising(serviceID: String, port: Int32, txt: [String: Data]) {
        stopAdvertising()
        guard isRunning else { return }
        let service = NetService(domain: "", type: "_remotepairing-pairable-host._tcp.", name: serviceID, port: port)
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.publish()
        netService = service
        status = "Откройте Настройки → Конфиденциальность и безопасность → Режим разработчика → внизу «Pair with Tendies Maker»"
    }

    fileprivate func handlePIN(_ text: String) {
        guard isRunning else { return }
        if text.isEmpty {
            codeRefused = true
            pin = nil
            status = "Код не подошёл. Нажмите «Pair with Tendies Maker» в Настройках ещё раз."
            return
        }
        codeRefused = false
        pin = text
        status = "Введите код в Настройках"
        postPINNotification(text)
    }

    private func finish(rc: Int32, deviceName: String, deviceModel: String, udid: String,
                        path: String, address: String, altIRK: String, error: String) {
        stopAdvertising()
        SilentAudioKeepAlive.shared.stop()
        isRunning = false
        pin = nil
        codeRefused = false
        if let ctx = ctxPointer {
            Unmanaged<SelfPairingController>.fromOpaque(ctx).release()
            ctxPointer = nil
        }
        cancelHandle = nil

        switch rc {
        case 0:
            if !altIRK.isEmpty { UserDefaults.standard.set(altIRK, forKey: altIRKKey) }
            let fallback = Self.pairingsDirectory.appendingPathComponent("selfpairing.plist")
            let fileURL = URL(fileURLWithPath: path.isEmpty ? fallback.path : path)
            if (try? PairingStore.shared.importFile(at: fileURL)) != nil {
                success = SelfPairingSuccess(deviceName: deviceName, deviceModel: deviceModel,
                                             udid: udid, path: fileURL.path, address: address)
                status = "Готово: \(deviceName.isEmpty ? "iPhone" : deviceName) спарен с самим собой"
            } else {
                errorMessage = "Файл спаривания создан, но его не удалось импортировать"
                status = "Готово"
            }
        case 3:
            status = "Спаривание отменено"
        default:
            errorMessage = error.isEmpty ? "Спаривание не удалось (код \(rc))" : error
            status = "Ошибка"
        }
    }

    private func stopAdvertising() {
        netService?.stop()
        netService = nil
    }

    // MARK: Loopback (WireGuard-сервер)

    func loopbackStart() {
        FFILog.shared.ensureInit()
        si_wireguard_start()
        refreshLoopback()
    }

    func loopbackStop() {
        si_wireguard_stop()
        refreshLoopback()
    }

    func refreshLoopback() {
        var seen: Int64 = -1
        let st = si_wireguard_status(&seen)
        loopbackStatus = Int(st)
        loopbackSeenMs = seen
    }

    func loopbackConfigText() -> String? {
        guard let ptr = si_wireguard_config() else { return nil }
        defer { si_string_free(ptr) }
        return String(cString: ptr)
    }

    // MARK: Уведомления

    private func requestNotificationsIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func postPINNotification(_ pin: String) {
        let content = UNMutableNotificationContent()
        content.title = "Код спаривания"
        content.body = "Введите в Настройках: \(pin)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "tendies-pairing-pin", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - C-колбэки

private func siPairReadyCallback(_ ctx: UnsafeMutableRawPointer?,
                                 _ serviceID: UnsafePointer<CChar>?,
                                 _ port: UInt16,
                                 _ keys: UnsafePointer<UnsafePointer<CChar>?>?,
                                 _ vals: UnsafePointer<UnsafePointer<CChar>?>?,
                                 _ count: Int) {
    guard let ctx else { return }
    let controller = Unmanaged<SelfPairingController>.fromOpaque(ctx).takeUnretainedValue()
    let id = serviceID.map { String(cString: $0) } ?? ""
    var txt: [String: Data] = [:]
    if let keys, let vals {
        for i in 0..<count {
            if let k = keys[i], let v = vals[i] {
                txt[String(cString: k)] = Data(String(cString: v).utf8)
            }
        }
    }
    Task { @MainActor in
        controller.startAdvertising(serviceID: id, port: Int32(port), txt: txt)
    }
}

private func siPairPinCallback(_ pin: UnsafePointer<CChar>?, _ ctx: UnsafeMutableRawPointer?) {
    guard let ctx else { return }
    let controller = Unmanaged<SelfPairingController>.fromOpaque(ctx).takeUnretainedValue()
    let text = pin.map { String(cString: $0) } ?? ""
    Task { @MainActor in
        controller.handlePIN(text)
    }
}
