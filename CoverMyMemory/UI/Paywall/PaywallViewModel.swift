//
//  PaywallViewModel.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 18.12.2026.
//

import Foundation

@Observable
@MainActor
public final class PaywallViewModel {
    
    public enum OfferingsLoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        case failed(String)
    }
    
    public enum PurchasePhase: Equatable, Sendable {
        case idle
        case purchasing
        case restoring
        case succeeded
    }
    
    public enum FailedAction: Equatable, Sendable {
        case purchase
        case restore
    }
    
    public struct PaywallAlertState: Equatable, Sendable {
        public let title: String
        public let message: String
        public let retryAction: FailedAction?
        
        public init(title: String, message: String, retryAction: FailedAction?) {
            self.title = title
            self.message = message
            self.retryAction = retryAction
        }
    }
    
    private let purchaseManager: any PurchaseManaging
    private let successDismissDelaySeconds: TimeInterval
    
    public private(set) var packages: [PaywallPackage] = []
    public var selectedPackageID: String? = nil
    public private(set) var loadState: OfferingsLoadState = .idle
    public private(set) var purchasePhase: PurchasePhase = .idle
    public var alertState: PaywallAlertState? = nil
    public private(set) var shouldDismiss = false
    
    public var selectedPackage: PaywallPackage? {
        if let selectedPackageID,
           let matched = packages.first(where: { $0.id == selectedPackageID }) {
            return matched
        }
        return packages.first
    }
    
    public var isBusy: Bool {
        purchasePhase == .purchasing || purchasePhase == .restoring
    }
    
    public var canPurchase: Bool {
        loadState == .loaded && selectedPackage != nil && !isBusy && purchasePhase != .succeeded
    }
    
    public var primaryButtonTitle: String {
        if let selectedPackage {
            return "Continue • \(selectedPackage.localizedPriceString)"
        }
        return "Continue"
    }
    
    public init(
        purchaseManager: (any PurchaseManaging)? = nil,
        successDismissDelaySeconds: TimeInterval = 1.5
    ) {
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
        self.successDismissDelaySeconds = successDismissDelaySeconds
    }
    
    public func loadOfferings() async {
        guard loadState != .loading else { return }
        loadState = .loading
        
        do {
            let fetched = try await purchaseManager.fetchOfferings()
            guard !fetched.isEmpty else {
                loadState = .failed(PurchaseError.offeringNotFound.localizedDescription)
                return
            }
            packages = fetched
            if selectedPackageID == nil || !fetched.contains(where: { $0.id == selectedPackageID }) {
                selectedPackageID = fetched.first(where: { $0.isRecommended })?.id ?? fetched.first?.id
            }
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }
    
    public func selectPackage(id: String) {
        guard packages.contains(where: { $0.id == id }) else { return }
        selectedPackageID = id
    }
    
    public func purchaseSelectedPackage() async {
        guard !isBusy, purchasePhase != .succeeded else { return }
        guard let targetPackage = selectedPackage else {
            alertState = PaywallAlertState(
                title: "Unavailable",
                message: PurchaseError.offeringNotFound.localizedDescription,
                retryAction: .purchase
            )
            return
        }
        
        purchasePhase = .purchasing
        do {
            try await purchaseManager.purchase(packageID: targetPackage.id)
            await completeSuccessSequence()
        } catch PurchaseError.purchaseCancelled {
            purchasePhase = .idle
        } catch {
            purchasePhase = .idle
            alertState = PaywallAlertState(
                title: "Purchase Failed",
                message: error.localizedDescription,
                retryAction: .purchase
            )
        }
    }
    
    public func restorePurchases() async {
        guard !isBusy, purchasePhase != .succeeded else { return }
        purchasePhase = .restoring
        
        do {
            try await purchaseManager.restorePurchases()
            await completeSuccessSequence()
        } catch PurchaseError.purchaseCancelled {
            purchasePhase = .idle
        } catch PurchaseError.entitlementNotActive {
            purchasePhase = .idle
            alertState = PaywallAlertState(
                title: "No Purchases Found",
                message: "No previous CoverMyMemory PRO purchase was found for this Apple Account.",
                retryAction: nil
            )
        } catch {
            purchasePhase = .idle
            alertState = PaywallAlertState(
                title: "Restore Failed",
                message: error.localizedDescription,
                retryAction: .restore
            )
        }
    }
    
    public func retryLastFailedAction() async {
        let action = alertState?.retryAction
        alertState = nil
        switch action {
        case .purchase:
            await purchaseSelectedPackage()
        case .restore:
            await restorePurchases()
        case nil:
            break
        }
    }
    
    public func dismissAlert() {
        alertState = nil
    }
    
    private func completeSuccessSequence() async {
        purchasePhase = .succeeded
        if successDismissDelaySeconds > 0 {
            try? await Task.sleep(for: .seconds(successDismissDelaySeconds))
        }
        shouldDismiss = true
    }
}
