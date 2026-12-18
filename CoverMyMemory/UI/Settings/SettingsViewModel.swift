//
//  SettingsViewModel.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 20.11.2026.
//

import Foundation
import os

@Observable
@MainActor
public final class SettingsViewModel {
    
    private let preferencesStorage: UserPreferencesStorage
    private let notificationScheduler: NotificationScheduler
    private let geofenceScheduler: GeofenceScheduling
    private let notificationSyncService: NotificationSyncService
    private let reminderRepository: ReminderRepository
    private let personRepository: PersonRepository
    private let photoStorage: PhotoStorage
    private let bundle: Bundle
    private let observationTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    
    public let purchaseManager: any PurchaseManaging
    public private(set) var isResetting = false
    public private(set) var isPurchasing = false
    public private(set) var isPro = false
    
    public var notificationsEnabled: Bool {
        didSet {
            preferencesStorage.notificationsEnabled = notificationsEnabled
        }
    }
    
    public var selectedAppearance: String {
        didSet {
            preferencesStorage.selectedAppearance = selectedAppearance
        }
    }
    
    public var appVersion: String {
        let shortVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        if let buildNumber = bundle.infoDictionary?["CFBundleVersion"] as? String, !buildNumber.isEmpty {
            return "\(shortVersion) (\(buildNumber))"
        }
        return shortVersion
    }
    
    public init(
        preferencesStorage: UserPreferencesStorage? = nil,
        notificationScheduler: NotificationScheduler? = nil,
        geofenceScheduler: GeofenceScheduling? = nil,
        notificationSyncService: NotificationSyncService? = nil,
        reminderRepository: ReminderRepository? = nil,
        personRepository: PersonRepository? = nil,
        photoStorage: PhotoStorage? = nil,
        purchaseManager: (any PurchaseManaging)? = nil,
        bundle: Bundle = .main
    ) {
        let storage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        let scheduler = notificationScheduler ?? UserNotificationsScheduler(preferencesStorage: storage)
        let resolvedGeofenceScheduler = geofenceScheduler ?? CoreLocationGeofenceScheduler(preferencesStorage: storage)
        let resolvedPurchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault(preferencesStorage: preferencesStorage)
        
        self.preferencesStorage = storage
        self.notificationScheduler = scheduler
        self.geofenceScheduler = resolvedGeofenceScheduler
        self.notificationSyncService = notificationSyncService ?? NotificationSyncService(
            notificationScheduler: scheduler,
            geofenceScheduler: resolvedGeofenceScheduler,
            preferencesStorage: storage
        )
        self.reminderRepository = reminderRepository ?? SwiftDataReminderRepository()
        self.personRepository = personRepository ?? SwiftDataPersonRepository()
        self.photoStorage = photoStorage ?? FilePhotoStorage()
        self.purchaseManager = resolvedPurchaseManager
        self.bundle = bundle
        
        self.notificationsEnabled = storage.notificationsEnabled
        self.selectedAppearance = storage.selectedAppearance
        self.isPro = resolvedPurchaseManager.isPro
        
        observePurchaseStatus()
    }
    
    deinit {
        observationTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
    }
    
    private func observePurchaseStatus() {
        let manager = purchaseManager
        let task = Task { @MainActor [weak self] in
            for await status in manager.isProStream {
                guard let self, !Task.isCancelled else { break }
                self.isPro = status
            }
        }
        observationTaskLock.withLock { $0 = task }
    }
    
    public func handleNotificationsChange(isEnabled: Bool) async {
        preferencesStorage.notificationsEnabled = isEnabled
        if isEnabled {
            _ = try? await notificationScheduler.requestAuthorization()
            await notificationSyncService.syncAllNotifications()
        } else {
            await notificationScheduler.cancelAllNotifications()
            await geofenceScheduler.removeAllGeofences()
        }
    }
    
    public func selectAppearance(_ theme: AppTheme) {
        selectedAppearance = theme.rawValue
        AppTheme.applyToAllWindows(rawValue: theme.rawValue)
    }
    
    public func syncProStatus() {
        isPro = purchaseManager.isPro
    }
    
    public func purchasePro() async throws {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        try await purchaseManager.purchasePro()
        isPro = purchaseManager.isPro
    }
    
    public func restorePurchases() async throws {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        try await purchaseManager.restorePurchases()
        isPro = purchaseManager.isPro
    }
    
#if DEBUG
    public func setDebugProStatus(_ isPro: Bool) {
        purchaseManager.setDebugProStatus(isPro)
        self.isPro = purchaseManager.isPro
    }
#endif
    
    public func resetAllData() async throws {
        guard !isResetting else { return }
        isResetting = true
        defer { isResetting = false }
        
        await notificationScheduler.cancelAllNotifications()
        await geofenceScheduler.removeAllGeofences()
        try await reminderRepository.deleteAll()
        try await personRepository.deleteAll()
        try await photoStorage.deleteAllPhotos()
    }
}
