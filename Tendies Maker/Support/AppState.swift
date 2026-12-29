//
//  AppState.swift
//  Tendies Maker
//
//  Общее состояние приложения: выбранная вкладка и всплывающие уведомления.
//

import SwiftUI
import Combine

enum AppTab: Hashable {
    case maker
    case gallery
    case exploits
    case pairing
    case tools
}

struct AppBanner: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let tint: Color
    let icon: String

    static func success(_ text: String) -> AppBanner {
        AppBanner(text: text, tint: Palette.green, icon: "checkmark.circle.fill")
    }

    static func info(_ text: String) -> AppBanner {
        AppBanner(text: text, tint: Palette.accent, icon: "info.circle.fill")
    }

    static func error(_ text: String) -> AppBanner {
        AppBanner(text: text, tint: Palette.red, icon: "exclamationmark.triangle.fill")
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .maker
    @Published var banner: AppBanner?
    @Published var inspectorURL: URL?
    @Published var openInspector: Bool = false
    @Published var applyTendie: SavedTendie?

    private var bannerTask: Task<Void, Never>?

    func showBanner(_ banner: AppBanner) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            self.banner = banner
        }
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    if self?.banner?.id == banner.id {
                        self?.banner = nil
                    }
                }
            }
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { banner = nil }
    }
}
