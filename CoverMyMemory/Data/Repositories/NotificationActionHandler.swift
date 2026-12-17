//
//  NotificationActionHandler.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 15.12.2026.
//

import Foundation
import UserNotifications

nonisolated private final class NotificationCenterDelegateProxy: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let onNotificationResponse: @MainActor @Sendable (String, String?) async -> Void
    
    init(onNotificationResponse: @escaping @MainActor @Sendable (String, String?) async -> Void) {
        self.onNotificationResponse = onNotificationResponse
        super.init()
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionIdentifier = response.actionIdentifier
        let reminderIdString = response.notification.request.content.userInfo["reminderId"] as? String
        await onNotificationResponse(actionIdentifier, reminderIdString)
    }
}

nonisolated public final class NotificationActionHandler: Sendable {
    
    @MainActor
    private final class Dependencies {
        let reminderRepository: ReminderRepository
        let personRepository: PersonRepository
        let notificationScheduler: NotificationScheduler
        let geofenceScheduler: GeofenceScheduling
        let center: UNUserNotificationCenter
        let appNotificationCenter: NotificationCenter
        
        init(
            reminderRepository: ReminderRepository,
            personRepository: PersonRepository,
            notificationScheduler: NotificationScheduler,
            geofenceScheduler: GeofenceScheduling,
            center: UNUserNotificationCenter,
            appNotificationCenter: NotificationCenter
        ) {
            self.reminderRepository = reminderRepository
            self.personRepository = personRepository
            self.notificationScheduler = notificationScheduler
            self.geofenceScheduler = geofenceScheduler
            self.center = center
            self.appNotificationCenter = appNotificationCenter
        }
    }
    
    private let dependencies: Dependencies
    private let delegateProxy: NotificationCenterDelegateProxy
    
    @MainActor
    public init(
        reminderRepository: ReminderRepository? = nil,
        personRepository: PersonRepository? = nil,
        notificationScheduler: NotificationScheduler? = nil,
        geofenceScheduler: GeofenceScheduling? = nil,
        center: UNUserNotificationCenter? = nil,
        appNotificationCenter: NotificationCenter? = nil
    ) {
        let resolvedCenter = center ?? .current()
        let deps = Dependencies(
            reminderRepository: reminderRepository ?? SwiftDataReminderRepository(),
            personRepository: personRepository ?? SwiftDataPersonRepository(),
            notificationScheduler: notificationScheduler ?? UserNotificationsScheduler(center: resolvedCenter),
            geofenceScheduler: geofenceScheduler ?? CoreLocationGeofenceScheduler(center: resolvedCenter),
            center: resolvedCenter,
            appNotificationCenter: appNotificationCenter ?? .default
        )
        self.dependencies = deps
        self.delegateProxy = NotificationCenterDelegateProxy { actionIdentifier, reminderIdString in
            _ = await Self.processAction(
                actionIdentifier: actionIdentifier,
                reminderIdString: reminderIdString,
                dependencies: deps
            )
        }
    }
    
    @MainActor
    public func configure() {
        let markDoneAction = UNNotificationAction(
            identifier: Constants.Snooze.markDoneActionIdentifier,
            title: "Mark Done",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Constants.Snooze.categoryIdentifier,
            actions: [markDoneAction],
            intentIdentifiers: [],
            options: []
        )
        dependencies.center.setNotificationCategories([category])
        dependencies.center.delegate = delegateProxy
    }
    
    @MainActor
    @discardableResult
    public func handleAction(identifier: String, reminderIdString: String?, completionDate: Date = Date()) async -> Bool {
        await Self.processAction(
            actionIdentifier: identifier,
            reminderIdString: reminderIdString,
            completionDate: completionDate,
            dependencies: dependencies
        )
    }
    
    @MainActor
    @discardableResult
    public func markDone(reminderId: UUID, completionDate: Date = Date()) async -> Bool {
        await Self.completeReminderAndCancelLoop(
            reminderId: reminderId,
            completionDate: completionDate,
            dependencies: dependencies
        )
    }
    
    @MainActor
    private static func processAction(
        actionIdentifier: String,
        reminderIdString: String?,
        completionDate: Date = Date(),
        dependencies: Dependencies
    ) async -> Bool {
        guard actionIdentifier == Constants.Snooze.markDoneActionIdentifier,
              let reminderIdString,
              let reminderId = UUID(uuidString: reminderIdString) else {
            return false
        }
        return await completeReminderAndCancelLoop(
            reminderId: reminderId,
            completionDate: completionDate,
            dependencies: dependencies
        )
    }
    
    @MainActor
    private static func completeReminderAndCancelLoop(
        reminderId: UUID,
        completionDate: Date,
        dependencies: Dependencies
    ) async -> Bool {
        do {
            guard let reminder = try await dependencies.reminderRepository.fetch(by: reminderId) else {
                await dependencies.notificationScheduler.cancelNotifications(for: reminderId)
                await dependencies.geofenceScheduler.removeGeofence(for: reminderId)
                return false
            }
            
            if !reminder.isCompleted(on: completionDate) {
                _ = reminder.toggleCompletion(on: completionDate, now: completionDate)
                try await dependencies.reminderRepository.update(reminder)
            }
            
            if reminder.isLocationReminder {
                await dependencies.notificationScheduler.cancelNotifications(for: reminder.id)
                await dependencies.geofenceScheduler.removeGeofence(for: reminder.id)
            } else if reminder.isSingleOccurrence {
                await dependencies.notificationScheduler.cancelNotifications(for: reminder.id)
            } else {
                let personName: String?
                if let pid = reminder.personID {
                    personName = try? await dependencies.personRepository.fetch(by: pid)?.name
                } else {
                    personName = nil
                }
                await dependencies.notificationScheduler.cancelNotifications(for: reminder.id)
                try? await dependencies.notificationScheduler.scheduleNotifications(for: reminder, personName: personName)
            }
            
            dependencies.appNotificationCenter.post(
                name: Notification.Name(Constants.Snooze.reminderDidCompleteNotification),
                object: reminderId
            )
            return true
        } catch {
            return false
        }
    }
}
