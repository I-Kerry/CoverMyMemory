//
//  HomeViewModel.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 01.11.2026.
//

import UIKit
import Combine
import os

public enum ReminderFilter: String, CaseIterable {
    case all = "All"
    case completed = "Completed"
    case notCompleted = "Not completed"
}

public enum ReminderSort: String, CaseIterable {
    case byTime = "By time"
    case completedFirst = "Completed first"
    case notCompletedFirst = "Not completed first"
}

@MainActor
public final class HomeViewModel: ObservableObject {
    
    private let reminderRepository: ReminderRepository
    private let personRepository: PersonRepository
    private let photoStorage: PhotoStorage
    private let notificationScheduler: NotificationScheduler
    private let geofenceScheduler: GeofenceScheduling
    private let purchaseManager: any PurchaseManaging
    private let observationTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    private let snoozeWakeTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    private var notificationCancellables = Set<AnyCancellable>()
    
    private let navDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        return formatter
    }()
    
    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
    
    @Published public private(set) var selectedDate: Date
    @Published public private(set) var displayedItems: [ReminderItem] = []
    @Published public private(set) var formattedDateString: String = ""
    @Published public private(set) var headerTitle: String = "Today"
    @Published public private(set) var statusText: String = "0 completed"
    @Published public private(set) var totalCount: Int = 0
    @Published public private(set) var completedCount: Int = 0
    @Published public private(set) var isPro = false
    
    @Published public var currentFilter: ReminderFilter = .all {
        didSet { applyFilterAndSort() }
    }
    
    @Published public var currentSort: ReminderSort = .byTime {
        didSet { applyFilterAndSort() }
    }
    
    private var rawReminders: [Reminder] = []
    private var peopleCache: [UUID: Person] = [:]
    
    public init(
        reminderRepository: ReminderRepository? = nil,
        personRepository: PersonRepository? = nil,
        photoStorage: PhotoStorage? = nil,
        notificationScheduler: NotificationScheduler? = nil,
        geofenceScheduler: GeofenceScheduling? = nil,
        purchaseManager: (any PurchaseManaging)? = nil,
        initialDate: Date = Date()
    ) {
        let storage = photoStorage ?? FilePhotoStorage()
        self.photoStorage = storage
        
        self.reminderRepository = reminderRepository ?? SwiftDataReminderRepository()
        self.personRepository = personRepository ?? SwiftDataPersonRepository()
        self.notificationScheduler = notificationScheduler ?? UserNotificationsScheduler()
        self.geofenceScheduler = geofenceScheduler ?? CoreLocationGeofenceScheduler()
        
        let resolvedPurchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
        self.purchaseManager = resolvedPurchaseManager
        self.isPro = resolvedPurchaseManager.isPro
        
        self.selectedDate = initialDate
        updateFormattedDateString()
    }
    
    deinit {
        observationTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        snoozeWakeTaskLock.withLock { task in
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
    
    private func observeNotificationCompletions() {
        let center = NotificationCenter.default
        center.publisher(for: Notification.Name(Constants.Snooze.reminderDidCompleteNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.loadData()
                }
            }
            .store(in: &notificationCancellables)
        
        center.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.loadData()
                }
            }
            .store(in: &notificationCancellables)
    }
    
    public func loadData() async {
        do {
            let people = try await personRepository.fetchAll()
            self.peopleCache = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0) })
            
            self.rawReminders = try await reminderRepository.fetchReminders(for: selectedDate)
            updateFormattedDateString()
            applyFilterAndSort()
        } catch {
            assertionFailure("\(error)")
        }
    }
    
    public func selectPreviousDay() {
        if let prev = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) {
            selectedDate = prev
            updateFormattedDateString()
            Task { await loadData() }
        }
    }
    
    public func selectNextDay() {
        if let next = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate) {
            selectedDate = next
            updateFormattedDateString()
            Task { await loadData() }
        }
    }
    
    public func selectDate(_ date: Date) {
        selectedDate = date
        updateFormattedDateString()
        Task { await loadData() }
    }
    
    public var canCompleteOnSelectedDate: Bool {
        let calendar = Calendar.current
        let selectedStart = calendar.startOfDay(for: selectedDate)
        let todayStart = calendar.startOfDay(for: Date())
        return selectedStart <= todayStart
    }
    
    public func toggleCompletion(for reminderId: UUID) async {
        guard let reminder = rawReminders.first(where: { $0.id == reminderId }) else { return }
        
        guard canCompleteOnSelectedDate else {
            return
        }
        
        let isNowCompleted = reminder.toggleCompletion(on: selectedDate)
        if !isNowCompleted {
            if reminder.completedDates.isEmpty, let fileName = reminder.photoFileName {
                try? await photoStorage.deletePhoto(fileName: fileName)
                reminder.photoFileName = nil
                reminder.photoThumbData = nil
            }
        }
        
        try? await reminderRepository.update(reminder)
        
        let personName = reminder.personID.flatMap { peopleCache[$0]?.name }
        
        if reminder.isLocationReminder {
            await notificationScheduler.cancelNotifications(for: reminder.id)
            if reminder.isGeofenceActive() && geofenceScheduler.authorizationState() == .authorizedAlways {
                try? await geofenceScheduler.scheduleGeofence(for: reminder, personName: personName)
            } else {
                await geofenceScheduler.removeGeofence(for: reminder.id)
            }
        } else if reminder.isSingleOccurrence && isNowCompleted {
            await notificationScheduler.cancelNotifications(for: reminder.id)
        } else {
            try? await notificationScheduler.scheduleNotifications(for: reminder, personName: personName)
        }
        
        applyFilterAndSort()
    }
    
    public func renameReminder(id: UUID, newTitle: String) async {
        guard let reminder = rawReminders.first(where: { $0.id == id }) else { return }
        reminder.title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        try? await reminderRepository.update(reminder)
        let personName = reminder.personID.flatMap { peopleCache[$0]?.name }
        
        if reminder.isLocationReminder {
            if reminder.isGeofenceActive() && geofenceScheduler.authorizationState() == .authorizedAlways {
                try? await geofenceScheduler.scheduleGeofence(for: reminder, personName: personName)
            }
        } else {
            try? await notificationScheduler.scheduleNotifications(for: reminder, personName: personName)
        }
        applyFilterAndSort()
    }
    
    public func deleteReminder(id: UUID) async {
        guard let reminder = rawReminders.first(where: { $0.id == id }) else { return }
        await notificationScheduler.cancelNotifications(for: id)
        await geofenceScheduler.removeGeofence(for: id)
        if let fileName = reminder.photoFileName {
            try? await photoStorage.deletePhoto(fileName: fileName)
        }
        try? await reminderRepository.delete(reminder)
        rawReminders.removeAll(where: { $0.id == id })
        applyFilterAndSort()
    }
    
    private func updateFormattedDateString() {
        formattedDateString = navDateFormatter.string(from: selectedDate)
        
        let calendar = Calendar.current
        if calendar.isDateInToday(selectedDate) {
            headerTitle = "Today"
        } else if calendar.isDateInYesterday(selectedDate) {
            headerTitle = "Yesterday"
        } else if calendar.isDateInTomorrow(selectedDate) {
            headerTitle = "Tomorrow"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMMM d"
            headerTitle = formatter.string(from: selectedDate)
        }
    }
    
    private func applyFilterAndSort() {
        let canComplete = canCompleteOnSelectedDate
        
        self.totalCount = rawReminders.count
        self.completedCount = rawReminders.filter { $0.isCompleted(on: selectedDate) }.count
        self.statusText = totalCount > 0 ? "\(completedCount) of \(totalCount) completed" : "0 completed"
        
        let filtered: [Reminder]
        switch currentFilter {
        case .all:
            filtered = rawReminders
        case .completed:
            filtered = rawReminders.filter { $0.isCompleted(on: selectedDate) }
        case .notCompleted:
            filtered = rawReminders.filter { !$0.isCompleted(on: selectedDate) }
        }
        
        let sorted = filtered.sorted { [selectedDate] (lhs, rhs) -> Bool in
            switch currentSort {
            case .byTime:
                return compareByTime(lhs, rhs)
                
            case .completedFirst:
                let lhsCompleted = lhs.isCompleted(on: selectedDate)
                let rhsCompleted = rhs.isCompleted(on: selectedDate)
                if lhsCompleted != rhsCompleted {
                    return lhsCompleted && !rhsCompleted
                }
                return compareByTime(lhs, rhs)
                
            case .notCompletedFirst:
                let lhsCompleted = lhs.isCompleted(on: selectedDate)
                let rhsCompleted = rhs.isCompleted(on: selectedDate)
                if lhsCompleted != rhsCompleted {
                    return !lhsCompleted && rhsCompleted
                }
                return compareByTime(lhs, rhs)
            }
        }
        
        self.displayedItems = sorted.map { reminder in
            let person = reminder.personID.flatMap { peopleCache[$0] }
            let timeStr = reminder.timeOptional.map { timeFormatter.string(from: $0) }
            let isLocation = reminder.isLocationReminder
            let locationBadge = isLocation ? (reminder.locationName ?? "Location") : nil
            
            let deadlineStr: String?
            if isLocation {
                let radiusMeters = Int(reminder.locationRadius ?? Constants.Geofence.defaultRadius)
                let baseSummary = "\(reminder.resolvedLocationEvent.shortBadgeTitle) • \(radiusMeters) m"
                switch reminder.resolvedGeofenceRepeatType {
                case .never:
                    deadlineStr = baseSummary
                case .always:
                    deadlineStr = "\(baseSummary) • Every time"
                case .specificDays:
                    deadlineStr = reminder.repeatWeekdays.isEmpty ? baseSummary : "\(baseSummary) • Repeating"
                }
            } else {
                deadlineStr = reminder.deadlineEnabled && reminder.timeOptional != nil
                ? "Deadline \(timeStr ?? "")"
                : nil
            }
            
            let itemCompleted = reminder.isCompleted(on: selectedDate)
            let snoozeActive = reminder.isSnoozeLoopActive(on: selectedDate)
            
            return ReminderItem(
                id: reminder.id,
                title: reminder.title,
                personName: person?.name,
                personThumbData: person?.photoThumbData,
                timeFormatted: timeStr,
                isCompleted: itemCompleted,
                canBeCompleted: canComplete,
                deadlineText: deadlineStr,
                photoThumbData: reminder.photoThumbData,
                hasPhoto: reminder.photoThumbData != nil,
                rawDate: reminder.dateRequired,
                rawTime: reminder.timeOptional,
                isLocationReminder: isLocation,
                locationBadgeText: locationBadge,
                isSnoozeActive: snoozeActive
            )
        }
        
        scheduleNextSnoozeDeadlineRefresh()
    }
    
    private func scheduleNextSnoozeDeadlineRefresh() {
        snoozeWakeTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        
        let now = Date()
        let calendar = Calendar.current
        guard calendar.isDate(selectedDate, inSameDayAs: now) else { return }
        
        let nextDeadline = rawReminders
            .filter { $0.isSnoozeEnabled && !$0.isLocationReminder && !$0.isCompleted(on: selectedDate) }
            .compactMap { $0.dueDate(on: selectedDate, calendar: calendar) }
            .filter { $0 > now }
            .min()
        
        guard let nextDeadline else { return }
        let delaySeconds = max(0.5, nextDeadline.timeIntervalSince(now) + 0.5)
        
        let wakeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard let self, !Task.isCancelled else { return }
            self.applyFilterAndSort()
        }
        snoozeWakeTaskLock.withLock { $0 = wakeTask }
    }
    
    private func compareByTime(_ lhs: Reminder, _ rhs: Reminder) -> Bool {
        switch (lhs.timeOptional, rhs.timeOptional) {
        case let (lhsTime?, rhsTime?):
            let calendar = Calendar.current
            let lhsMinutes = calendar.component(.hour, from: lhsTime) * 60 + calendar.component(.minute, from: lhsTime)
            let rhsMinutes = calendar.component(.hour, from: rhsTime) * 60 + calendar.component(.minute, from: rhsTime)
            if lhsMinutes != rhsMinutes {
                return lhsMinutes < rhsMinutes
            }
            return lhs.createdAt < rhs.createdAt
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            return lhs.createdAt < rhs.createdAt
        }
    }
}
