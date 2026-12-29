//
//  RemoteImage.swift
//  Tendies Maker
//
//  Загрузка и показ удалённых превью: обычные картинки и анимированные GIF.
//

import SwiftUI
import UIKit
import ImageIO

enum GIFDecoder {
    /// Декодирует GIF в массив кадров (с прореживанием, чтобы не есть много памяти).
    static func decode(data: Data, maxFrames: Int = 72) -> (frames: [UIImage], duration: Double)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let stride = max(1, Int((Double(count) / Double(maxFrames)).rounded(.up)))
        var frames: [UIImage] = []
        var total: Double = 0
        var index = 0
        while index < count {
            if let cg = CGImageSourceCreateImageAtIndex(source, index, nil) {
                frames.append(UIImage(cgImage: cg))
                total += delay(source: source, index: index) * Double(stride)
            }
            index += stride
        }
        guard !frames.isEmpty else { return nil }
        return (frames, max(total, 0.08))
    }

    private static func delay(source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return 0.08 }
        if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.02 { return unclamped }
        if let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0.02 { return clamped }
        return 0.08
    }
}

struct AnimatedGIFView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .clear
        if let gif = GIFDecoder.decode(data: data), gif.frames.count > 1 {
            view.animationImages = gif.frames
            view.animationDuration = gif.duration
            view.animationRepeatCount = 0
            view.startAnimating()
        } else if let image = UIImage(data: data) {
            view.image = image
        }
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {}
}

struct RemoteImageView: View {
    let url: URL?
    let isGIF: Bool

    @State private var data: Data?
    @State private var failed = false

    private static let cache = NSCache<NSString, NSData>()

    var body: some View {
        ZStack {
            if let data {
                if isGIF {
                    AnimatedGIFView(data: data)
                } else if let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            } else if failed || url == nil {
                placeholder
            } else {
                ZStack {
                    Color.black.opacity(0.25)
                    ProgressView().tint(.white)
                }
            }
        }
        .clipped()
        .task(id: url?.absoluteString) { await load() }
    }

    private var placeholder: some View {
        ZStack {
            Color.black.opacity(0.30)
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.45))
        }
    }

    private func load() async {
        guard let url else { return }
        if data != nil { return }
        let key = url.absoluteString as NSString
        if let cached = RemoteImageView.cache.object(forKey: key) {
            await MainActor.run { self.data = cached as Data }
            return
        }
        failed = false
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 25
            let (d, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            RemoteImageView.cache.setObject(d as NSData, forKey: key)
            await MainActor.run { self.data = d }
        } catch {
            await MainActor.run { self.failed = true }
        }
    }
}
