//
//  ReminderEditorView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 06.11.2026.
//

import SwiftUI

public struct ReminderEditorView: View {
    @ObservedObject public var viewModel: ReminderEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    
    @State private var showingPersonPicker = false
    @State private var showingLocationPicker = false
    @State private var showingDeleteConfirmation = false
    @State private var showingErrorAlert = false
    @State private var isSaving = false
    
    public var onDismissOrSaved: (() -> Void)?
    
    public init(viewModel: ReminderEditorViewModel, onDismissOrSaved: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onDismissOrSaved = onDismissOrSaved
    }
    
    public var body: some View {
        NavigationStack {
            formWithNavigationAndSheets
                .confirmationDialog(
                    "Delete Reminder",
                    isPresented: $showingDeleteConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) {
                        deleteReminder()
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("Are you sure you want to delete this reminder? This action cannot be undone.")
                }
                .alert("Error", isPresented: $showingErrorAlert) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text(viewModel.errorMessage ?? "An unexpected error occurred.")
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        viewModel.refreshLocationStatusHint()
                    }
                }
                .task {
                    await viewModel.loadData()
                }
        }
    }
    
    // MARK: - Form Sub-expressions
    private var formWithNavigationAndSheets: some View {
        formContent
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { editorToolbar }
            .sheet(isPresented: $showingPersonPicker) {
                PersonPickerView(viewModel: viewModel)
            }
            .sheet(isPresented: $showingLocationPicker) {
                LocationPickerView(
                    initialLocation: viewModel.selectedLocation,
                    initialRadius: viewModel.locationRadius,
                    onRequestLocationPermission: {
                        await viewModel.requestLocationAuthorizationForMapPicker()
                    }
                ) { selected, radius in
                    viewModel.updateSelectedLocation(selected, radius: radius)
                }
            }
            .sheet(isPresented: $viewModel.showingAlwaysPermissionOnboarding) {
                LocationAlwaysOnboardingView()
            }
    }
    
    @ViewBuilder
    private var formContent: some View {
        Form {
            ReminderPersonSection(
                selectedPerson: viewModel.selectedPerson,
                onSelectPerson: { showingPersonPicker = true },
                onClearPerson: { viewModel.selectPerson(nil) }
            )
            
            titleSection
            
            triggerTypeSection
            
            if viewModel.triggerMode == .time {
                timeModeSections
            } else {
                locationModeSection
            }
            
            if viewModel.isEditMode {
                deleteSection
            }
        }
    }
    
    @ViewBuilder
    private var timeModeSections: some View {
        ReminderScheduleSection(
            selectedDateComponents: $viewModel.selectedDateComponents,
            hasTime: $viewModel.hasTime,
            time: $viewModel.time
        )
        
        if viewModel.hasTime {
            ReminderSnoozeSection(
                isSnoozeEnabled: $viewModel.isSnoozeEnabled,
                interval: $viewModel.snoozeInterval,
                isPro: viewModel.isPro,
                onLockedTap: { viewModel.requestPaywall() }
            )
        }
        
        urgencySection
        
        WeekdayRecurrenceMenu(
            selectedWeekdays: viewModel.repeatWeekdays,
            onToggleWeekday: { viewModel.toggleWeekday($0) },
            onClearWeekdays: { viewModel.clearWeekdays() }
        )
    }
    
    @ViewBuilder
    private var locationModeSection: some View {
        ReminderLocationSection(
            selectedLocation: viewModel.selectedLocation,
            radius: $viewModel.locationRadius,
            triggerEvent: $viewModel.locationTriggerEvent,
            repeatType: $viewModel.geofenceRepeatType,
            selectedWeekdays: viewModel.geofenceWeekdays,
            statusHint: viewModel.geofenceStatusHint,
            onSelectLocation: { showingLocationPicker = true },
            onToggleWeekday: { viewModel.toggleGeofenceWeekday($0) }
        )
    }
    
    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                dismiss()
            }
        }
        
        ToolbarItem(placement: .confirmationAction) {
            Button(primaryActionTitle) {
                saveReminder()
            }
            .disabled(!viewModel.isSaveEnabled || isSaving)
            .fontWeight(.semibold)
        }
    }
    
    // MARK: - Subsections
    private var titleSection: some View {
        Section {
            TextField("What do you want to remember?", text: $viewModel.title)
                .font(.appCardTitle)
                .autocorrectionDisabled(false)
        } header: {
            Text("Reminder Title")
        }
    }
    
    private var triggerTypeSection: some View {
        Section {
            Picker("Trigger Type", selection: $viewModel.triggerMode.animation()) {
                ForEach(ReminderTriggerMode.allCases) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Trigger Type")
        } footer: {
            if viewModel.triggerMode == .location && !viewModel.isPro && !viewModel.isEditMode {
                Text("Free plan includes 1 active location reminder. Upgrade to PRO for unlimited locations.")
                    .font(.appCaption)
                    .foregroundColor(.appTextSecondary)
            }
        }
    }
    
    private var urgencySection: some View {
        Section {
            Toggle("Deadline Mode", isOn: $viewModel.deadlineEnabled.animation())
                .font(.appSubheadline)
        } header: {
            Text("Urgency")
        } footer: {
            Text("Enables countdown badge and high-contrast visual highlighting as the deadline approaches.")
                .font(.appCaption)
                .foregroundColor(.appTextSecondary)
        }
    }
    
    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                showingDeleteConfirmation = true
            } label: {
                HStack {
                    Spacer()
                    Image(systemName: AssetCatalog.Icons.trash)
                    Text("Delete Reminder")
                        .fontWeight(.medium)
                    Spacer()
                }
            }
        }
    }
    
    // MARK: - Presentation & Actions
    private var navigationTitle: String {
        viewModel.isEditMode ? "Edit Reminder" : "Create Reminder"
    }
    
    private var primaryActionTitle: String {
        viewModel.isEditMode ? "Save" : "Create"
    }
    
    private func saveReminder() {
        guard !isSaving else { return }
        isSaving = true
        
        Task {
            do {
                try await viewModel.save()
                isSaving = false
                dismiss()
                onDismissOrSaved?()
            } catch let saveError as ReminderEditorSaveError {
                isSaving = false
                switch saveError {
                case .paywallRequired, .alwaysPermissionRequired:
                    break
                }
            } catch {
                isSaving = false
                if viewModel.errorMessage == nil {
                    viewModel.errorMessage = error.localizedDescription
                }
                showingErrorAlert = true
            }
        }
    }
    
    private func deleteReminder() {
        Task {
            do {
                try await viewModel.delete()
                dismiss()
                onDismissOrSaved?()
            } catch {
                if viewModel.errorMessage == nil {
                    viewModel.errorMessage = error.localizedDescription
                }
                showingErrorAlert = true
            }
        }
    }
}

#Preview {
    ReminderEditorView(viewModel: ReminderEditorViewModel(), onDismissOrSaved: {})
}
