//
//  ReminderEditorViewModel.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 04.11.2026.
//

import Foundation
import Combine
import os

public nonisolated enum ReminderEditorSaveError: Error, Sendable, Equatable {
    case paywallRequired
    case alwaysPermissionRequired
}

@MainActor
public final class ReminderEditorViewModel: ObservableObject {
    
    // MARK: - Dependencies
    private let reminderRepository: ReminderRepository
    private let personRepository: PersonRepository
    private let photoStorage: PhotoStorage
    private let notificationScheduler: NotificationScheduler
    private let geofenceScheduler: GeofenceScheduling
    private let purchaseManager: any PurchaseManaging
    private let observationTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    public let reminderId: UUID?
    public var onPaywallRequested: (() -> Void)?
    
    // MARK: - Published State
    @Published public var title: String = "" {
        didSet { validate() }
    }
    
    @Published public var triggerMode: ReminderTriggerMode = .time {
        didSet {
            validate()
            refreshLocationStatusHint()
        }
    }
    
    
    
    @Published public var date: Date
    @Published public var selectedDateComponents: Set<DateComponents> {
        didSet {
            if let earliest = sortedSelectedDates.first,
               !Calendar.current.isDate(earliest, inSameDayAs: date) {
                date = earliest
            }
            validate()
        }
    }
    @Published public var hasTime = false {
        didSet {
            if !hasTime && isSnoozeEnabled {
                isSnoozeEnabled = false
            }
        }
    }
    @Published public var time: Date
    @Published public var deadlineEnabled = true
    @Published public var isSnoozeEnabled = false
    @Published public var snoozeInterval: SnoozeIntervalOption = .ten
    @Published public var repeatWeekdays: [Int] = []
    
    // MARK: - Location Trigger State
    @Published public var selectedLocation: LocationSearchResult? = nil {
        didSet {
            validate()
            refreshLocationStatusHint()
        }
    }
    @Published public var locationRadius: Double = Constants.Geofence.defaultRadius {
        didSet { refreshLocationStatusHint() }
    }
    @Published public var locationTriggerEvent: LocationTriggerEvent = .arrive {
        didSet { refreshLocationStatusHint() }
    }
    @Published public var geofenceRepeatType: GeofenceRepeatType = .never {
        didSet { validate() }
    }
    @Published public var geofenceWeekdays: [Int] = [] {
        didSet { validate() }
    }
    @Published public var showingAlwaysPermissionOnboarding = false
    @Published public private(set) var geofenceStatusHint: String? = nil
    
    @Published public var selectedPerson: Person? = nil
    @Published public var availablePeople: [Person] = []
    
    @Published public private(set) var isSaveEnabled = false
    @Published public private(set) var isEditMode = false
    @Published public private(set) var isLoading = false
    @Published public var errorMessage: String? = nil
    @Published public private(set) var isPro = false
    
    private var wasOriginallyGeofence = false
    
    public var sortedSelectedDates: [Date] {
        let calendar = Calendar.current
        let dates = selectedDateComponents.compactMap { components -> Date? in
            guard let rawDate = calendar.date(from: components) else { return nil }
            return calendar.startOfDay(for: rawDate)
        }
        return Array(Set(dates)).sorted()
    }
    
    private static func dateComponents(from date: Date, calendar: Calendar = .current) -> DateComponents {
        calendar.dateComponents([.calendar, .era, .year, .month, .day], from: date)
    }
    
