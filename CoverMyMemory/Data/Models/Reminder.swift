//
//  Reminder.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 01.11.2026.
//

import Foundation
import SwiftData

public nonisolated enum ReminderTriggerMode: String, CaseIterable, Sendable, Identifiable {
    case time = "time"
    case location = "location"
    
    public var id: String { rawValue }
    
    public var displayTitle: String {
        switch self {
        case .time: return "Time"
        case .location: return "Location"
        }
    }
}

public nonisolated enum LocationTriggerEvent: String, CaseIterable, Sendable, Identifiable {
    case arrive = "arrive"
    case depart = "depart"
    
    public var id: String { rawValue }
    
    public var displayTitle: String {
        switch self {
        case .arrive: return "When I arrive"
        case .depart: return "When I leave"
        }
    }
    
    public var shortBadgeTitle: String {
        switch self {
        case .arrive: return "On arrival"
        case .depart: return "On departure"
        }
    }
}

public nonisolated enum GeofenceRepeatType: String, CaseIterable, Sendable, Identifiable {
    case never = "never"
    case always = "always"
    case specificDays = "specificDays"
    
    public var id: String { rawValue }
    
    public var displayTitle: String {
        switch self {
        case .never: return "Never"
        case .always: return "Every time"
        case .specificDays: return "On specific days"
        }
    }
}

public nonisolated enum SnoozeIntervalOption: Int, CaseIterable, Sendable, Identifiable {
    case five = 5	
    case ten = 10
    case fifteen = 15
    case thirty = 30
    case sixty = 60
    
    public var id: Int { rawValue }
    
    public var shortTitle: String {
        "\(rawValue)m"
    }
}

@Model
public final class Reminder {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var personID: UUID?
    public var dateRequired: Date
    public var timeOptional: Date?
    public var deadlineEnabled = true
    public var repeatWeekdays: [Int] = []
    public var scheduledDateKeys: [String] = []
    public var isCompleted = false
    public var completedDates: [String] = []
    public var createdAt: Date = Date()
    public var completedAt: Date? = nil
    public var photoFileName: String? = nil
    @Attribute(.externalStorage) public var photoThumbData: Data? = nil
    public var locationName: String? = nil
    public var locationLatitude: Double? = nil
    public var locationLongitude: Double? = nil
    public var locationRadius: Double? = 100
    public var locationTriggerType: String? = nil
    public var geofenceRepeatType: String = "never"
    public var isSnoozeEnabled = false
    public var snoozeIntervalMinutes: Int = 10
    
    public init(
        id: UUID = UUID(),
        title: String,
        personID: UUID? = nil,
        dateRequired: Date,
        timeOptional: Date? = nil,
        deadlineEnabled: Bool = true,
        repeatWeekdays: [Int] = [],
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completedDates: [String] = [],
        completedAt: Date? = nil,
        photoFileName: String? = nil,
        photoThumbData: Data? = nil,
        scheduledDateKeys: [String] = [],
        locationName: String? = nil,
        locationLatitude: Double? = nil,
        locationLongitude: Double? = nil,
        locationRadius: Double? = 100,
        locationTriggerType: String? = nil,
        geofenceRepeatType: String = "never",
        isSnoozeEnabled: Bool = false,
        snoozeIntervalMinutes: Int = Constants.Snooze.defaultIntervalMinutes
    ) {
        self.id = id
        self.title = title
        self.personID = personID
        self.dateRequired = dateRequired
        self.timeOptional = timeOptional
        self.deadlineEnabled = deadlineEnabled
        self.repeatWeekdays = repeatWeekdays
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedDates = completedDates
        self.completedAt = completedAt
        self.photoFileName = photoFileName
        self.photoThumbData = photoThumbData
        self.locationName = locationName
        self.locationLatitude = locationLatitude
        self.locationLongitude = locationLongitude
        self.locationRadius = locationRadius
        self.locationTriggerType = locationTriggerType
        self.geofenceRepeatType = geofenceRepeatType
        self.isSnoozeEnabled = isSnoozeEnabled
        self.snoozeIntervalMinutes = snoozeIntervalMinutes
        
        if scheduledDateKeys.isEmpty {
            self.scheduledDateKeys = [Reminder.dateFormatter.string(from: dateRequired)]
        } else {
            self.scheduledDateKeys = Array(Set(scheduledDateKeys)).sorted()
        }
        
        if isCompleted {
            let key = Reminder.dateFormatter.string(from: completedAt ?? dateRequired)
            if !self.completedDates.contains(key) {
                self.completedDates.append(key)
            }
        }
    }
    
