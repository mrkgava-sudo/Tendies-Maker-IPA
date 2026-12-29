//
//  TendieBuilder.swift
//  Tendies Maker
//
//  Сборка .tendies-обоев из видео: кадры, CAML, plist-файлы, упаковка в ZIP.
//  Формат повторяет то, что ожидает PosterBoard (descriptors/<UUID>/…).
//

import Foundation
import AVFoundation
import UIKit
import CoreGraphics

// MARK: - Options

enum TendieAspectMode: String, CaseIterable, Identifiable {
    case cover
    case fit
    case native

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: return "Заполнить"
        case .fit: return "Вписать"
        case .native: return "Оригинал"
        }
    }

    var detail: String {
        switch self {
        case .cover: return "Видео заполняет экран, лишнее обрезается"
        case .fit: return "Видео целиком, по краям чёрные поля"
        case .native: return "Размер как у самого видео"
        }
    }

    var icon: String {
        switch self {
        case .cover: return "rectangle.inset.filled"
        case .fit: return "rectangle.arrowtriangle.2.inward"
        case .native: return "rectangle.dashed"
        }
    }
}

enum TendieTransition: String, CaseIterable, Identifiable {
    case zoom
    case spring
    case smooth
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zoom: return "Масштаб"
        case .spring: return "Пружина"
        case .smooth: return "Плавно"
        case .none: return "Нет"
        }
    }

    var detail: String {
        switch self {
        case .zoom: return "При разблокировке обои плавно приближаются — как в iOS"
        case .spring: return "Лёгкая пружина при переходе на домашний экран"
        case .smooth: return "Обычная плавная анимация"
        case .none: return "Без анимации между экранами"
        }
    }

    var unlockScale: Double? {
        switch self {
        case .zoom: return 1.10
        case .spring: return 1.05
        case .smooth: return 1.06
        case .none: return nil
        }
    }

    func animationXML(keyPath: String) -> String {
        switch self {
        case .zoom:
            return "<animation type=\"CASpringAnimation\" damping=\"28\" mass=\"2\" stiffness=\"300\" velocity=\"0\" mica_autorecalculatesDuration=\"1\" keyPath=\"\(keyPath)\" duration=\"0.8\" fillMode=\"backwards\"/>"
        case .spring:
            return "<animation type=\"CASpringAnimation\" damping=\"50\" mass=\"2\" stiffness=\"300\" velocity=\"0\" mica_autorecalculatesDuration=\"1\" keyPath=\"\(keyPath)\" duration=\"0.8\" fillMode=\"backwards\"/>"
        case .smooth:
            return "<animation type=\"CABasicAnimation\" keyPath=\"\(keyPath)\" duration=\"0.6\" fillMode=\"backwards\"/>"
        case .none:
            return ""
        }
    }
}

struct TendieBuildOptions: Equatable {
    var name: String = "MyTendie"
    var pixelWidth: Int = 1179
    var pixelHeight: Int = 2556
    var scale: Int = 3
    var targetFPS: Double = 24
    var maxFrames: Int = 240
    var aspect: TendieAspectMode = .cover
    var quality: Double = 0.6
    var loop: Bool = true
    var transition: TendieTransition = .zoom
    var identifier: Int = Int.random(in: 10000...99999)
    var deviceClass: String = "iphone"
}

struct VideoInfo: Equatable {
    let duration: Double
    let pixelWidth: Int
    let pixelHeight: Int
    let fps: Double
}

struct BuiltTendie: Equatable {
    let url: URL
    let name: String
    let frameCount: Int
    let fps: Double
    let duration: Double
    let pixelWidth: Int
    let pixelHeight: Int
    let sizeBytes: Int64
    let identifier: Int
    let screenClass: String
}

enum TendieBuildError: LocalizedError {
    case noVideoTrack
    case tooShort
    case frameExtractionFailed
    case renderFailed
    case encodeFailed
    case invalidSize

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "В файле не найдена видеодорожка"
        case .tooShort: return "Видео слишком короткое"
        case .frameExtractionFailed: return "Не удалось извлечь кадр из видео"
        case .renderFailed: return "Не удалось подготовить кадр"
        case .encodeFailed: return "Не удалось сжать кадр в JPEG"
        case .invalidSize: return "Некорректный размер обоев"
        }
    }
}