    // MARK: - Initialization
    public init(
        reminderId: UUID? = nil,
        reminderRepository: ReminderRepository? = nil,
        personRepository: PersonRepository? = nil,
        photoStorage: PhotoStorage? = nil,
        notificationScheduler: NotificationScheduler? = nil,
        geofenceScheduler: GeofenceScheduling? = nil,
        purchaseManager: (any PurchaseManaging)? = nil,
        initialDate: Date = Date()
    ) {
        self.reminderId = reminderId
        self.isEditMode = (reminderId != nil)
        
        self.reminderRepository = reminderRepository ?? SwiftDataReminderRepository()
        self.personRepository = personRepository ?? SwiftDataPersonRepository()
        self.photoStorage = photoStorage ?? FilePhotoStorage()
        self.notificationScheduler = notificationScheduler ?? UserNotificationsScheduler()
        self.geofenceScheduler = geofenceScheduler ?? CoreLocationGeofenceScheduler()
        
        let resolvedPurchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
        self.purchaseManager = resolvedPurchaseManager
        self.isPro = resolvedPurchaseManager.isPro
        
        self.date = initialDate
        self.time = initialDate
        self.selectedDateComponents = [Self.dateComponents(from: initialDate)]
        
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
    
    public func requestPaywall() {
        onPaywallRequested?()
    }
    
    // MARK: - Lifecycle & Data Loading
    public func loadData() async {
        isLoading = true
        errorMessage = nil
        
        do {
            let people = try await personRepository.fetchAll()
            self.availablePeople = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            
            if let id = reminderId {
                if let reminder = try await reminderRepository.fetch(by: id) {
                    self.title = reminder.title
                    let resolvedDates = reminder.resolvedScheduledDates()
                    self.date = resolvedDates.first ?? reminder.dateRequired
                    self.selectedDateComponents = Set(resolvedDates.map { Self.dateComponents(from: $0) })
                    self.deadlineEnabled = reminder.deadlineEnabled
                    
                    if reminder.isLocationReminder,
                       let latitude = reminder.locationLatitude,
                       let longitude = reminder.locationLongitude {
                        self.wasOriginallyGeofence = true
                        self.triggerMode = .location
                        self.selectedLocation = LocationSearchResult(
                            name: reminder.locationName ?? "Pinned Location",
                            latitude: latitude,
                            longitude: longitude
                        )
                        self.locationRadius = reminder.locationRadius ?? Constants.Geofence.defaultRadius
                        self.locationTriggerEvent = reminder.resolvedLocationEvent
                        self.geofenceRepeatType = reminder.resolvedGeofenceRepeatType
                        self.geofenceWeekdays = reminder.repeatWeekdays
                        self.repeatWeekdays = []
                        self.hasTime = false
                    } else {
                        self.wasOriginallyGeofence = false
                        self.triggerMode = .time
                        self.repeatWeekdays = reminder.repeatWeekdays
                        if let timeOptional = reminder.timeOptional {
                            self.hasTime = true
                            self.time = timeOptional
                            self.isSnoozeEnabled = reminder.isSnoozeEnabled
                            self.snoozeInterval = reminder.resolvedSnoozeInterval
                        } else {
                            self.hasTime = false
                            self.time = reminder.dateRequired
                            self.isSnoozeEnabled = false
                        }
                    }
                    
                    if let personID = reminder.personID {
                        self.selectedPerson = self.availablePeople.first(where: { $0.id == personID })
                    }
                } else {
                    self.errorMessage = "Reminder not found"
                }
            }
        } catch {
            self.errorMessage = "Failed to load reminder data: \(error.localizedDescription)"
        }
        
        validate()
        isLoading = false
    }
    
    // MARK: - Validation
    public func validate() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isSaveEnabled = false
            return
        }
        
