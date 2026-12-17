//
//  RevenueCatPurchaseManager.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation
import RevenueCat

@MainActor
private final class PurchaseStateContainer {
    var isPro: Bool
    var isConfigured: Bool = false
    private let preferencesStorage: UserPreferencesStorage
    private var continuations: [UUID: AsyncStream<Bool>.Continuation] = [:]
    
    init(preferencesStorage: UserPreferencesStorage) {
        self.preferencesStorage = preferencesStorage
        self.isPro = preferencesStorage.cachedIsPro
    }
    
    func makeStream() -> AsyncStream<Bool> {
        let id = UUID()
        return AsyncStream { continuation in
            continuation.yield(isPro)
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.continuations.removeValue(forKey: id)
                }
            }
        }
    }
    
    func updateProStatus(_ newValue: Bool) {
        let didChange = (isPro != newValue)
        isPro = newValue
        preferencesStorage.cachedIsPro = newValue
        
        if didChange {
            for continuation in continuations.values {
                continuation.yield(newValue)
            }
        }
    }
}

nonisolated private final class RevenueCatDelegateProxy: NSObject, PurchasesDelegate, Sendable {
    private let entitlementID: String
    private let onProStatusUpdate: @MainActor @Sendable (Bool) -> Void
    
    init(
        entitlementID: String,
        onProStatusUpdate: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        self.entitlementID = entitlementID
        self.onProStatusUpdate = onProStatusUpdate
        super.init()
    }
    
    func purchases(_ purchases: Purchases, receivedUpdated customerInfo: CustomerInfo) {
        let isActive = customerInfo.entitlements[entitlementID]?.isActive == true
        Task { @MainActor in
            onProStatusUpdate(isActive)
        }
    }
}

