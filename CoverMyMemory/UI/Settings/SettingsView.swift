//
//  SettingsView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 30.10.2026.
//

import SwiftUI

public enum AppTheme: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    
    public var id: String { rawValue }
    
    public var iconName: String {
        switch self {
        case .system: return "iphone"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
    
    public var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
    
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    
    public static func resolved(from rawValue: String) -> AppTheme {
        AppTheme(rawValue: rawValue) ?? .system
    }
    
    @MainActor
    public static func applyToAllWindows(rawValue: String) {
        let style = resolved(from: rawValue).userInterfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}

public struct SettingsView: View {
    @AppStorage("notifications_enabled") private var notificationsEnabled = true
    @AppStorage("selected_appearance") private var selectedAppearance = AppTheme.system.rawValue
    @State private var viewModel: SettingsViewModel
    @State private var showingResetConfirmation = false
    @State private var showingResetSuccess = false
    @State private var showingResetError = false
    @State private var resetErrorMessage: String? = nil
    @State private var showingLocalPaywall = false
    @State private var showingPurchaseAlert = false
    @State private var purchaseAlertTitle = ""
    @State private var purchaseAlertMessage = ""
    
    public var onResetData: (() -> Void)?
    public var onShowPaywall: (() -> Void)?
    
    public init(
        viewModel: SettingsViewModel? = nil,
        onResetData: (() -> Void)? = nil,
        onShowPaywall: (() -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel ?? SettingsViewModel())
        self.onResetData = onResetData
        self.onShowPaywall = onShowPaywall
    }
    
    public var body: some View {
        Form {
            proSection
            notificationsSection
            peopleSection
            appearanceSection
            dataSection
#if DEBUG
            debugSection
#endif
            versionSection
        }
        .navigationTitle("Settings")
        .onChange(of: notificationsEnabled) { _, isEnabled in
            Task {
                await viewModel.handleNotificationsChange(isEnabled: isEnabled)
            }
        }
        .onAppear {
            viewModel.syncProStatus()
        }
        .fullScreenCover(isPresented: $showingLocalPaywall) {
            PaywallView(purchaseManager: viewModel.purchaseManager) {
                viewModel.syncProStatus()
            }
        }
        .confirmationDialog("Reset all data?", isPresented: $showingResetConfirmation, titleVisibility: .visible) {
            Button("Reset data", role: .destructive) {
                performResetData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This action cannot be undone.")
        }
        .alert("Data Reset", isPresented: $showingResetSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("All reminders, people, photos, and notifications have been deleted.")
        }
        .alert("Reset Failed", isPresented: $showingResetError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resetErrorMessage ?? "An unexpected error occurred while resetting data.")
        }
        .alert(purchaseAlertTitle, isPresented: $showingPurchaseAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(purchaseAlertMessage)
        }
    }
    
    // MARK: - Sections
    private var proSection: some View {
        Section {
            if viewModel.isPro {
                HStack(spacing: Constants.Spacing.medium) {
                    Image(systemName: AssetCatalog.Icons.crown)
                        .frame(width: Constants.Layout.pickerIconSize)
                        .foregroundColor(.appAccent)
                    
                    Text("CoverMyMemory PRO")
                        .foregroundColor(.appTextPrimary)
                    
                    Spacer()
                    
                    Text("Active")
                        .font(.appCaption)
                        .foregroundColor(.appTextGreen)
                }
            } else {
                Button {
                    if let onShowPaywall {
                        onShowPaywall()
                    } else {
                        showingLocalPaywall = true
                    }
                } label: {
                    HStack(spacing: Constants.Spacing.medium) {
                        Image(systemName: AssetCatalog.Icons.crown)
                            .frame(width: Constants.Layout.pickerIconSize)
                            .foregroundColor(.appAccent)
                        
                        Text("Upgrade to PRO")
                            .foregroundColor(.appTextPrimary)
                        
                        Spacer()
                        
                        Image(systemName: AssetCatalog.Icons.chevronRight)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.appTextSecondary)
                    }
                }
            }
            
            Button {
                performRestorePurchases()
            } label: {
                HStack(spacing: Constants.Spacing.medium) {
                    Image(systemName: AssetCatalog.Icons.arrowClockwise)
                        .frame(width: Constants.Layout.pickerIconSize)
                        .foregroundColor(.appAccent)
                    
                    Text("Restore Purchases")
                        .foregroundColor(.appTextPrimary)
                }
            }
            .disabled(viewModel.isPurchasing)
        } header: {
            Text("SUBSCRIPTION")
        }
    }
    
    private var notificationsSection: some View {
        Section {
            Toggle("Notifications", isOn: $notificationsEnabled)
                .tint(.appAccent)
        } header: {
            Text("NOTIFICATIONS")
        } footer: {
            Text("Get reminders at 12:00 (or your scheduled time) and 1 hour before the end of the day while a task remains uncompleted.")
                .font(.appCaption)
        }
    }
    
    private var peopleSection: some View {
        Section {
            NavigationLink {
                PersonLibraryView()
            } label: {
                HStack(spacing: Constants.Spacing.medium) {
                    Image(systemName: AssetCatalog.Icons.person2)
                        .frame(width: Constants.Layout.pickerIconSize)
                        .foregroundColor(.appAccent)
                    
                    Text("Person Library")
                        .foregroundColor(.appTextPrimary)
                }
            }
        } header: {
            Text("PEOPLE")
        } footer: {
            Text("Manage contacts and loved ones assigned to your reminders and memory prompts.")
                .font(.appCaption)
        }
    }
    
    private var appearanceSection: some View {
        Section {
            ForEach(AppTheme.allCases) { theme in
                Button(action: {
                    selectedAppearance = theme.rawValue
                    viewModel.selectAppearance(theme)
                }) {
                    HStack(spacing: Constants.Spacing.medium) {
                        Image(systemName: theme.iconName)
                            .frame(width: 24)
                            .foregroundColor(.appTextPrimary)
                        
                        Text(theme.rawValue)
                            .foregroundColor(.appTextPrimary)
                        
                        Spacer()
                        
                        if selectedAppearance == theme.rawValue {
                            Image(systemName: "checkmark")
                                .foregroundColor(.appAccent)
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                }
            }
        } header: {
            Text("APPEARANCE")
        } footer: {
            Text("System follows your device’s appearance.")
                .font(.appCaption)
        }
    }
    
    private var dataSection: some View {
        Section {
            Button(role: .destructive, action: {
                showingResetConfirmation = true
            }) {
                Text("Reset data")
                    .foregroundColor(.appDestructive)
            }
            .disabled(viewModel.isResetting)
        } header: {
            Text("DATA")
        } footer: {
            Text("Permanently remove all reminders, people, and photos from this device.")
                .font(.appCaption)
        }
    }
    
    private var versionSection: some View {
        Section {
            HStack {
                Text("Version")
                    .foregroundColor(.appTextPrimary)
                Spacer()
                Text(viewModel.appVersion)
                    .foregroundColor(.appTextSecondary)
            }
        }
    }
    
#if DEBUG
    private var debugSection: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { viewModel.isPro },
                    set: { newValue in
                        viewModel.setDebugProStatus(newValue)
                    }
                )
            ) {
                HStack(spacing: Constants.Spacing.medium) {
                    Image(systemName: AssetCatalog.Icons.wrenchAndScrewdriver)
                        .frame(width: Constants.Layout.pickerIconSize)
                        .foregroundColor(.appAccent)
                    
                    Text("Simulate PRO")
                        .foregroundColor(.appTextPrimary)
                }
            }
            .tint(.appAccent)
        } header: {
            Text("DEVELOPER (DEBUG)")
        } footer: {
            Text("Toggle PRO access locally without StoreKit/RevenueCat purchases.")
                .font(.appCaption)
        }
    }
#endif
    
    // MARK: - Actions
    private func performResetData() {
        Task {
            do {
                try await viewModel.resetAllData()
                onResetData?()
                showingResetSuccess = true
            } catch {
                resetErrorMessage = error.localizedDescription
                showingResetError = true
            }
        }
    }
    
    private func performRestorePurchases() {
        Task {
            do {
                try await viewModel.restorePurchases()
                purchaseAlertTitle = "Purchases Restored"
                purchaseAlertMessage = "Your CoverMyMemory PRO access is active."
                showingPurchaseAlert = true
            } catch PurchaseError.entitlementNotActive {
                purchaseAlertTitle = "No Purchases Found"
                purchaseAlertMessage = "No active CoverMyMemory PRO purchase was found for this Apple Account."
                showingPurchaseAlert = true
            } catch {
                purchaseAlertTitle = "Restore Failed"
                purchaseAlertMessage = error.localizedDescription
                showingPurchaseAlert = true
            }
        }
    }
}


#Preview {
    SettingsView(onResetData: { })
}
