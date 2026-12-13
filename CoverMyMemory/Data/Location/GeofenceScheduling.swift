//
//  GeofenceScheduling.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import Foundation

public nonisolated enum GeofenceAuthorizationState: Sendable, Equatable {
    case notDetermined
    case whenInUseOnly
    case authorizedAlways
    case deniedOrRestricted
}

public nonisolated enum GeofenceScheduleError: Error, Sendable, LocalizedError, Equatable {
    case missingLocationData
    case permissionDenied
    case whenInUseOnlyRequiresAlways
    case regionLimitReached(limit: Int)
    case notificationsDenied
    case underlying(String)
    
    public var errorDescription: String? {
        switch self {
        case .missingLocationData:
            return "Please select a location on the map before saving."
        case .permissionDenied:
            return "Location access is required for location reminders. Enable \"Always\" location permission in Settings."
        case .whenInUseOnlyRequiresAlways:
            return "Background location reminders require \"Always\" location access so alerts trigger even when the app is closed."
        case .regionLimitReached(let limit):
            return "iOS allows a maximum of \(limit) active location reminders. Complete or delete older ones to add another."
        case .notificationsDenied:
            return "Notifications are disabled for CoverMyMemory. Enable notifications in Settings to receive location alerts."
        case .underlying(let message):
            return message
        }
    }
}

public protocol GeofenceScheduling: AnyObject, Sendable {
    @MainActor func authorizationState() -> GeofenceAuthorizationState
    @MainActor func requestAuthorization() async -> Bool
    @MainActor func scheduleGeofence(for reminder: Reminder, personName: String?) async throws
    @MainActor func removeGeofence(for reminderId: UUID) async
    @MainActor func removeAllGeofences() async
    @MainActor func activeGeofenceCount(excluding reminderId: UUID?) async -> Int
    @MainActor func isUserCurrentlyInsideRegion(latitude: Double, longitude: Double, radius: Double) -> Bool?
}

public extension GeofenceScheduling {
    @MainActor
    func scheduleGeofence(for reminder: Reminder) async throws {
        try await scheduleGeofence(for: reminder, personName: nil)
    }
    
    @MainActor
    func removeGeofence(for reminder: Reminder) async {
        await removeGeofence(for: reminder.id)
    }
    
    @MainActor
    func activeGeofenceCount() async -> Int {
        await activeGeofenceCount(excluding: nil)
    }
}
