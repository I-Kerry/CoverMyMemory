//
//  SnoozeLoopTests.swift
//  CoverMyMemoryTests
//
//  Created by Kirill Maidanovich on 17.12.2026.
//

import XCTest
import SwiftData
import UserNotifications
@testable import CoverMyMemory

// MARK: - Mocks

@MainActor
private final class InMemoryNotificationCenterClient: NotificationCenterClient {
    var pendingRequests: [UNNotificationRequest] = []
    var deliveredIDs: [String] = []
    var isAuthorized = true
    var registeredCategories: Set<UNNotificationCategory> = []
    
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        registeredCategories = categories
    }
    
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        isAuthorized
    }
    
    func isAuthorizedForNotifications() async -> Bool {
        isAuthorized
    }
    
    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        pendingRequests
    }
    
    func deliveredNotificationIdentifiers() async -> [String] {
        deliveredIDs
    }
    
    func add(_ request: UNNotificationRequest) async throws {
        pendingRequests.removeAll { $0.identifier == request.identifier }
        pendingRequests.append(request)
    }
    
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        let idSet = Set(identifiers)
        pendingRequests.removeAll { idSet.contains($0.identifier) }
    }
    
    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        let idSet = Set(identifiers)
        deliveredIDs.removeAll { idSet.contains($0) }
    }
    
    func removeAllPendingNotificationRequests() {
        pendingRequests.removeAll()
    }
    
    func removeAllDeliveredNotifications() {
        deliveredIDs.removeAll()
    }
    
    func seedDummyPendingRequests(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Existing reminder"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        for index in 0..<count {
            let request = UNNotificationRequest(identifier: "dummy-\(index)", content: content, trigger: trigger)
            pendingRequests.append(request)
        }
    }
}

@MainActor
private final class InMemoryPreferencesStorage: UserPreferencesStorage {
    var notificationsEnabled = true
    var selectedAppearance: String = "System"
    var cachedIsPro = true
    #if DEBUG
    var debugProOverride = true
    #endif
}

@MainActor
private final class StubGeofenceScheduler: GeofenceScheduling {
    func authorizationState() -> GeofenceAuthorizationState { .authorizedAlways }
    func requestAuthorization() async -> Bool { true }
    func scheduleGeofence(for reminder: Reminder, personName: String?) async throws {}
    func removeGeofence(for reminderId: UUID) async {}
    func removeAllGeofences() async {}
    func activeGeofenceCount(excluding reminderId: UUID?) async -> Int { 0 }
    func isUserCurrentlyInsideRegion(latitude: Double, longitude: Double, radius: Double) -> Bool? { nil }
}

// MARK: - Snooze Loop tests

@MainActor
final class SnoozeLoopTests: XCTestCase {
    
    private var container: ModelContainer!
    private var reminderRepo: SwiftDataReminderRepository!
    private var personRepo: SwiftDataPersonRepository!
    private var photoStorage: FilePhotoStorage!
    private var centerClient: InMemoryNotificationCenterClient!
    private var prefs: InMemoryPreferencesStorage!
    private var scheduler: UserNotificationsScheduler!
    private var geofenceStub: StubGeofenceScheduler!
    
