//
//  CoverMyMemoryApp.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 30.10.2026.
//

import SwiftUI
import SwiftData

@main
struct CoverMyMemoryApp: App {
    @AppStorage(Constants.UserDefaultsKeys.selectedAppearance) private var selectedAppearance = "System"
    @Environment(\.scenePhase) private var scenePhase
    private let purchaseManager: any PurchaseManaging = PurchaseManagerFactory.makeDefault()
    private let notificationActionHandler = NotificationActionHandler()
    
    init() {
        notificationActionHandler.configure()
    }
    
    var body: some Scene {
        WindowGroup {
            MainTabBarWrapper(purchaseManager: purchaseManager)
                .preferredColorScheme(colorScheme)
                .task {
                    purchaseManager.configure()
                    let scheduler = UserNotificationsScheduler()
                    _ = try? await scheduler.requestAuthorization()
                    await NotificationSyncService().syncAllNotifications()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task {
                            await purchaseManager.refreshStatus()
                            await NotificationSyncService().syncAllNotifications()
                        }
                    }
                }
        }
        .modelContainer(AppDatabase.shared.container)
    }
    
    private var colorScheme: ColorScheme? {
        switch selectedAppearance {
        case "Light": return .light
        case "Dark": return .dark
        default: return nil
        }
    }
}