// MARK: - Builder

enum TendieBuilder {

    static func inspectVideo(url: URL) async throws -> VideoInfo {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw TendieBuildError.noVideoTrack }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let fps = try await track.load(.nominalFrameRate)
        let size = displaySize(natural: natural, transform: transform)
        return VideoInfo(duration: max(0, duration),
                         pixelWidth: max(1, Int(size.width.rounded())),
                         pixelHeight: max(1, Int(size.height.rounded())),
                         fps: Double(fps))
    }

    private static func displaySize(natural: CGSize, transform: CGAffineTransform) -> CGSize {
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }

    /// Сколько кадров получится при данных настройках.
    static func frameCount(duration: Double, targetFPS: Double, maxFrames: Int) -> Int {
        let wanted = Int((max(duration, 0.05) * max(1, targetFPS)).rounded())
        return max(2, min(max(2, maxFrames), max(2, wanted)))
    }

    static func build(videoURL: URL,
                      options: TendieBuildOptions,
                      progress: @escaping @Sendable (Double, String) -> Void) async throws -> BuiltTendie {
        progress(0.01, "Открываем видео…")
        let asset = AVURLAsset(url: videoURL)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0.05 else { throw TendieBuildError.tooShort }
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw TendieBuildError.noVideoTrack }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let nativeSize = displaySize(natural: natural, transform: transform)

        var pixelW = options.pixelWidth
        var pixelH = options.pixelHeight
        if options.aspect == .native {
            pixelW = max(1, Int(nativeSize.width.rounded()))
            pixelH = max(1, Int(nativeSize.height.rounded()))
        }
        guard pixelW >= 64, pixelH >= 64 else { throw TendieBuildError.invalidSize }

        let scale = max(1, options.scale)
        let pointW = max(1, Int((Double(pixelW) / Double(scale)).rounded()))
        let pointH = max(1, Int((Double(pixelH) / Double(scale)).rounded()))
        let screenClass = "\(pointW)w-\(pointH)h@\(scale)x~\(options.deviceClass)"

        let frames = frameCount(duration: duration, targetFPS: options.targetFPS, maxFrames: options.maxFrames)
        let effectiveFPS = Double(frames) / duration

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tendie-build-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let uuid = UUID().uuidString
        let safe = sanitize(options.name)
        let identifier = options.identifier
        let descriptorRoot = root.appendingPathComponent("descriptors/\(uuid)", isDirectory: true)
        let contents = descriptorRoot.appendingPathComponent("versions/1/contents", isDirectory: true)
        let wallpaperFolder = "\(identifier).\(safe)-\(screenClass).wallpaper"
        let backgroundFolder = "\(identifier).\(safe)_Background-\(screenClass).ca"
        let floatingFolder = "\(identifier).\(safe)_Floating-\(screenClass).ca"
        let wallpaperDir = contents.appendingPathComponent(wallpaperFolder, isDirectory: true)
        let bgDir = wallpaperDir.appendingPathComponent(backgroundFolder, isDirectory: true)
        let flDir = wallpaperDir.appendingPathComponent(floatingFolder, isDirectory: true)
        let assetsDir = bgDir.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: flDir.appendingPathComponent("assets", isDirectory: true), withIntermediateDirectories: true)

        // --- Кадры ---
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)

        var frameAssets: [String] = []
        frameAssets.reserveCapacity(frames)
        let quality = CGFloat(min(max(options.quality, 0.2), 0.95))

        for index in 0..<frames {
            let time = CMTime(seconds: Double(index) / effectiveFPS, preferredTimescale: 600)
            let frame: (image: CGImage, actualTime: CMTime)
            do {
                frame = try await generator.image(at: time)
            } catch {
                throw TendieBuildError.frameExtractionFailed
            }
            guard let rendered = render(frame.image, width: pixelW, height: pixelH, mode: options.aspect) else {
                throw TendieBuildError.renderFailed
            }
            guard let jpeg = UIImage(cgImage: rendered).jpegData(compressionQuality: quality) else {
                throw TendieBuildError.encodeFailed
            }
            let fileName = String(format: "%05d.jpg", index)
            try jpeg.write(to: assetsDir.appendingPathComponent(fileName), options: .atomic)
            frameAssets.append("assets/\(fileName)")
            let p = 0.05 + 0.78 * Double(index + 1) / Double(frames)
            progress(p, "Кадр \(index + 1) из \(frames)")
            if index % 8 == 0 {
                await Task.yield()
            }
        }

        // --- CAML и служебные файлы ---
        progress(0.86, "Собираем CAML…")
        let clipDuration = Double(frames) / effectiveFPS
        let bgCaml = Caml.framesDocument(pointW: pointW, pointH: pointH,
                                         frameAssets: frameAssets, duration: clipDuration, loop: options.loop,
                                         transition: options.transition)
        try write(bgCaml, to: bgDir.appendingPathComponent("main.caml"))
        try write(Caml.indexXML(pointW: pointW, pointH: pointH), to: bgDir.appendingPathComponent("index.xml"))
        try write(Caml.assetManifest, to: bgDir.appendingPathComponent("assetManifest.caml"))

        try write(Caml.emptyDocument(pointW: pointW, pointH: pointH), to: flDir.appendingPathComponent("main.caml"))
        try write(Caml.indexXML(pointW: pointW, pointH: pointH), to: flDir.appendingPathComponent("index.xml"))
        try write(Caml.assetManifest, to: flDir.appendingPathComponent("assetManifest.caml"))

        let assetDict: [String: Any] = [
            "backgroundAnimationFileName": backgroundFolder,
            "floatingAnimationFileNameKey": floatingFolder,
            "identifier": identifier,
            "name": options.name,
            "type": "LayeredAnimation"
        ]
        let wallpaperPlist: [String: Any] = [
            "appearanceAware": false,
            "assets": ["lockAndHome": ["default": assetDict]],
            "contentVersion": 2.01,
            "family": options.name,
            "identifier": identifier,
            "logicalScreenClass": screenClass,
            "name": options.name,
            "preferredProminentColor": ["dark": "#000000", "default": "#FFFFFF"],
            "version": 1
        ]
        let wallpaperPlistData = try PropertyListSerialization.data(fromPropertyList: wallpaperPlist, format: .xml, options: 0)
        try wallpaperPlistData.write(to: wallpaperDir.appendingPathComponent("Wallpaper.plist"), options: .atomic)

        let userInfo: [String: Any] = [
            "posterEnvironmentOverrides": Data("{}".utf8),
            "wallpaperRepresentingFileName": wallpaperFolder,
            "wallpaperRepresentingIdentifier": String(identifier)
        ]
        let userInfoData = try PropertyListSerialization.data(fromPropertyList: userInfo, format: .binary, options: 0)
        try userInfoData.write(to: contents.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"), options: .atomic)

        try write(String(identifier), to: descriptorRoot.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))
        try write("PRPosterRoleLockScreen", to: descriptorRoot.appendingPathComponent("com.apple.posterkit.role.identifier"))

        let infoDict: [String: Any] = ["kConfigurationLastUseDateKey": NSDate(timeIntervalSinceNow: 0)]
        let infoData = try NSKeyedArchiver.archivedData(withRootObject: infoDict, requiringSecureCoding: false)
        try infoData.write(to: descriptorRoot.appendingPathComponent("providerInfo.plist"), options: .atomic)

        // --- ZIP ---
        progress(0.92, "Упаковываем .tendies…")
        let outDir = fm.temporaryDirectory.appendingPathComponent("tendie-output", isDirectory: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        let safeFile = safe.isEmpty ? "Wallpaper" : safe
        let outURL = outDir.appendingPathComponent("\(safeFile).tendies")
        try ZipWriter.archive(directory: root, to: outURL)

        let attrs = try? fm.attributesOfItem(atPath: outURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        progress(1.0, "Готово")

        return BuiltTendie(url: outURL,
                           name: options.name,
                           frameCount: frames,
                           fps: effectiveFPS,
                           duration: clipDuration,
                           pixelWidth: pixelW,
                           pixelHeight: pixelH,
                           sizeBytes: size,
                           identifier: identifier,
                           screenClass: screenClass)
    }

    static func sanitize(_ name: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var out = ""
        var lastUnderscore = false
        for ch in name {
            if allowed.contains(ch) {
                out.append(ch)
                lastUnderscore = false
            } else if !lastUnderscore {
                out.append("_")
                lastUnderscore = true
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? "Wallpaper" : String(trimmed.prefix(40))
    }

    private static func write(_ string: String, to url: URL) throws {
        try string.data(using: .utf8)?.write(to: url, options: .atomic)
    }

    // MARK: Рендер кадра

    static func render(_ image: CGImage, width: Int, height: Int, mode: TendieAspectMode) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace, bitmapInfo: bitmapInfo) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let srcW = CGFloat(image.width)
        let srcH = CGFloat(image.height)
        let dstW = CGFloat(width)
        let dstH = CGFloat(height)

        let scale: CGFloat
        switch mode {
        case .cover:  scale = max(dstW / srcW, dstH / srcH)
        case .fit:    scale = min(dstW / srcW, dstH / srcH)
        case .native: scale = 1
        }
        let drawW = srcW * scale
        let drawH = srcH * scale
        let rect = CGRect(x: (dstW - drawW) / 2, y: (dstH - drawH) / 2, width: drawW, height: drawH)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }
}

