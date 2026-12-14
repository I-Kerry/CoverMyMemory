//
//  UserNotificationScheduler.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 08.11.2026.
//

import Foundation

import Foundation
import UserNotifications

@MainActor
public final class UserNotificationsScheduler: NotificationScheduler {
    
    private enum ScheduleConfig {
        static let defaultPrimaryHour = 12
        static let defaultPrimaryMinute = 0
        static let endOfDayWarningHour = 23
        static let endOfDayWarningMinute = 0
        static let maxLookaheadDays = 30
        static let maxOccurrencesToSchedule = 3
        static let maxExplicitDatesToSchedule = 20
    }
    
    private enum NotificationKind {
        case preDeadlineWarning
        case endOfDayWarning
        case primary
    }
    
    private let center: UNUserNotificationCenter
    private let preferencesStorage: UserPreferencesStorage
    
    public init(
        center: UNUserNotificationCenter = .current(),
        preferencesStorage: UserPreferencesStorage? = nil
    ) {
        self.center = center
        self.preferencesStorage = preferencesStorage ?? UserDefaultsPreferencesStorage()
    }
    
    public func registerNotificationCategories() {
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
        center.setNotificationCategories([category])
    }
    
    public func requestAuthorization() async throws -> Bool {
        registerNotificationCategories()
        return try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
    
    public func pendingNotificationCount(excluding reminderId: UUID?) async -> Int {
        let requests = await center.pendingNotificationRequests()
        guard let reminderId else { return requests.count }
        let prefix = reminderId.uuidString
        return requests.filter { !matchesReminderIdentifier($0.identifier, idPrefix: prefix) }.count
    }
    
    public func scheduleNotifications(for reminder: Reminder, personName: String?) async throws {
        
        if reminder.isSnoozeEnabled && reminder.timeOptional != nil && !reminder.isLocationReminder {
            try await scheduleSnoozeLoop(for: reminder, personName: personName)
            return
        }
        
        await cancelNotifications(for: reminder.id)
        
        guard !reminder.isLocationReminder else { return }
        guard preferencesStorage.notificationsEnabled else { return }
        
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }
        
        registerNotificationCategories()
        
        let calendar = Calendar.current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        let scheduleComponents = resolvePrimaryHourMinute(for: reminder, calendar: calendar)
        
        let targetDays = upcomingUncompletedDays(
            for: reminder,
            calendar: calendar,
            todayStart: todayStart,
            now: now,
            primaryHour: scheduleComponents.hour,
            primaryMinute: scheduleComponents.minute
        )
        
        var remainingBudget = await remainingPendingBudget(excluding: reminder.id)
        
        for day in targetDays {
            guard remainingBudget > 0 else { break }
            let added = try await scheduleDayWarningsAndPrimary(
                for: reminder,
                on: day,
                personName: personName,
                hasCustomTime: scheduleComponents.hasCustomTime,
                primaryHour: scheduleComponents.hour,
                primaryMinute: scheduleComponents.minute,
                calendar: calendar,
                now: now,
                useTimeSensitivePrimary: false,
                budget: remainingBudget
            )
            remainingBudget -= added
        }
        
//        let hasCustomTime: Bool
//        let primaryHour: Int
//        let primaryMinute: Int
//        
//        if let customTime = reminder.timeOptional {
//            hasCustomTime = true
//            primaryHour = calendar.component(.hour, from: customTime)
//            primaryMinute = calendar.component(.minute, from: customTime)
//        } else {
//            hasCustomTime = false
//            primaryHour = ScheduleConfig.defaultPrimaryHour
//            primaryMinute = ScheduleConfig.defaultPrimaryMinute
//        }
//        
//        let targetDays = upcomingUncompletedDays(
//            for: reminder,
//            calendar: calendar,
//            todayStart: todayStart,
//            now: now,
//            primaryHour: primaryHour,
//            primaryMinute: primaryMinute
//        )
//        
//        for day in targetDays {
//            let dateKey = Reminder.dateFormatter.string(from: day)
//            
//            var primaryComponents = calendar.dateComponents([.year, .month, .day], from: day)
//            primaryComponents.hour = primaryHour
//            primaryComponents.minute = primaryMinute
//            
//            if let primaryFireDate = calendar.date(from: primaryComponents), primaryFireDate > now {
//                let primaryContent = makeNotificationContent(
//                    for: reminder,
//                    personName: personName,
//                    isEndOfDayWarning: false
//                )
//                let primaryTrigger = UNCalendarNotificationTrigger(dateMatching: primaryComponents, repeats: false)
//                let primaryRequest = UNNotificationRequest(
//                    identifier: "\(reminder.id.uuidString)-\(dateKey)-primary",
//                    content: primaryContent,
//                    trigger: primaryTrigger
//                )
//                try await center.add(primaryRequest)
//            }
//            
//            let isAlreadyAt2300 = hasCustomTime
//            && primaryHour == ScheduleConfig.endOfDayWarningHour
//            && primaryMinute == ScheduleConfig.endOfDayWarningMinute
//            if !isAlreadyAt2300 {
//                var eodComponents = calendar.dateComponents([.year, .month, .day], from: day)
//                eodComponents.hour = ScheduleConfig.endOfDayWarningHour
//                eodComponents.minute = ScheduleConfig.endOfDayWarningMinute
//                
//                if let eodFireDate = calendar.date(from: eodComponents), eodFireDate > now {
//                    let eodContent = makeNotificationContent(
//                        for: reminder,
//                        personName: personName,
//                        isEndOfDayWarning: true
//                    )
//                    let eodTrigger = UNCalendarNotificationTrigger(dateMatching: eodComponents, repeats: false)
//                    let eodRequest = UNNotificationRequest(
//                        identifier: "\(reminder.id.uuidString)-\(dateKey)-eod",
//                        content: eodContent,
//                        trigger: eodTrigger
//                    )
//                    try await center.add(eodRequest)
//                }
//            }
//        }
    }
    
