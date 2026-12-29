//
//  Tendies_MakerApp.swift
//  Tendies Maker
//

import SwiftUI

@main
struct Tendies_MakerApp: App {
    init() {
        tm_install_crash_handlers(ApplyLog.crashLogURL.path)
        ApplyLog.add("--- запуск приложения ---")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