// MARK: - CAML

enum Caml {
    static let namespace = "http://www.apple.com/CoreAnimation/1.0"

    static let assetManifest = """
    <?xml version="1.0" encoding="UTF-8"?>

    <caml xmlns="\(namespace)">
      <MicaAssetManifest>
        <modules type="NSArray"/>
      </MicaAssetManifest>
    </caml>

    """

    static func fmt(_ value: Double) -> String {
        if value.isFinite && abs(value - value.rounded()) < 1e-9 && abs(value) < 1e12 {
            return String(Int(value.rounded()))
        }
        var s = String(format: "%.4f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    private static func rootOpen(pointW: Int, pointH: Int) -> String {
        let w = fmt(Double(pointW)), h = fmt(Double(pointH))
        let cx = fmt(Double(pointW) / 2), cy = fmt(Double(pointH) / 2)
        return "  <CALayer allowsEdgeAntialiasing=\"1\" allowsGroupOpacity=\"1\" bounds=\"0 0 \(w) \(h)\" contentsFormat=\"RGBA8\" cornerCurve=\"circular\" geometryFlipped=\"1\" hidden=\"0\" name=\"Root Layer\" position=\"\(cx) \(cy)\">"
    }

    private static func rootFooter(transition: TendieTransition = .none) -> [String] {
        var o: [String] = []
        let keyPath = "transform.scale.xy"
        let scale = transition.unlockScale
        o.append("    <scriptComponents/>")
        o.append("    <states>")
        for state in ["Locked", "Unlock", "Sleep"] {
            if let scale {
                let value = state == "Unlock" ? scale : 1.0
                o.append("      <LKState name=\"\(state)\"><elements><LKStateSetValue targetId=\"#1\" keyPath=\"\(keyPath)\"><value type=\"real\" value=\"\(fmt(value))\"/></LKStateSetValue></elements></LKState>")
            } else {
                o.append("      <LKState name=\"\(state)\"><elements/></LKState>")
            }
        }
        o.append("    </states>")
        o.append("    <stateTransitions>")
        let pairs = [("*", "Unlock"), ("Unlock", "*"), ("*", "Locked"), ("Locked", "*"), ("*", "Sleep"), ("Sleep", "*")]
        for (from, to) in pairs {
            if scale != nil {
                let anim = transition.animationXML(keyPath: keyPath)
                o.append("      <LKStateTransition fromState=\"\(from)\" toState=\"\(to)\"><elements><LKStateTransitionElement key=\"\(keyPath)\" targetId=\"#1\">\(anim)</LKStateTransitionElement></elements></LKStateTransition>")
            } else {
                o.append("      <LKStateTransition fromState=\"\(from)\" toState=\"\(to)\"><elements/></LKStateTransition>")
            }
        }
        o.append("    </stateTransitions>")
        return o
    }

    /// Документ Background: один слой с последовательностью кадров (keyPath = contents).
    static func framesDocument(pointW: Int, pointH: Int, frameAssets: [String], duration: Double, loop: Bool,
                               transition: TendieTransition = .none) -> String {
        let w = fmt(Double(pointW)), h = fmt(Double(pointH))
        let cx = fmt(Double(pointW) / 2), cy = fmt(Double(pointH) / 2)
        let layerID = transition.unlockScale != nil ? " id=\"#1\"" : ""
        var o: [String] = []
        o.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        o.append("")
        o.append("<caml xmlns=\"\(namespace)\">")
        o.append(rootOpen(pointW: pointW, pointH: pointH))
        o.append("    <sublayers>")
        o.append("      <CALayer\(layerID) allowsEdgeAntialiasing=\"1\" allowsGroupOpacity=\"1\" bounds=\"0 0 \(w) \(h)\" contentsFormat=\"RGBA8\" cornerCurve=\"circular\" hidden=\"0\" name=\"Frame Sequence\" position=\"\(cx) \(cy)\">")
        if let first = frameAssets.first {
            o.append("        <contents type=\"CGImage\" src=\"\(first)\"/>")
        }
        if frameAssets.count >= 2 {
            let repeatCount = loop ? "inf" : "0"
            o.append("        <animations>")
            o.append("          <animation type=\"CAKeyframeAnimation\" calculationMode=\"linear\" keyPath=\"contents\" autoreverses=\"0\" beginTime=\"1e-100\" duration=\"\(fmt(max(0.05, duration)))\" removedOnCompletion=\"0\" repeatCount=\"\(repeatCount)\" repeatDuration=\"0\" speed=\"1\" timeOffset=\"0\">")
            o.append("            <values>")
            for asset in frameAssets {
                o.append("              <CGImage src=\"\(asset)\"/>")
            }
            o.append("            </values>")
            o.append("          </animation>")
            o.append("        </animations>")
        }
        o.append("      </CALayer>")
        o.append("    </sublayers>")
        o += rootFooter(transition: transition)
        o.append("  </CALayer>")
        o.append("</caml>")
        return o.joined(separator: "\n") + "\n"
    }

    /// Пустой документ (Floating / Foreground) — только корневой слой.
    static func emptyDocument(pointW: Int, pointH: Int) -> String {
        var o: [String] = []
        o.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        o.append("")
        o.append("<caml xmlns=\"\(namespace)\">")
        o.append(rootOpen(pointW: pointW, pointH: pointH))
        o += rootFooter()
        o.append("  </CALayer>")
        o.append("</caml>")
        return o.joined(separator: "\n") + "\n"
    }

    /// index.xml — служебный plist документа CAML.
    static func indexXML(pointW: Int, pointH: Int) -> String {
        let w = fmt(Double(pointW)), h = fmt(Double(pointH))
        let entries: [(String, String)] = [
            ("assetManifest", "<string>assetManifest.caml</string>"),
            ("documentHeight", "<real>\(h)</real>"),
            ("documentResizesToView", "<false/>"),
            ("documentWidth", "<real>\(w)</real>"),
            ("dynamicGuidesEnabled", "<true/>"),
            ("geometryFlipped", "<false/>"),
            ("guidesEnabled", "<true/>"),
            ("interactiveMouseEventsEnabled", "<true/>"),
            ("interactiveShowsCursor", "<true/>"),
            ("interactiveTouchEventsEnabled", "<false/>"),
            ("loopEnd", "<real>+infinity</real>"),
            ("loopStart", "<real>0.0</real>"),
            ("loopingEnabled", "<true/>"),
            ("multitouchDisablesMouse", "<false/>"),
            ("multitouchEnabled", "<false/>"),
            ("plugins", "<array/>"),
            ("presentationMouseEventsEnabled", "<true/>"),
            ("presentationShowsCursor", "<true/>"),
            ("presentationTouchEventsEnabled", "<false/>"),
            ("rootDocument", "<string>main.caml</string>"),
            ("savesWindowFrame", "<false/>"),
            ("scalesToFitInPlayer", "<true/>"),
            ("showsTouches", "<true/>"),
            ("snappingEnabled", "<true/>"),
            ("timelineMarkers", "<string>[(null)]</string>"),
            ("touchesColor", "<string>1 1 0 0.8</string>"),
            ("unitsInPixelsInPlayer", "<false/>")
        ]
        var o = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        o += "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        o += "<plist version=\"1.0\">\n<dict>\n"
        for (key, value) in entries {
            o += "\t<key>\(key)</key>\n\t\(value)\n"
        }
        o += "</dict>\n</plist>\n"
        return o
    }
}
