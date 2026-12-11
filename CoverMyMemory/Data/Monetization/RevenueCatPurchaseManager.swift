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
    public func purchasePro() async throws {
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
              let package = currentOffering.availablePackages.first(where: {
                  $0.storeProduct.productIdentifier == productID
              }) ?? currentOffering.lifetime ?? currentOffering.availablePackages.first else {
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