    override func setUp() async throws {
        try await super.setUp()
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: Reminder.self, Person.self, configurations: config)
        reminderRepo = SwiftDataReminderRepository(modelContext: container.mainContext)
        personRepo = SwiftDataPersonRepository(modelContext: container.mainContext)
        photoStorage = FilePhotoStorage()
        centerClient = InMemoryNotificationCenterClient()
        prefs = InMemoryPreferencesStorage()
        scheduler = UserNotificationsScheduler(centerClient: centerClient, preferencesStorage: prefs)
        geofenceStub = StubGeofenceScheduler()
    }
    
    override func tearDown() async throws {
        try? await photoStorage.deleteAllPhotos()
        container = nil
        reminderRepo = nil
        personRepo = nil
        photoStorage = nil
        centerClient = nil
        prefs = nil
        scheduler = nil
        geofenceStub = nil
        try await super.tearDown()
    }
    
    // MARK: - Test 1: Correct number of notifications <= 64 within Rescue-mode
    func testScheduleSnoozeLoopRespectsSlotsAndMax64Budget() async throws {
        let now = Date()
        let futureDeadline = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 2, to: now))
        let reminder = Reminder(
            title: "Take Vitamins",
            dateRequired: futureDeadline,
            timeOptional: futureDeadline,
            deadlineEnabled: true,
            isSnoozeEnabled: true,
            snoozeIntervalMinutes: 10
        )
        
        try await scheduler.scheduleSnoozeLoop(for: reminder, personName: nil)
        XCTAssertEqual(centerClient.pendingRequests.count, 12)
        XCTAssertLessThanOrEqual(centerClient.pendingRequests.count, Constants.Snooze.maxSystemPendingLimit)
        
        centerClient.removeAllPendingNotificationRequests()
        centerClient.seedDummyPendingRequests(count: 58)
        
        try await scheduler.scheduleSnoozeLoop(for: reminder, personName: nil)
        XCTAssertLessThanOrEqual(centerClient.pendingRequests.count, Constants.Snooze.maxSystemPendingLimit)
        XCTAssertTrue(centerClient.pendingRequests.contains { $0.identifier.hasSuffix("-primary") })
        let fittedSnoozeCount = centerClient.pendingRequests.filter { ($0.content.userInfo["type"] as? String) == "snooze_loop" }.count
        XCTAssertEqual(fittedSnoozeCount, 4)

        centerClient.removeAllPendingNotificationRequests()
        let todayStart = Calendar.current.startOfDay(for: now)
        let overdueReminder = Reminder(
            title: "Call Bank",
            dateRequired: todayStart,
            timeOptional: todayStart,
            isSnoozeEnabled: true,
            snoozeIntervalMinutes: 15
        )
        
        try await scheduler.scheduleSnoozeLoop(for: overdueReminder, personName: nil)
        XCTAssertEqual(centerClient.pendingRequests.count, 1)
        let rescueTrigger = try XCTUnwrap(centerClient.pendingRequests.first?.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertTrue(rescueTrigger.repeats)
        XCTAssertEqual(rescueTrigger.timeInterval, 15 * 60, accuracy: 0.1)
    }
    
    // MARK: - Test 2: Mark done closes a task in SwiftData whereas the screen is locked and completes all the notifications
    func testMarkDoneFromLockScreenCancelsPendingAndUpdatesSwiftData() async throws {
        let now = Date()
        let futureTime = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 2, to: now))
        let reminder = Reminder(
            title: "Lock Front Door",
            dateRequired: futureTime,
            timeOptional: futureTime,
            isSnoozeEnabled: true,
            snoozeIntervalMinutes: 10
        )
        try await reminderRepo.save(reminder)
        try await scheduler.scheduleSnoozeLoop(for: reminder, personName: nil)
        XCTAssertFalse(centerClient.pendingRequests.isEmpty)
        
        let actionHandler = NotificationActionHandler(
            reminderRepository: reminderRepo,
            personRepository: personRepo,
            notificationScheduler: scheduler,
            geofenceScheduler: geofenceStub,
            appNotificationCenter: NotificationCenter()
        )
        
        let handled = await actionHandler.handleAction(
            identifier: Constants.Snooze.markDoneActionIdentifier,
            reminderIdString: reminder.id.uuidString,
            completionDate: now
        )
        
        XCTAssertTrue(handled)
        XCTAssertTrue(centerClient.pendingRequests.isEmpty)
        
        let fetched = try await reminderRepo.fetch(by: reminder.id)
        XCTAssertEqual(fetched?.isCompleted(on: now), true)
    }
    
    // MARK: - Test 3: Edit old tasks with snooze and delete old notifications, recreate new ones
    func testEditingSnoozeReminderCancelsOldAndSchedulesUpdated() async throws {
        let now = Date()
        let futureTime = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 3, to: now))
        let reminder = Reminder(
            title: "Old Title",
            dateRequired: futureTime,
            timeOptional: futureTime,
            isSnoozeEnabled: true,
            snoozeIntervalMinutes: 10
        )
        try await reminderRepo.save(reminder)
        try await scheduler.scheduleSnoozeLoop(for: reminder, personName: nil)
        
        let initialCount = centerClient.pendingRequests.count
        XCTAssertGreaterThan(initialCount, 0)
        XCTAssertTrue(centerClient.pendingRequests.allSatisfy { $0.content.title == "Old Title" })
        
        let purchaseMock = MockPurchaseManager(initialIsPro: true, preferencesStorage: prefs)
        let editorVM = ReminderEditorViewModel(
            reminderId: reminder.id,
            reminderRepository: reminderRepo,
            personRepository: personRepo,
            photoStorage: photoStorage,
            notificationScheduler: scheduler,
            geofenceScheduler: geofenceStub,
            purchaseManager: purchaseMock,
            initialDate: futureTime
        )
        await editorVM.loadData()
        
        editorVM.title = "Updated Title"
        editorVM.snoozeInterval = .thirty
        try await editorVM.save()
        
        XCTAssertEqual(centerClient.pendingRequests.count, initialCount)
        XCTAssertFalse(centerClient.pendingRequests.contains { $0.content.title == "Old Title" })
        XCTAssertTrue(centerClient.pendingRequests.allSatisfy { $0.content.title == "Updated Title" })
        
        let snoozePayloads = centerClient.pendingRequests.filter { ($0.content.userInfo["type"] as? String) == "snooze_loop" }
        XCTAssertEqual(snoozePayloads.count, Constants.Snooze.futureSlotCount)
        XCTAssertTrue(snoozePayloads.allSatisfy { ($0.content.userInfo["intervalMinutes"] as? Int) == 30 })
    }
    
    // MARK: - Test 4: Saving blocks by an alert if there are > 60 pending-notifications
    func testSaveSnoozeThrowsGuardErrorWhenPendingExceeds60() async throws {
        centerClient.seedDummyPendingRequests(count: Constants.Snooze.pendingGuardLimit + 1)
        let futureTime = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 2, to: Date()))
        let purchaseMock = MockPurchaseManager(initialIsPro: true, preferencesStorage: prefs)
        
        let editorVM = ReminderEditorViewModel(
            reminderId: nil,
            reminderRepository: reminderRepo,
            personRepository: personRepo,
            photoStorage: photoStorage,
            notificationScheduler: scheduler,
            geofenceScheduler: geofenceStub,
            purchaseManager: purchaseMock,
            initialDate: futureTime
        )
        await editorVM.loadData()
        
        editorVM.title = "Overflow Task"
        editorVM.hasTime = true
        editorVM.time = futureTime
        editorVM.isSnoozeEnabled = true
        
        do {
            _ = try await editorVM.save()
            XCTFail("Expected pendingLimitExceeded error when pending notifications exceed 60")
        } catch let error as NotificationScheduleError {
            XCTAssertEqual(error, .pendingLimitExceeded(current: 61, limit: Constants.Snooze.pendingGuardLimit))
            XCTAssertNotNil(editorVM.errorMessage)
        }
    }
    
    // MARK: - Test 5: Critical alert is active only after today's deadline and fade away completion
    func testSnoozeVisualStateTurnsActiveOnlyAfterDeadlineToday() throws {
        let noonDeadline = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()))
        let beforeDeadline = try XCTUnwrap(Calendar.current.date(byAdding: .minute, value: -1, to: noonDeadline))
        let afterDeadline = try XCTUnwrap(Calendar.current.date(byAdding: .minute, value: 1, to: noonDeadline))
        
        let reminder = Reminder(
            title: "Evening Medication",
            dateRequired: noonDeadline,
            timeOptional: noonDeadline,
            isSnoozeEnabled: true
        )
        
        XCTAssertFalse(reminder.isSnoozeLoopActive(on: noonDeadline, now: beforeDeadline))
        XCTAssertTrue(reminder.isSnoozeLoopActive(on: noonDeadline, now: afterDeadline))
        
        _ = reminder.toggleCompletion(on: noonDeadline, now: afterDeadline)
        XCTAssertFalse(reminder.isSnoozeLoopActive(on: noonDeadline, now: afterDeadline))
    }
    
    // MARK: - Test 6: PRO-gating and free features for a user (tap opens paywall, snooze doesn't save)
    func testFreeUserCannotEnableSnoozeAndTapRequestsPaywall() async throws {
        prefs.cachedIsPro = false
        prefs.debugProOverride = false
        let freePurchaseMock = MockPurchaseManager(initialIsPro: false, preferencesStorage: prefs)
        let futureTime = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 2, to: Date()))
        
        let editorVM = ReminderEditorViewModel(
            reminderId: nil,
            reminderRepository: reminderRepo,
            personRepository: personRepo,
            photoStorage: photoStorage,
            notificationScheduler: scheduler,
            geofenceScheduler: geofenceStub,
            purchaseManager: freePurchaseMock,
            initialDate: futureTime
        )
        
        var paywallRequestedCount = 0
        editorVM.onPaywallRequested = {
            paywallRequestedCount += 1
        }
        await editorVM.loadData()
        
        XCTAssertFalse(editorVM.isPro)
        editorVM.requestPaywall()
        XCTAssertEqual(paywallRequestedCount, 1)
        
        editorVM.title = "Free User Task"
        editorVM.hasTime = true
        editorVM.time = futureTime
        editorVM.isSnoozeEnabled = true
        
        let saved = try await editorVM.save()
        XCTAssertFalse(saved.isSnoozeEnabled)
        XCTAssertFalse(centerClient.pendingRequests.contains { ($0.content.userInfo["type"] as? String) == "snooze_loop" })
    }
    
    // MARK: - Test 7: Turning off a snooze tumbler while editing completely deletes previous notifications cycle
    func testDisablingSnoozeCancelsExistingLoopRequests() async throws {
        let now = Date()
        let futureTime = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 3, to: now))
        let reminder = Reminder(
            title: "Water Plants",
            dateRequired: futureTime,
            timeOptional: futureTime,
            deadlineEnabled: true,
            isSnoozeEnabled: true,
            snoozeIntervalMinutes: 10
        )
        try await reminderRepo.save(reminder)
        try await scheduler.scheduleSnoozeLoop(for: reminder, personName: nil)
        XCTAssertTrue(centerClient.pendingRequests.contains { ($0.content.userInfo["type"] as? String) == "snooze_loop" })
        
        let purchaseMock = MockPurchaseManager(initialIsPro: true, preferencesStorage: prefs)
        let editorVM = ReminderEditorViewModel(
            reminderId: reminder.id,
            reminderRepository: reminderRepo,
            personRepository: personRepo,
            photoStorage: photoStorage,
            notificationScheduler: scheduler,
            geofenceScheduler: geofenceStub,
            purchaseManager: purchaseMock,
            initialDate: futureTime
        )
        await editorVM.loadData()
        
        editorVM.isSnoozeEnabled = false
        let updated = try await editorVM.save()
        
        XCTAssertFalse(updated.isSnoozeEnabled)
        let remainingSnooze = centerClient.pendingRequests.filter {
            $0.identifier.contains(Constants.Snooze.identifierPrefix)
                || ($0.content.userInfo["type"] as? String) == "snooze_loop"
        }
        XCTAssertTrue(remainingSnooze.isEmpty)
        XCTAssertEqual(centerClient.pendingRequests.count, 2)
    }
}