        switch triggerMode {
        case .time:
            isSaveEnabled = !selectedDateComponents.isEmpty
        case .location:
            let hasLocation = (selectedLocation != nil)
            let hasValidRecurrence = (geofenceRepeatType != .specificDays) || !geofenceWeekdays.isEmpty
            isSaveEnabled = hasLocation && hasValidRecurrence
        }
    }
    
    // MARK: - Location Helpers
    public func requestLocationAuthorizationForMapPicker() async {
        if geofenceScheduler.authorizationState() == .notDetermined {
            _ = await geofenceScheduler.requestAuthorization()
        }
        refreshLocationStatusHint()
    }
    
    public func updateSelectedLocation(_ location: LocationSearchResult, radius: Double) {
        self.selectedLocation = location
        self.locationRadius = radius
    }
    
    public func refreshLocationStatusHint() {
        guard triggerMode == .location, let location = selectedLocation else {
            geofenceStatusHint = nil
            return
        }
        
        guard let isInside = geofenceScheduler.isUserCurrentlyInsideRegion(
            latitude: location.latitude,
            longitude: location.longitude,
            radius: locationRadius
        ) else {
            geofenceStatusHint = nil
            return
        }
        
        switch (locationTriggerEvent, isInside) {
        case (.arrive, true):
            geofenceStatusHint = "You are currently inside this area. This reminder will trigger the next time you enter."
        case (.depart, false):
            geofenceStatusHint = "You are currently outside this area. This reminder will trigger the next time you leave after entering."
        default:
            geofenceStatusHint = nil
        }
    }
    
    // MARK: - Weekdays Recurrence
    public func toggleWeekday(_ day: Int) {
        if let index = repeatWeekdays.firstIndex(of: day) {
            repeatWeekdays.remove(at: index)
        } else {
            repeatWeekdays.append(day)
            repeatWeekdays.sort()
        }
    }
    
    public func isWeekdaySelected(_ day: Int) -> Bool {
        return repeatWeekdays.contains(day)
    }
    
    public func clearWeekdays() {
        repeatWeekdays.removeAll()
    }
    
    public func toggleGeofenceWeekday(_ day: Int) {
        if let index = geofenceWeekdays.firstIndex(of: day) {
            geofenceWeekdays.remove(at: index)
        } else {
            geofenceWeekdays.append(day)
            geofenceWeekdays.sort()
        }
    }
    
    // MARK: - Person Management
    public func selectPerson(_ person: Person?) {
        self.selectedPerson = person
    }
    
    @discardableResult
    public func createNewPerson(name: String, thumbnailData: Data? = nil, photoFileName: String? = nil) async throws -> Person {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "ReminderEditor", code: 400, userInfo: [NSLocalizedDescriptionKey: "Person name cannot be empty."])
        }
        
        let newPerson = Person(
            name: trimmed,
            photoFileName: photoFileName,
            photoThumbData: thumbnailData
        )
        
        try await personRepository.save(newPerson)
        
        let people = try await personRepository.fetchAll()
        self.availablePeople = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        self.selectedPerson = newPerson
        
        return newPerson
    }
    
    // MARK: - Persistence Actions
    @discardableResult
    public func save() async throws -> Reminder {
        errorMessage = nil
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            let error = NSError(domain: "ReminderEditor", code: 400, userInfo: [NSLocalizedDescriptionKey: "Reminder title cannot be empty."])
            errorMessage = error.localizedDescription
            throw error
        }
        
        switch triggerMode {
        case .time:
            return try await saveTimeReminder(trimmedTitle: trimmedTitle)
        case .location:
            return try await saveLocationReminder(trimmedTitle: trimmedTitle)
        }
    }
    
    private func saveTimeReminder(trimmedTitle: String) async throws -> Reminder {
        let sortedDates = sortedSelectedDates
        guard let primaryDate = sortedDates.first else {
            let error = NSError(domain: "ReminderEditor", code: 400, userInfo: [NSLocalizedDescriptionKey: "Please select at least one date."])
            errorMessage = error.localizedDescription
            throw error
        }
        let dateKeys = sortedDates.map { Reminder.dateFormatter.string(from: $0) }
        let optionalTime: Date? = hasTime ? time : nil
        let effectiveSnoozeEnabled = hasTime && isSnoozeEnabled && isPro
        
        if effectiveSnoozeEnabled {
            let currentPending = await notificationScheduler.pendingNotificationCount(excluding: reminderId)
            if currentPending > Constants.Snooze.pendingGuardLimit {
                let limitError = NotificationScheduleError.pendingLimitExceeded(
                    current: currentPending,
                    limit: Constants.Snooze.pendingGuardLimit
                )
                errorMessage = limitError.localizedDescription
                throw limitError
            }
        }
        
        if let id = reminderId {
            guard let reminder = try await reminderRepository.fetch(by: id) else {
                let error = NSError(domain: "ReminderEditor", code: 404, userInfo: [NSLocalizedDescriptionKey: "Reminder to update was not found."])
                errorMessage = error.localizedDescription
                throw error
            }
            
            reminder.title = trimmedTitle
            reminder.dateRequired = primaryDate
            reminder.scheduledDateKeys = dateKeys
            reminder.timeOptional = optionalTime
            reminder.deadlineEnabled = deadlineEnabled
            reminder.repeatWeekdays = repeatWeekdays
            reminder.personID = selectedPerson?.id
            reminder.isSnoozeEnabled = effectiveSnoozeEnabled
            reminder.snoozeIntervalMinutes = snoozeInterval.rawValue
            
            reminder.locationName = nil
            reminder.locationLatitude = nil
            reminder.locationLongitude = nil
            reminder.locationRadius = Constants.Geofence.defaultRadius
            reminder.locationTriggerType = nil
            reminder.geofenceRepeatType = GeofenceRepeatType.never.rawValue
            
            try await reminderRepository.update(reminder)
            await geofenceScheduler.removeGeofence(for: reminder.id)
            if effectiveSnoozeEnabled {
                try? await notificationScheduler.scheduleSnoozeLoop(for: reminder, personName: selectedPerson?.name)
            } else {
                try? await notificationScheduler.scheduleNotifications(for: reminder, personName: selectedPerson?.name)
            }
            return reminder
        } else {
            let newReminder = Reminder(
                title: trimmedTitle,
                personID: selectedPerson?.id,
                dateRequired: primaryDate,
                timeOptional: optionalTime,
                deadlineEnabled: deadlineEnabled,
                repeatWeekdays: repeatWeekdays,
                scheduledDateKeys: dateKeys,
                isSnoozeEnabled: effectiveSnoozeEnabled,
                snoozeIntervalMinutes: snoozeInterval.rawValue
            )
            
            try await reminderRepository.save(newReminder)
            if effectiveSnoozeEnabled {
                try? await notificationScheduler.scheduleSnoozeLoop(for: newReminder, personName: selectedPerson?.name)
            } else {
                try? await notificationScheduler.scheduleNotifications(for: newReminder, personName: selectedPerson?.name)
            }
            return newReminder
        }
    }
    
    private func saveLocationReminder(trimmedTitle: String) async throws -> Reminder {
        guard let location = selectedLocation else {
            errorMessage = GeofenceScheduleError.missingLocationData.localizedDescription
            throw GeofenceScheduleError.missingLocationData
        }
        
        if geofenceRepeatType == .specificDays && geofenceWeekdays.isEmpty {
            let error = NSError(domain: "ReminderEditor", code: 400, userInfo: [NSLocalizedDescriptionKey: "Please choose at least one weekday for repeating."])
            errorMessage = error.localizedDescription
            throw error
        }
        
        if !wasOriginallyGeofence && !purchaseManager.isPro {
            let existingCount = await reminderRepository.countGeofencedReminders()
            if existingCount >= Constants.Monetization.freeGeofenceLimit {
                requestPaywall()
                throw ReminderEditorSaveError.paywallRequired
            }
        }
        
        let activeCount = await geofenceScheduler.activeGeofenceCount(excluding: reminderId)
        if activeCount >= Constants.Geofence.maxRegionsLimit {
            let limitError = GeofenceScheduleError.regionLimitReached(limit: Constants.Geofence.maxRegionsLimit)
            errorMessage = limitError.localizedDescription
            throw limitError
        }
        
        var authState = geofenceScheduler.authorizationState()
        if authState == .notDetermined {
            _ = await geofenceScheduler.requestAuthorization()
            authState = geofenceScheduler.authorizationState()
        }
        
        guard authState == .authorizedAlways else {
            showingAlwaysPermissionOnboarding = true
            throw ReminderEditorSaveError.alwaysPermissionRequired
        }
        
        let weekdaysToPersist = (geofenceRepeatType == .specificDays) ? geofenceWeekdays : []
        let savedReminder: Reminder
        
        if let id = reminderId {
            guard let reminder = try await reminderRepository.fetch(by: id) else {
                let error = NSError(domain: "ReminderEditor", code: 404, userInfo: [NSLocalizedDescriptionKey: "Reminder to update was not found."])
                errorMessage = error.localizedDescription
                throw error
            }
            
            let baseDate = wasOriginallyGeofence ? reminder.dateRequired : Calendar.current.startOfDay(for: Date())
            reminder.title = trimmedTitle
            reminder.personID = selectedPerson?.id
            reminder.dateRequired = baseDate
            reminder.scheduledDateKeys = [Reminder.dateFormatter.string(from: baseDate)]
            reminder.timeOptional = nil
            reminder.deadlineEnabled = false
            reminder.repeatWeekdays = weekdaysToPersist
            reminder.locationName = location.name
            reminder.locationLatitude = location.latitude
            reminder.locationLongitude = location.longitude
            reminder.locationRadius = locationRadius
            reminder.locationTriggerType = locationTriggerEvent.rawValue
            reminder.geofenceRepeatType = geofenceRepeatType.rawValue
            reminder.isSnoozeEnabled = false
            
            try await reminderRepository.update(reminder)
            savedReminder = reminder
        } else {
            let todayStart = Calendar.current.startOfDay(for: Date())
            let newReminder = Reminder(
                title: trimmedTitle,
                personID: selectedPerson?.id,
                dateRequired: todayStart,
                timeOptional: nil,
                deadlineEnabled: false,
                repeatWeekdays: weekdaysToPersist,
                scheduledDateKeys: [Reminder.dateFormatter.string(from: todayStart)],
                locationName: location.name,
                locationLatitude: location.latitude,
                locationLongitude: location.longitude,
                locationRadius: locationRadius,
                locationTriggerType: locationTriggerEvent.rawValue,
                geofenceRepeatType: geofenceRepeatType.rawValue
            )
            
            try await reminderRepository.save(newReminder)
            savedReminder = newReminder
        }
        
        await notificationScheduler.cancelNotifications(for: savedReminder.id)
        if savedReminder.isGeofenceActive() {
            do {
                try await geofenceScheduler.scheduleGeofence(for: savedReminder, personName: selectedPerson?.name)
            } catch {
                errorMessage = error.localizedDescription
                throw error
            }
        } else {
            await geofenceScheduler.removeGeofence(for: savedReminder.id)
        }
        
        return savedReminder
    }
    
    public func delete() async throws {
        guard let id = reminderId else { return }
        await notificationScheduler.cancelNotifications(for: id)
        await geofenceScheduler.removeGeofence(for: id)
        guard let reminder = try await reminderRepository.fetch(by: id) else { return }
        if let fileName = reminder.photoFileName {
            try? await photoStorage.deletePhoto(fileName: fileName)
        }
        try await reminderRepository.delete(reminder)
    }
}
