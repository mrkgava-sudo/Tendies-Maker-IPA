//
//  LockScreenMock.swift
//  Tendies Maker
//
//  Макет экрана блокировки для превью обоев и видео-превью.
//

import SwiftUI
import AVFoundation
import UIKit

struct LockScreenMock: View {
    var image: UIImage? = nil
    var videoURL: URL? = nil
    var showClock: Bool = true
    var cornerRadius: CGFloat = 34

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Color.black
                if let videoURL {
                    LoopingPlayerView(url: videoURL)
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: h)
                        .clipped()
                } else {
                    placeholder(w: w, h: h)
                }

                // Оверлей локскрина
                VStack(spacing: 0) {
                    // Dynamic Island
                    if h > 260 {
                        Capsule()
                            .fill(Color.black)
                            .frame(width: w * 0.30, height: max(16, h * 0.035))
                            .padding(.top, h * 0.022)
                    }
                    Spacer()
                }

                VStack(spacing: 0) {
                    if showClock {
                        Text(lockDateString)
                            .font(.system(size: max(10, w * 0.048), weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                        Text("09:41")
                            .font(.system(size: max(24, w * 0.29), weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    }
                    Spacer()
                    if h > 320 {
                        HStack {
                            lockButton(icon: "flashlight.off.fill", diameter: w * 0.135)
                            Spacer()
                            lockButton(icon: "camera.fill", diameter: w * 0.135)
                        }
                        .padding(.horizontal, w * 0.085)
                        .padding(.bottom, h * 0.05)
                    }
                }
                .padding(.top, h * 0.115)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 18, y: 10)
    }

    private var lockDateString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter.string(from: Date()).capitalized
    }

    private func lockButton(icon: String, diameter: CGFloat) -> some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)
            Circle().fill(Color.black.opacity(0.25))
            Image(systemName: icon)
                .font(.system(size: diameter * 0.38, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: diameter, height: diameter)
    }

    private func placeholder(w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            Color(red: 0.08, green: 0.08, blue: 0.14)
            VStack(spacing: 10) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: min(w, 120) * 0.34, weight: .thin))
                    .foregroundStyle(.white.opacity(0.25))
                Text("Превью появится\nпосле выбора видео")
                    .font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(12)
        }
    }
}

/// Проигрывает видео по кругу без звука (для превью в макете экрана).
struct LoopingPlayerView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(url: url)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {}

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var currentURL: URL?

        func configure(url: URL) {
            guard currentURL != url else { return }
            currentURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer()
            player.isMuted = true
            player.actionAtItemEnd = .none
            let looper = AVPlayerLooper(player: player, templateItem: item)
            let playerLayer = layer as? AVPlayerLayer
            playerLayer?.player = player
            playerLayer?.videoGravity = .resizeAspectFill
            playerLayer?.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            player.play()
            self.queuePlayer = player
            self.looper = looper
        }
    }
}
