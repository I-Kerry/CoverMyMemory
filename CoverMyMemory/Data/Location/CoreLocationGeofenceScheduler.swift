//
//  CoreLocationGeofenceScheduler.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import Foundation
import CoreLocation
import UserNotifications

nonisolated private final class LocationAuthorizationDelegateProxy: NSObject, CLLocationManagerDelegate, Sendable {
    private let onAuthorizationChange: @MainActor @Sendable (CLAuthorizationStatus) -> Void
    
    init(onAuthorizationChange: @escaping @MainActor @Sendable (CLAuthorizationStatus) -> Void) {
        self.onAuthorizationChange = onAuthorizationChange
        super.init()
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            onAuthorizationChange(status)
        }
    }
}

@MainActor
private final class GeofenceSchedulerState {
    let locationManager: CLLocationManager
    let center: UNUserNotificationCenter
    let preferencesStorage: UserPreferencesStorage
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    
    init(
        locationManager: CLLocationManager,
        center: UNUserNotificationCenter,
        preferencesStorage: UserPreferencesStorage
    ) {
        self.locationManager = locationManager
        self.center = center
        self.preferencesStorage = preferencesStorage
    }
    
    func authorizationState() -> GeofenceAuthorizationState {
        mapAuthorizationStatus(locationManager.authorizationStatus)
    }
    
    func handleAuthorizationUpdate(_ status: CLAuthorizationStatus) {
        guard status != .notDetermined else { return }
        if let continuation = authContinuation {
            authContinuation = nil
            continuation.resume(returning: status)
        }
    }
    
    func requestAlwaysAuthorization() async -> GeofenceAuthorizationState {
        let current = locationManager.authorizationStatus
        switch current {
        case .authorizedAlways:
            return .authorizedAlways
        case .notDetermined:
            let resolvedStatus: CLAuthorizationStatus = await withCheckedContinuation { continuation in
                if let existing = self.authContinuation {
                    self.authContinuation = nil
                    existing.resume(returning: current)
                }
                self.authContinuation = continuation
                self.locationManager.requestAlwaysAuthorization()
            }
            return mapAuthorizationStatus(resolvedStatus)
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
            return mapAuthorizationStatus(locationManager.authorizationStatus)
        case .denied, .restricted:
            return .deniedOrRestricted
        @unknown default:
            return .deniedOrRestricted
        }
    }
    
    private func mapAuthorizationStatus(_ status: CLAuthorizationStatus) -> GeofenceAuthorizationState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .authorizedWhenInUse:
            return .whenInUseOnly
        case .authorizedAlways:
            return .authorizedAlways
        case .denied, .restricted:
            return .deniedOrRestricted
        @unknown default:
            return .deniedOrRestricted
        }
    }
}