    public func scheduleSnoozeLoop(for reminder: Reminder, personName: String?) async throws {
        await cancelNotifications(for: reminder.id)
        
        guard !reminder.isLocationReminder,
              reminder.isSnoozeEnabled,
              reminder.timeOptional != nil else {
            return
        }
        
        guard preferencesStorage.notificationsEnabled else { return }
        
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }
        
        registerNotificationCategories()
        
        let calendar = Calendar.current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        let scheduleComponents = resolvePrimaryHourMinute(for: reminder, calendar: calendar)
        
        var remainingBudget = await remainingPendingBudget(excluding: reminder.id)
        guard remainingBudget > 0 else { return }
        
        var didArmOverdueRescue = false
        let isTodayEligible = reminder.isScheduled(on: todayStart, calendar: calendar) && !reminder.isCompleted(on: todayStart)
        if isTodayEligible,
           let todayDeadline = reminder.dueDate(on: todayStart, calendar: calendar),
           todayDeadline <= now {
            let snoozeContent = makeSnoozeLoopContent(for: reminder, personName: personName)
            let intervalSeconds = reminder.resolvedSnoozeIntervalSeconds
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: intervalSeconds, repeats: true)
            let request = UNNotificationRequest(
                identifier: "\(reminder.id.uuidString)-\(Constants.Snooze.identifierPrefix)loop",
                content: snoozeContent,
                trigger: trigger
            )
            try await center.add(request)
            remainingBudget -= 1
            didArmOverdueRescue = true
        }
        
        let upcomingDays = upcomingUncompletedDays(
            for: reminder,
            calendar: calendar,
            todayStart: todayStart,
            now: now,
            primaryHour: scheduleComponents.hour,
            primaryMinute: scheduleComponents.minute
        )
        
        var didScheduleFutureSnoozeSlots = didArmOverdueRescue
        for day in upcomingDays {
            guard remainingBudget > 0 else { break }
            
            let addedBase = try await scheduleDayWarningsAndPrimary(
                for: reminder,
                on: day,
                personName: personName,
                hasCustomTime: scheduleComponents.hasCustomTime,
                primaryHour: scheduleComponents.hour,
                primaryMinute: scheduleComponents.minute,
                calendar: calendar,
                now: now,
                useTimeSensitivePrimary: true,
                budget: remainingBudget
            )
            remainingBudget -= addedBase
            
            
            if !didScheduleFutureSnoozeSlots,
               remainingBudget > 0,
               let futureDeadline = reminder.dueDate(on: day, calendar: calendar),
               futureDeadline > now {
                didScheduleFutureSnoozeSlots = true
                let intervalSeconds = reminder.resolvedSnoozeIntervalSeconds
                let dateKey = Reminder.dateFormatter.string(from: day)
                let slotsToCreate = min(Constants.Snooze.futureSlotCount, remainingBudget)
                
                for slotIndex in 1...slotsToCreate {
                    let fireDate = futureDeadline.addingTimeInterval(Double(slotIndex) * intervalSeconds)
                    let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
                    let content = makeSnoozeLoopContent(for: reminder, personName: personName)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                    let request = UNNotificationRequest(
                        identifier: "\(reminder.id.uuidString)-\(dateKey)-\(Constants.Snooze.identifierPrefix)\(slotIndex)",
                        content: content,
                        trigger: trigger
                    )
                    try await center.add(request)
                    remainingBudget -= 1
                }
            }
        }
    }
    
    // MARK: - Helpers
    private func resolvePrimaryHourMinute(for reminder: Reminder, calendar: Calendar) -> (hasCustomTime: Bool, hour: Int, minute: Int) {
        if let customTime = reminder.timeOptional {
            return (
                true,
                calendar.component(.hour, from: customTime),
                calendar.component(.minute, from: customTime)
            )
        }
        return (false, ScheduleConfig.defaultPrimaryHour, ScheduleConfig.defaultPrimaryMinute)
    }
    
    private func remainingPendingBudget(excluding reminderId: UUID) async -> Int {
        let existingOthers = await pendingNotificationCount(excluding: reminderId)
        return max(0, Constants.Snooze.maxSystemPendingLimit - existingOthers)
    }
    
    private func scheduleDayWarningsAndPrimary(
        for reminder: Reminder,
        on day: Date,
        personName: String?,
        hasCustomTime: Bool,
        primaryHour: Int,
        primaryMinute: Int,
        calendar: Calendar,
        now: Date,
        useTimeSensitivePrimary: Bool,
        budget: Int
    ) async throws -> Int {
        var addedCount = 0
        let dateKey = Reminder.dateFormatter.string(from: day)
        
        var primaryComponents = calendar.dateComponents([.year, .month, .day], from: day)
        primaryComponents.hour = primaryHour
        primaryComponents.minute = primaryMinute
        
        guard let primaryFireDate = calendar.date(from: primaryComponents) else { return 0 }
        
        if primaryFireDate > now && addedCount < budget {
            let primaryContent = makeNotificationContent(
                for: reminder,
                personName: personName,
                kind: .primary,
                timeSensitive: useTimeSensitivePrimary
            )
            let primaryTrigger = UNCalendarNotificationTrigger(dateMatching: primaryComponents, repeats: false)
            let primaryRequest = UNNotificationRequest(
                identifier: "\(reminder.id.uuidString)-\(dateKey)-primary",
                content: primaryContent,
                trigger: primaryTrigger
            )
            try await center.add(primaryRequest)
            addedCount += 1
        }
        
        if hasCustomTime {
            if reminder.deadlineEnabled || reminder.isSnoozeEnabled {
                let preFireDate = primaryFireDate.addingTimeInterval(-Constants.Snooze.preDeadlineLeadSeconds)
                if preFireDate > now && addedCount < budget {
                    let preComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: preFireDate)
                    let preContent = makeNotificationContent(
                        for: reminder,
                        personName: personName,
                        kind: .preDeadlineWarning,
                        timeSensitive: false
                    )
                    let preTrigger = UNCalendarNotificationTrigger(dateMatching: preComponents, repeats: false)
                    let preRequest = UNNotificationRequest(
                        identifier: "\(reminder.id.uuidString)-\(dateKey)-pre",
                        content: preContent,
                        trigger: preTrigger
                    )
                    try await center.add(preRequest)
                    addedCount += 1
                }
            }
        } else {
            var eodComponents = calendar.dateComponents([.year, .month, .day], from: day)
            eodComponents.hour = ScheduleConfig.endOfDayWarningHour
            eodComponents.minute = ScheduleConfig.endOfDayWarningMinute
            if let eodFireDate = calendar.date(from: eodComponents), eodFireDate > now, addedCount < budget {
                let eodContent = makeNotificationContent(
                    for: reminder,
                    personName: personName,
                    kind: .endOfDayWarning,
                    timeSensitive: false
                )
                let eodTrigger = UNCalendarNotificationTrigger(dateMatching: eodComponents, repeats: false)
                let eodRequest = UNNotificationRequest(
                    identifier: "\(reminder.id.uuidString)-\(dateKey)-eod",
                    content: eodContent,
                    trigger: eodTrigger
                )
                try await center.add(eodRequest)
                addedCount += 1
            }
        }
        
        return addedCount
    }
    
    private func upcomingUncompletedDays(
        for reminder: Reminder,
        calendar: Calendar,
        todayStart: Date,
        now: Date,
        primaryHour: Int,
        primaryMinute: Int
    ) -> [Date] {
        let explicitDays = reminder.resolvedScheduledDates(calendar: calendar)
        
        if reminder.repeatWeekdays.isEmpty {
            let upcomingExplicit = explicitDays
                .filter { $0 >= todayStart && !reminder.isCompleted(on: $0) }
                .filter { candidateDay in
                    hasFutureNotificationSlot(
                        on: candidateDay,
                        calendar: calendar,
                        now: now,
                        primaryHour: primaryHour,
                        primaryMinute: primaryMinute
                    )
                }
            return Array(upcomingExplicit.prefix(ScheduleConfig.maxExplicitDatesToSchedule))
        }
        
        let earliestStartDay = explicitDays.first ?? calendar.startOfDay(for: reminder.dateRequired)
        var scheduledDays: [Date] = []
        
        for dayOffset in 0..<ScheduleConfig.maxLookaheadDays {
            guard let candidateDay = calendar.date(byAdding: .day, value: dayOffset, to: todayStart) else {
                continue
            }
            
            let weekday = calendar.component(.weekday, from: candidateDay)
            let isExplicitDate = explicitDays.contains { calendar.isDate($0, inSameDayAs: candidateDay) }
            let matchesSchedule = isExplicitDate || (candidateDay >= earliestStartDay && reminder.repeatWeekdays.contains(weekday))
            
            guard matchesSchedule else { continue }
            guard !reminder.isCompleted(on: candidateDay) else { continue }
            
            if hasFutureNotificationSlot(
                on: candidateDay,
                calendar: calendar,
                now: now,
                primaryHour: primaryHour,
                primaryMinute: primaryMinute
            ) {
                scheduledDays.append(candidateDay)
                if scheduledDays.count >= ScheduleConfig.maxOccurrencesToSchedule {
                    break
                }
            }
        }
        
        return scheduledDays
    }
    
    private func hasFutureNotificationSlot(
        on day: Date,
        calendar: Calendar,
        now: Date,
        primaryHour: Int,
        primaryMinute: Int
    ) -> Bool {
        var primaryComp = calendar.dateComponents([.year, .month, .day], from: day)
        primaryComp.hour = primaryHour
        primaryComp.minute = primaryMinute
        let primaryFuture = calendar.date(from: primaryComp).map { $0 > now } ?? false
        
        var eodComp = calendar.dateComponents([.year, .month, .day], from: day)
        eodComp.hour = ScheduleConfig.endOfDayWarningHour
        eodComp.minute = ScheduleConfig.endOfDayWarningMinute
        let eodFuture = calendar.date(from: eodComp).map { $0 > now } ?? false
        
        return primaryFuture || eodFuture
    }
    
    private func makeNotificationContent(
        for reminder: Reminder,
        personName: String?,
        kind: NotificationKind,
        timeSensitive: Bool
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.sound = .default
        content.categoryIdentifier = Constants.Snooze.categoryIdentifier
        content.interruptionLevel = timeSensitive ? .timeSensitive : .active
        
        switch kind {
        case .preDeadlineWarning:
            if let name = personName, !name.isEmpty {
                content.body = "1 hour left until \(name)'s reminder. Hurry up!"
            } else {
                content.body = "1 hour left until your deadline. Hurry up!"
            }
            content.userInfo = ["reminderId": reminder.id.uuidString, "type": "pre_deadline"]
        case .endOfDayWarning:
            if let name = personName, !name.isEmpty {
                content.body = "1 hour left today for \(name)'s task. Hurry up!"
            } else {
                content.body = "1 hour left to complete this reminder today. Hurry up!"
            }
            content.userInfo = ["reminderId": reminder.id.uuidString, "type": "eod_1h"]
        case .primary:
            if let name = personName, !name.isEmpty {
                content.body = "Reminder for \(name). Hurry up!"
            } else {
                content.body = "Time to complete your scheduled reminder. Hurry up!"
            }
            content.userInfo = ["reminderId": reminder.id.uuidString, "type": "primary"]
        }
        
        return content
    }
    
    private func makeSnoozeLoopContent(
        for reminder: Reminder,
        personName: String?
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.sound = .default
        content.categoryIdentifier = Constants.Snooze.categoryIdentifier
        content.interruptionLevel = .timeSensitive
        
        if let name = personName, !name.isEmpty {
            content.body = "Still pending for \(name). Tap Mark Done when you finished."
        } else {
            content.body = "Still pending. Tap Mark Done to stop reminders."
        }
        content.userInfo = [
            "reminderId": reminder.id.uuidString,
            "type": "snooze_loop",
            "intervalMinutes": reminder.resolvedSnoozeInterval.rawValue
        ]
        return content
    }
    
    private func matchesReminderIdentifier(_ identifier: String, idPrefix: String) -> Bool {
        identifier == idPrefix
        || identifier.hasPrefix("\(idPrefix)-")
        || identifier.hasPrefix("\(Constants.Snooze.identifierPrefix)\(idPrefix)")
    }
    
    public func cancelNotifications(for reminderId: UUID) async {
        let idPrefix = reminderId.uuidString
        let pending = await center.pendingNotificationRequests()
        let matchingIdentifiers = pending
            .map { $0.identifier }
            .filter { matchesReminderIdentifier($0, idPrefix: idPrefix) }
        
        if !matchingIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: matchingIdentifiers)
        }
        
        let delivered = await center.deliveredNotifications()
        let matchingDelivered = delivered
            .map { $0.request.identifier }
            .filter { matchesReminderIdentifier($0, idPrefix: idPrefix) }
        if !matchingDelivered.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: matchingDelivered)
        }
    }
    
    public func cancelAllNotifications() async {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
}
