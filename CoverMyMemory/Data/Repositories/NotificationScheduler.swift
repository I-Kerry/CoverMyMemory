//
//  NotificationScheduler.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 01.11.2026.
//

import Foundation

public nonisolated enum NotificationScheduleError: Error, Sendable, LocalizedError, Equatable {
    case pendingLimitExceeded(current: Int, limit: Int)
    
    public var errorDescription: String? {
        switch self {
        case .pendingLimitExceeded(let current, _):
            return "You have too many active scheduled notifications (\(current)/\(Constants.Snooze.maxSystemPendingLimit)). Complete or turn off Snooze on older reminders first."
        }
    }
}

@MainActor
public protocol NotificationScheduler: AnyObject {
    func requestAuthorization() async throws -> Bool
    func scheduleNotifications(for reminder: Reminder, personName: String?) async throws
    func scheduleSnoozeLoop(for reminder: Reminder, personName: String?) async throws
    func pendingNotificationCount(excluding reminderId: UUID?) async -> Int
    func cancelNotifications(for reminderId: UUID) async
    func cancelAllNotifications() async
}

public extension NotificationScheduler {
    func scheduleSnoozeLoop(for reminder: Reminder) async throws {
        try await scheduleSnoozeLoop(for: reminder, personName: nil)
    }
    
    func scheduleSnoozeLoop(for reminder: Reminder, personName: String?) async throws {
        try await scheduleNotifications(for: reminder, personName: personName)
    }
    
    func pendingNotificationCount(excluding reminderId: UUID?) async -> Int {
        0
    }
}
