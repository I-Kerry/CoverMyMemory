//
//  NotificationSyncService.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 19.11.2026.
//

import Foundation

@MainActor
public final class NotificationSyncService {
    
    private let reminderRepository: ReminderRepository
    private let personRepository: PersonRepository
    private let notificationScheduler: NotificationScheduler
    private let geofenceScheduler: GeofenceScheduling
    private let preferencesStorage: UserPreferencesStorage
    
    public init(
        reminderRepository: ReminderRepository? = nil,
        personRepository: PersonRepository? = nil,
        notificationScheduler: NotificationScheduler? = nil,
        geofenceScheduler: GeofenceScheduling? = nil,
        preferencesStorage: UserPreferencesStorage? = nil
    ) {
        let storage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        self.preferencesStorage = storage
        self.reminderRepository = reminderRepository ?? SwiftDataReminderRepository()
        self.personRepository = personRepository ?? SwiftDataPersonRepository()
        self.geofenceScheduler = geofenceScheduler ?? CoreLocationGeofenceScheduler(preferencesStorage: storage)
        self.notificationScheduler = notificationScheduler ?? UserNotificationsScheduler(preferencesStorage: storage)
    }
    
    public func syncAllNotifications() async {
        guard preferencesStorage.notificationsEnabled else {
            await notificationScheduler.cancelAllNotifications()
            await geofenceScheduler.removeAllGeofences()
            return
        }
        
        do {
            let people = try await personRepository.fetchAll()
            let peopleMap = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.name) })
            let reminders = try await reminderRepository.fetchAll()
            let hasAlwaysLocationAccess = geofenceScheduler.authorizationState() == .authorizedAlways
            
            for reminder in reminders {
                let personName = reminder.personID.flatMap { peopleMap[$0] }
                if reminder.isLocationReminder {
                    await notificationScheduler.cancelNotifications(for: reminder.id)
                    if reminder.isGeofenceActive() && hasAlwaysLocationAccess {
                        try? await geofenceScheduler.scheduleGeofence(for: reminder, personName: personName)
                    } else {
                        await geofenceScheduler.removeGeofence(for: reminder.id)
                    }
                } else if reminder.isSnoozeEnabled && reminder.timeOptional != nil {
                    await geofenceScheduler.removeGeofence(for: reminder.id)
                    try? await notificationScheduler.scheduleSnoozeLoop(for: reminder, personName: personName)
                } else {
                    await geofenceScheduler.removeGeofence(for: reminder.id)
                    try? await notificationScheduler.scheduleNotifications(for: reminder, personName: personName)
                }
            }
        } catch {
            // Silently ignore sync failures on background refresh
        }
    }
}
