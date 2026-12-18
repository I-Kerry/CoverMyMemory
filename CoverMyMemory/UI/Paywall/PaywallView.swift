//
//  PaywallView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 11.12.2026.
//

import SwiftUI

public struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Constants.UserDefaultsKeys.selectedAppearance) private var selectedAppearance = AppTheme.system.rawValue
    
    @State private var viewModel: PaywallViewModel
    @State private var activeLegalURL: IdentifiableURL? = nil
    
    public var onDismiss: (() -> Void)?
    
    public init(
        purchaseManager: (any PurchaseManaging)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: PaywallViewModel(purchaseManager: purchaseManager))
        self.onDismiss = onDismiss
    }
    
    public init(
        viewModel: PaywallViewModel,
        onDismiss: (() -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onDismiss = onDismiss
    }
    
    public var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.appBackground
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: Constants.Spacing.large) {
                        heroHeader
                        featuresCard
                        offeringsSection
                    }
                    .padding(.horizontal, Constants.Spacing.medium)
                    .padding(.top, 56)
                    .padding(.bottom, Constants.Spacing.large)
                }
                
                stickyBottomFooter
            }
            
            closeButton
            
            if viewModel.purchasePhase == .succeeded {
                successOverlay
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.purchasePhase)
        .sheet(item: $activeLegalURL) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
        .alert(
            viewModel.alertState?.title ?? "",
            isPresented: alertPresentedBinding,
            presenting: viewModel.alertState
        ) { state in
            alertButtons(for: state)
        } message: { state in
            Text(state.message)
        }
        .task {
            await viewModel.loadOfferings()
        }
        .onChange(of: viewModel.shouldDismiss) { _, shouldClose in
            if shouldClose {
                closePaywall()
            }
        }
        .preferredColorScheme(AppTheme.resolved(from: selectedAppearance).colorScheme)
    }
    
    // MARK: - Subviews
    private var closeButton: some View {
        Button {
            closePaywall()
        } label: {
            Image(systemName: AssetCatalog.Icons.xmark)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.appTextSecondary)
                .frame(width: 32, height: 32)
                .background(Color.appCardBackground)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.appBorder.opacity(0.35), lineWidth: 1)
                )
        }
        .disabled(viewModel.purchasePhase == .succeeded)
        .padding(.top, Constants.Spacing.medium)
        .padding(.trailing, Constants.Spacing.medium)
        .accessibilityLabel("Close")
    }
    
    private var heroHeader: some View {
        VStack(spacing: Constants.Spacing.small) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(0.14))
                    .frame(width: 72, height: 72)
                
                Image(systemName: AssetCatalog.Icons.crown)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.appAccent)
            }
            
            Text("CoverMyMemory PRO")
                .font(.appLargeTitle)
                .foregroundColor(.appTextPrimary)
                .multilineTextAlignment(.center)
            
            Text("Unlock unlimited location triggers and persistent alerts so critical reminders never slip past.")
                .font(.appBody)
                .foregroundColor(.appTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Constants.Spacing.xSmall)
        }
    }
    
    private var featuresCard: some View {
        VStack(alignment: .leading, spacing: Constants.Spacing.medium) {
            PaywallFeatureRow(
                icon: AssetCatalog.Icons.locationFill,
                title: "Unlimited Location Reminders",
                subtitle: "Remove the 1-location limit and trigger alerts on arrival or departure anywhere."
            )
            
            Divider()
            
            PaywallFeatureRow(
                icon: AssetCatalog.Icons.bellBadgeFill,
                title: "Persistent Snooze Loop",
                subtitle: "Keep receiving reminders after your deadline until you tap Mark Done."
            )
            
            Divider()
            
            PaywallFeatureRow(
                icon: AssetCatalog.Icons.sliderHorizontal3,
                title: "Custom Repeat Intervals",
                subtitle: "Choose 5, 10, 15, 30, or 60-minute follow-ups tailored to each task."
            )
            
            Divider()
            
            PaywallFeatureRow(
                icon: AssetCatalog.Icons.boltFill,
                title: "Time-Sensitive Focus Delivery",
                subtitle: "Deliver urgent deadline and location alerts even when Focus mode is active."
            )
        }
        .padding(Constants.Spacing.medium)
        .background(Color.appCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.large, style: .continuous))
    }
    
    @ViewBuilder
    private var offeringsSection: some View {
        switch viewModel.loadState {
        case .idle, .loading:
            HStack(spacing: Constants.Spacing.small) {
                ProgressView()
                Text("Loading plans...")
                    .font(.appSubheadline)
                    .foregroundColor(.appTextSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(Constants.Spacing.large)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
            
        case .failed(let message):
            VStack(spacing: Constants.Spacing.small) {
                Image(systemName: AssetCatalog.Icons.exclamationmarkTriangleFill)
                    .font(.title3)
                    .foregroundColor(.orange)
                
                Text("Unable to load plans")
                    .font(.appHeadline)
                    .foregroundColor(.appTextPrimary)
                
                Text(message)
                    .font(.appCaption)
                    .foregroundColor(.appTextSecondary)
                    .multilineTextAlignment(.center)
                
                Button("Try Again") {
                    Task {
                        await viewModel.loadOfferings()
                    }
                }
                .font(.appButton)
                .foregroundColor(.appAccent)
                .padding(.top, Constants.Spacing.xxSmall)
            }
            .frame(maxWidth: .infinity)
            .padding(Constants.Spacing.medium)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
            
        case .loaded:
            VStack(spacing: Constants.Spacing.small) {
                ForEach(viewModel.packages) { package in
                    PaywallPackageCard(
                        package: package,
                        isSelected: viewModel.selectedPackage?.id == package.id
                    ) {
                        withAnimation(.spring(duration: Constants.Animation.cardToggleDuration)) {
                            viewModel.selectPackage(id: package.id)
                        }
                    }
                }
            }
        }
    }
    
    private var stickyBottomFooter: some View {
        VStack(spacing: Constants.Spacing.small) {
            Button {
                Task {
                    await viewModel.purchaseSelectedPackage()
                }
            } label: {
                ZStack {
                    if viewModel.purchasePhase == .purchasing {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(viewModel.primaryButtonTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(viewModel.canPurchase ? Color.appAccent : Color.appAccent.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
            }
            .disabled(!viewModel.canPurchase)
            
            HStack(spacing: Constants.Spacing.xSmall) {
                Button {
                    Task {
                        await viewModel.restorePurchases()
                    }
                } label: {
                    if viewModel.purchasePhase == .restoring {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Restore Purchases")
                    }
                }
                .disabled(viewModel.isBusy || viewModel.purchasePhase == .succeeded)
                
                Text("•")
                    .foregroundColor(.appTextSecondary)
                
                Button("Terms of Use") {
                    if let url = Constants.Legal.termsOfUseURL {
                        activeLegalURL = IdentifiableURL(url: url)
                    }
                }
                
                Text("•")
                    .foregroundColor(.appTextSecondary)
                
                Button("Privacy Policy") {
                    if let url = Constants.Legal.privacyPolicyURL {
                        activeLegalURL = IdentifiableURL(url: url)
                    }
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundColor(.appTextSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, Constants.Spacing.medium)
        .padding(.top, Constants.Spacing.small)
        .padding(.bottom, Constants.Spacing.medium)
        .background(
            Color.appBackground
                .overlay(alignment: .top) { Divider() }
                .ignoresSafeArea(edges: .bottom)
        )
    }
    
    private var successOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            
            VStack(spacing: Constants.Spacing.medium) {
                Image(systemName: AssetCatalog.Icons.checkmarkCircle)
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundColor(.appCheckmarkGreen)
                
                Text("Welcome to PRO")
                    .font(.appTitle2)
                    .foregroundColor(.appTextPrimary)
                
                Text("All PRO features are now unlocked.")
                    .font(.appSubheadline)
                    .foregroundColor(.appTextSecondary)
            }
            .padding(Constants.Spacing.xLarge)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.large, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
            .padding(Constants.Spacing.large)
        }
    }
    
    // MARK: - Alert Helpers
    private var alertPresentedBinding: Binding<Bool> {
        Binding(
            get: { viewModel.alertState != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissAlert()
                }
            }
        )
    }
    
    @ViewBuilder
    private func alertButtons(for state: PaywallViewModel.PaywallAlertState) -> some View {
        if state.retryAction != nil {
            Button("Retry") {
                Task {
                    await viewModel.retryLastFailedAction()
                }
            }
            Button("Cancel", role: .cancel) {
                viewModel.dismissAlert()
            }
        } else {
            Button("OK", role: .cancel) {
                viewModel.dismissAlert()
            }
        }
    }
    
    private func closePaywall() {
        dismiss()
        onDismiss?()
    }
}

// MARK: - Supporting Components
private struct PaywallFeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String
    
    var body: some View {
        HStack(alignment: .top, spacing: Constants.Spacing.small) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.appAccent.opacity(0.12))
                    .frame(width: 36, height: 36)
                
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.appAccent)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.appCardTitle)
                    .foregroundColor(.appTextPrimary)
                
                Text(subtitle)
                    .font(.appSubheadline)
                    .foregroundColor(.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PaywallPackageCard: View {
    let package: PaywallPackage
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Constants.Spacing.small) {
                Image(systemName: isSelected ? AssetCatalog.Icons.checkmarkCircle : AssetCatalog.Icons.circle)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(isSelected ? .appAccent : .appTextSecondary.opacity(0.5))
                
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: Constants.Spacing.xSmall) {
                        Text(package.title)
                            .font(.appCardTitle)
                            .foregroundColor(.appTextPrimary)
                        
                        if let badgeText = package.badgeText {
                            Text(badgeText.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.appAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.appAccent.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    
                    Text(package.subtitle)
                        .font(.appCaption)
                        .foregroundColor(.appTextSecondary)
                        .multilineTextAlignment(.leading)
                }
                
                Spacer(minLength: Constants.Spacing.xSmall)
                
                Text(package.localizedPriceString)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.appTextPrimary)
            }
            .padding(Constants.Spacing.medium)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous)
                    .stroke(isSelected ? Color.appAccent : Color.appBorder.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

//#Preview("not pro") {
//    PaywallView(purchaseManager: MockPurchaseManager(initialIsPro: false))
//}