nonisolated public final class RevenueCatPurchaseManager: PurchaseManaging {
    
    private let entitlementID: String
    private let productID: String
    private let apiKey: String?
    private let state: PurchaseStateContainer
    
    private let delegateProxy: RevenueCatDelegateProxy
    
    @MainActor
    public var isPro: Bool {
        state.isPro
    }
    
    @MainActor
    public var isProStream: AsyncStream<Bool> {
        state.makeStream()
    }
    
    @MainActor
    public init(
        entitlementID: String? = nil,
        productID: String? = nil,
        apiKey: String? = nil,
        preferencesStorage: UserPreferencesStorage? = nil
    ) {
        let resolvedEntitlementID = entitlementID ?? Constants.Monetization.entitlementID
        let resolvedProductID = productID ?? Constants.Monetization.proProductID
        let resolvedRawKey = apiKey ?? (Bundle.main.object(forInfoDictionaryKey: Constants.Monetization.apiKeyInfoPlistKey) as? String)
        let resolvedStorage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        let stateContainer = PurchaseStateContainer(preferencesStorage: resolvedStorage)
        
        self.entitlementID = resolvedEntitlementID
        self.productID = resolvedProductID
        let trimmedKey = resolvedRawKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = (trimmedKey?.isEmpty == false) ? trimmedKey : nil
        self.state = stateContainer
        
        self.delegateProxy = RevenueCatDelegateProxy(entitlementID: resolvedEntitlementID) { isActive in
            stateContainer.updateProStatus(isActive)
        }
    }
    
    @MainActor
    public func configure() {
        guard !state.isConfigured else { return }
        guard let apiKey else { return }
        
        if !Purchases.isConfigured {
            Purchases.configure(withAPIKey: apiKey)
        }
        Purchases.shared.delegate = delegateProxy
        state.isConfigured = true
        
        Task { @MainActor [weak self] in
            await self?.refreshStatus()
        }
    }
    
    @MainActor
    public func refreshStatus() async {
        guard Purchases.isConfigured else { return }
        do {
            let customerInfo = try await Purchases.shared.customerInfo()
            let isActive = customerInfo.entitlements[entitlementID]?.isActive == true
            state.updateProStatus(isActive)
        } catch {
            // Retain cached entitlement status when offline or temporarily unreachable
        }
    }
    
    @MainActor
    public func fetchOfferings() async throws -> [PaywallPackage] {
        guard let apiKey, !apiKey.isEmpty else {
            throw PurchaseError.missingAPIKey
        }
        if !Purchases.isConfigured {
            configure()
        }
        guard Purchases.isConfigured else {
            throw PurchaseError.notConfigured
        }
        
        let offerings: Offerings
        do {
            offerings = try await Purchases.shared.offerings()
        } catch {
            throw PurchaseError.underlying(error.localizedDescription)
        }
        
        guard let currentOffering = offerings.current,
              !currentOffering.availablePackages.isEmpty else {
            throw PurchaseError.offeringNotFound
        }
        
        return currentOffering.availablePackages.map { package in
            makePaywallPackage(from: package)
        }
    }
    
    @MainActor
    public func purchasePro() async throws {
        try await purchase(packageID: nil)
    }
    
    @MainActor
    public func purchase(packageID: String?) async throws {
        guard let apiKey, !apiKey.isEmpty else {
            throw PurchaseError.missingAPIKey
        }
        if !Purchases.isConfigured {
            configure()
        }
        guard Purchases.isConfigured else {
            throw PurchaseError.notConfigured
        }
        
        let offerings: Offerings
        do {
            offerings = try await Purchases.shared.offerings()
        } catch {
            throw PurchaseError.underlying(error.localizedDescription)
        }
        
        guard let currentOffering = offerings.current else {
            throw PurchaseError.offeringNotFound
        }
        
        let selectedPackage: Package?
        if let packageID {
            selectedPackage = currentOffering.availablePackages.first(where: {
                $0.identifier == packageID || $0.storeProduct.productIdentifier == packageID
            })
        } else {
            selectedPackage = currentOffering.availablePackages.first(where: {
                $0.storeProduct.productIdentifier == productID
            }) ?? currentOffering.lifetime ?? currentOffering.availablePackages.first
        }
        
        guard let package = selectedPackage else {
            throw PurchaseError.offeringNotFound
        }
        
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled {
                throw PurchaseError.purchaseCancelled
            }
            let isActive = result.customerInfo.entitlements[entitlementID]?.isActive == true
            state.updateProStatus(isActive)
            if !isActive {
                throw PurchaseError.entitlementNotActive
            }
        } catch let error as PurchaseError {
            throw error
        } catch {
            throw PurchaseError.underlying(error.localizedDescription)
        }
    }
    
    @MainActor
    private func makePaywallPackage(from package: Package) -> PaywallPackage {
        let storeProduct = package.storeProduct
        let title = storeProduct.localizedTitle.isEmpty ? "CoverMyMemory PRO" : storeProduct.localizedTitle
        let subtitle: String
        let badgeText: String?
        let isRecommended: Bool
        
        switch package.packageType {
        case .lifetime:
            subtitle = "One-time purchase • Unlock forever"
            badgeText = "Lifetime"
            isRecommended = true
        case .annual:
            subtitle = "Billed yearly • Auto-renews until cancelled"
            badgeText = "Best Value"
            isRecommended = true
        case .monthly:
            subtitle = "Billed monthly • Cancel anytime"
            badgeText = nil
            isRecommended = false
        case .weekly:
            subtitle = "Billed weekly • Cancel anytime"
            badgeText = nil
            isRecommended = false
        default:
            subtitle = storeProduct.localizedDescription.isEmpty ? "Full PRO access" : storeProduct.localizedDescription
            badgeText = nil
            isRecommended = (storeProduct.productIdentifier == productID)
        }
        
        return PaywallPackage(
            id: package.identifier,
            title: title,
            subtitle: subtitle,
            localizedPriceString: storeProduct.localizedPriceString,
            badgeText: badgeText,
            isRecommended: isRecommended
        )
    }
    
    @MainActor
    public func restorePurchases() async throws {
        guard let apiKey, !apiKey.isEmpty else {
            throw PurchaseError.missingAPIKey
        }
        if !Purchases.isConfigured {
            configure()
        }
        guard Purchases.isConfigured else {
            throw PurchaseError.notConfigured
        }
        
        do {
            let customerInfo = try await Purchases.shared.restorePurchases()
            let isActive = customerInfo.entitlements[entitlementID]?.isActive == true
            state.updateProStatus(isActive)
            if !isActive {
                throw PurchaseError.entitlementNotActive
            }
        } catch let error as PurchaseError {
            throw error
        } catch {
            throw PurchaseError.underlying(error.localizedDescription)
        }
    }
    
#if DEBUG
    @MainActor
    public func setDebugProStatus(_ isPro: Bool) {
        state.updateProStatus(isPro)
    }
#endif
}
