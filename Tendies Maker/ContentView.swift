//
//  ContentView.swift
//  Tendies Maker
//
//  Корневой контейнер: вкладки, уведомления, приём файлов .tendies.
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var appState = AppState()
    @StateObject private var library = TendieLibrary()
    @StateObject private var pairing = PairingStore.shared
    @StateObject private var remote = RemoteLibrary()

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $appState.selectedTab) {
                MakerView()
                    .tabItem { Label("Создать", systemImage: "wand.and.stars") }
                    .tag(AppTab.maker)

                GalleryView()
                    .tabItem { Label("Галерея", systemImage: "photo.stack") }
                    .tag(AppTab.gallery)

                ExploitsView()
                    .tabItem { Label("Уязвимости", systemImage: "ladybug") }
                    .tag(AppTab.exploits)

                PairingView()
                    .tabItem { Label("Pairing", systemImage: "cable.connector") }
                    .tag(AppTab.pairing)

                ToolsView()
                    .tabItem { Label("Ещё", systemImage: "square.grid.2x2") }
                    .tag(AppTab.tools)
            }
            .tint(Palette.accent)

            if let banner = appState.banner {
                BannerView(banner: banner)
                    .padding(.top, 6)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { appState.dismissBanner() }
                    .zIndex(5)
            }
        }
        // .sheet должен стоять ДО .environmentObject: иначе содержимое окна
        // не получает объекты окружения и падает на @EnvironmentObject.
        .onOpenURL { url in
            handleOpen(url)
        }
        .sheet(item: $appState.applyTendie) { item in
            ApplySheet(tendie: item)
                .environmentObject(appState)
                .environmentObject(library)
        }
        .environmentObject(appState)
        .environmentObject(library)
        .environmentObject(pairing)
        .environmentObject(remote)
    }

    private func handleOpen(_ url: URL) {
        guard url.isFileURL else { return }
        let ext = url.pathExtension.lowercased()
        guard ext == "tendies" else {
            appState.showBanner(.info("Tendies Maker открывает файлы .tendies"))
            return
        }
        let didStart = url.startAccessingSecurityScopedResource()
        Task {
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            do {
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("open-\(UUID().uuidString).tendies")
                try? FileManager.default.removeItem(at: copy)
                try FileManager.default.copyItem(at: url, to: copy)
                let item = try await library.addFile(at: copy, name: nil, source: .imported, originURL: nil, preview: nil)
                await MainActor.run {
                    appState.showBanner(.success("«\(item.name)» — добавлено в библиотеку"))
                    appState.selectedTab = .maker
                }
            } catch {
                await MainActor.run {
                    appState.showBanner(.error("Не удалось открыть файл: \(error.localizedDescription)"))
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