nonisolated public final class CoreLocationGeofenceScheduler: GeofenceScheduling {
    
    private let state: GeofenceSchedulerState
    private let delegateProxy: LocationAuthorizationDelegateProxy
    
    @MainActor
    public init(
        locationManager: CLLocationManager? = nil,
        center: UNUserNotificationCenter? = nil,
        preferencesStorage: UserPreferencesStorage? = nil
    ) {
        let manager = locationManager ?? CLLocationManager()
        let resolvedCenter = center ?? .current()
        let resolvedStorage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        let stateContainer = GeofenceSchedulerState(
            locationManager: manager,
            center: resolvedCenter,
            preferencesStorage: resolvedStorage
        )
        let proxy = LocationAuthorizationDelegateProxy { status in
            stateContainer.handleAuthorizationUpdate(status)
        }
        manager.delegate = proxy
        
        self.state = stateContainer
        self.delegateProxy = proxy
    }
    
    @MainActor
    public func authorizationState() -> GeofenceAuthorizationState {
        state.authorizationState()
    }
    
    @MainActor
    public func requestAuthorization() async -> Bool {
        let result = await state.requestAlwaysAuthorization()
        return result == .authorizedAlways
    }
    
    @MainActor
    public func scheduleGeofence(for reminder: Reminder, personName: String?) async throws {
        await removeGeofence(for: reminder.id)
        
        guard reminder.isLocationReminder,
              let latitude = reminder.locationLatitude,
              let longitude = reminder.locationLongitude else {
            throw GeofenceScheduleError.missingLocationData
        }
        
        guard state.preferencesStorage.notificationsEnabled else { return }
        guard reminder.isGeofenceActive() else { return }
        
        var notificationSettings = await state.center.notificationSettings()
        if notificationSettings.authorizationStatus == .notDetermined {
            _ = try? await state.center.requestAuthorization(options: [.alert, .sound, .badge])
            notificationSettings = await state.center.notificationSettings()
        }
        
        guard notificationSettings.authorizationStatus == .authorized || notificationSettings.authorizationStatus == .provisional else {
            throw GeofenceScheduleError.notificationsDenied
        }
        
        var authState = authorizationState()
        if authState == .notDetermined {
            _ = await requestAuthorization()
            authState = authorizationState()
        }
        
        switch authState {
        case .authorizedAlways:
            break
        case .whenInUseOnly:
            throw GeofenceScheduleError.whenInUseOnlyRequiresAlways
        case .notDetermined, .deniedOrRestricted:
            throw GeofenceScheduleError.permissionDenied
        }
        
        let currentCount = await activeGeofenceCount(excluding: reminder.id)
        guard currentCount < Constants.Geofence.maxRegionsLimit else {
            throw GeofenceScheduleError.regionLimitReached(limit: Constants.Geofence.maxRegionsLimit)
        }
        
        let requestedRadius = reminder.locationRadius ?? Constants.Geofence.defaultRadius
        let clampedRadius = min(
            max(requestedRadius, Constants.Geofence.minRadius),
            Constants.Geofence.maxRadius
        )
        let safeRadius = min(clampedRadius, state.locationManager.maximumRegionMonitoringDistance)
        
        let identifier = geofenceIdentifier(for: reminder.id)
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let region = CLCircularRegion(center: coordinate, radius: safeRadius, identifier: identifier)
        
        let event = reminder.resolvedLocationEvent
        region.notifyOnEntry = (event == .arrive)
        region.notifyOnExit = (event == .depart)
        
        let content = makeNotificationContent(for: reminder, personName: personName, event: event)
        let trigger = UNLocationNotificationTrigger(region: region, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        
        do {
            try await state.center.add(request)
        } catch {
            throw GeofenceScheduleError.underlying(error.localizedDescription)
        }
    }
    
    @MainActor
    public func removeGeofence(for reminderId: UUID) async {
        let identifier = geofenceIdentifier(for: reminderId)
        state.center.removePendingNotificationRequests(withIdentifiers: [identifier])
        state.center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
    
    @MainActor
    public func removeAllGeofences() async {
        let prefix = Constants.Geofence.notificationIdentifierPrefix
        let pending = await state.center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(prefix) }
        if !pending.isEmpty {
            state.center.removePendingNotificationRequests(withIdentifiers: pending)
        }
        
        let delivered = await state.center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0.hasPrefix(prefix) }
        if !delivered.isEmpty {
            state.center.removeDeliveredNotifications(withIdentifiers: delivered)
        }
    }
    
    @MainActor
    public func activeGeofenceCount(excluding reminderId: UUID?) async -> Int {
        let excludedIdentifier = reminderId.map { geofenceIdentifier(for: $0) }
        let prefix = Constants.Geofence.notificationIdentifierPrefix
        let pending = await state.center.pendingNotificationRequests()
        return pending.filter { request in
            let isGeofence = (request.trigger is UNLocationNotificationTrigger) || request.identifier.hasPrefix(prefix)
            if let excludedIdentifier {
                return isGeofence && request.identifier != excludedIdentifier
            }
            return isGeofence
        }.count
    }
    
    @MainActor
    public func isUserCurrentlyInsideRegion(latitude: Double, longitude: Double, radius: Double) -> Bool? {
        let auth = authorizationState()
        guard auth == .authorizedAlways || auth == .whenInUseOnly else { return nil }
        guard let currentLocation = state.locationManager.location,
              currentLocation.horizontalAccuracy >= 0 else {
            return nil
        }
        let target = CLLocation(latitude: latitude, longitude: longitude)
        return currentLocation.distance(from: target) <= radius
    }
    
    // MARK: - Helpers
    private func geofenceIdentifier(for reminderId: UUID) -> String {
        "\(Constants.Geofence.notificationIdentifierPrefix)\(reminderId.uuidString)"
    }
    
    @MainActor
    private func makeNotificationContent(
        for reminder: Reminder,
        personName: String?,
        event: LocationTriggerEvent
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        
        let locationTitle = reminder.locationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLocation = (locationTitle?.isEmpty == false ? locationTitle : nil) ?? "selected location"
        let actionPhrase: String
        switch event {
        case .arrive:
            actionPhrase = "Arriving at \(resolvedLocation)"
        case .depart:
            actionPhrase = "Leaving \(resolvedLocation)"
        }
        
        if let name = personName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            content.body = "For \(name) • \(actionPhrase)"
        } else {
            content.body = actionPhrase
        }
        
        content.userInfo = [
            "reminderId": reminder.id.uuidString,
            "type": "geofence",
            "event": event.rawValue
        ]
        return content
    }
}