    public static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        return formatter
    }()
    
    public func isCompleted(on date: Date) -> Bool {
        let key = Reminder.dateFormatter.string(from: date)
        if completedDates.contains(key) {
            return true
        }
        if completedDates.isEmpty && isCompleted && repeatWeekdays.isEmpty && geofenceRepeatType == GeofenceRepeatType.never.rawValue, let completedAt = completedAt {
            return Calendar.current.isDate(completedAt, inSameDayAs: date)
        }
        return false
    }
    
    @discardableResult
    public func toggleCompletion(on date: Date, now: Date = Date()) -> Bool {
        let calendar = Calendar.current
        let dateStart = calendar.startOfDay(for: date)
        let todayStart = calendar.startOfDay(for: now)
        
        guard dateStart <= todayStart else {
            return false
        }
        
        let key = Reminder.dateFormatter.string(from: date)
        if let index = completedDates.firstIndex(of: key) {
            completedDates.remove(at: index)
            isCompleted = !completedDates.isEmpty
            if completedDates.isEmpty {
                completedAt = nil
            }
            return false
        } else {
            completedDates.append(key)
            isCompleted = true
            completedAt = now
            return true
        }
    }
    
    public func resolvedScheduledDates(calendar: Calendar = .current) -> [Date] {
        if scheduledDateKeys.isEmpty {
            return [calendar.startOfDay(for: dateRequired)]
        }
        let parsed = scheduledDateKeys.compactMap { key -> Date? in
            guard let parsedDate = Reminder.dateFormatter.date(from: key) else { return nil }
            return calendar.startOfDay(for: parsedDate)
        }
        if parsed.isEmpty {
            return [calendar.startOfDay(for: dateRequired)]
        }
        return Array(Set(parsed)).sorted()
    }
    
    public func isScheduled(on date: Date, calendar: Calendar = .current) -> Bool {
        let dateKey = Reminder.dateFormatter.string(from: date)
        if completedDates.contains(dateKey) {
            return true
        }
        
        if isLocationReminder {
            return isLocationScheduled(on: date, calendar: calendar)
        }
        
        let targetDay = calendar.startOfDay(for: date)
        let explicitDays = resolvedScheduledDates(calendar: calendar)
        let matchesExplicitDate = explicitDays.contains { calendar.isDate($0, inSameDayAs: targetDay) }
        
        if repeatWeekdays.isEmpty {
            return matchesExplicitDate
        } else {
            let earliestStartDay = explicitDays.first ?? calendar.startOfDay(for: dateRequired)
            let weekday = calendar.component(.weekday, from: targetDay)
            let repeatsOnWeekday = repeatWeekdays.contains(weekday)
            return matchesExplicitDate || (targetDay >= earliestStartDay && repeatsOnWeekday)
        }
    }
    
    public var isSingleOccurrence: Bool {
        !isLocationReminder && repeatWeekdays.isEmpty && resolvedScheduledDates().count <= 1
    }
    
    public var formattedScheduleSummary: String {
        if isLocationReminder {
            return locationName ?? "Location reminder"
        }
        
        let dates = resolvedScheduledDates()
        if dates.count > 1, let first = dates.first {
            return "\(first.formatted(date: .abbreviated, time: .omitted)) (+\(dates.count - 1))"
        }
        return (dates.first ?? dateRequired).formatted(date: .abbreviated, time: .omitted)
    }
    
    // MARK: - Location / Geofence Helpers
    public var isLocationReminder: Bool {
        locationLatitude != nil && locationLongitude != nil && locationTriggerType != nil
    }
    
    public var resolvedGeofenceRepeatType: GeofenceRepeatType {
        GeofenceRepeatType(rawValue: geofenceRepeatType) ?? .never
    }
    
    public var resolvedLocationEvent: LocationTriggerEvent {
        locationTriggerType.flatMap(LocationTriggerEvent.init(rawValue:)) ?? .arrive
    }
    
    private func isLocationScheduled(on date: Date, calendar: Calendar) -> Bool {
        let targetDay = calendar.startOfDay(for: date)
        let todayStart = calendar.startOfDay(for: Date())
        
        switch resolvedGeofenceRepeatType {
        case .never:
            return calendar.isDate(targetDay, inSameDayAs: todayStart) && !isCompleted
        case .always:
            return targetDay >= todayStart
        case .specificDays:
            guard targetDay >= todayStart else { return false }
            let weekday = calendar.component(.weekday, from: targetDay)
            return repeatWeekdays.contains(weekday)
        }
    }
    
    public func isActiveGeofencedReminder(on date: Date = Date()) -> Bool {
        guard locationLatitude != nil, locationLongitude != nil else { return false }
        switch resolvedGeofenceRepeatType {
        case .never:
            return !isCompleted
        case .always, .specificDays:
            return true
        }
    }
    
    public func isGeofenceActive(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isLocationReminder else { return false }
        
        switch resolvedGeofenceRepeatType {
        case .never:
            return !isCompleted && !isCompleted(on: date)
        case .always:
            return !isCompleted(on: date)
        case .specificDays:
            let weekday = calendar.component(.weekday, from: date)
            return repeatWeekdays.contains(weekday) && !isCompleted(on: date)
        }
    }
    
    // MARK: - Snooze Loop Helpers
    public var resolvedSnoozeInterval: SnoozeIntervalOption {
        SnoozeIntervalOption(rawValue: snoozeIntervalMinutes) ?? .ten
    }
    
    public var resolvedSnoozeIntervalSeconds: TimeInterval {
        TimeInterval(resolvedSnoozeInterval.rawValue * 60)
    }
    
    public func dueDate(on day: Date, calendar: Calendar = .current) -> Date? {
        guard !isLocationReminder, let customTime = timeOptional else { return nil }
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = calendar.component(.hour, from: customTime)
        components.minute = calendar.component(.minute, from: customTime)
        components.second = 0
        return calendar.date(from: components)
    }
    
    public func isSnoozeLoopActive(on selectedDate: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isLocationReminder,
              isSnoozeEnabled,
              !isCompleted(on: selectedDate),
              calendar.isDate(selectedDate, inSameDayAs: now),
              let deadline = dueDate(on: selectedDate, calendar: calendar) else {
            return false
        }
        return now >= deadline
    }
}
