//
//  MockPurchaseManager.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

#if DEBUG
@MainActor
public final class MockPurchaseManager: PurchaseManaging {
    
    private let preferencesStorage: UserPreferencesStorage?
    private var continuations: [UUID: AsyncStream<Bool>.Continuation] = [:]
    public private(set) var isPro: Bool
    public var mockPackages: [PaywallPackage]
    public var mockFetchError: Error?
    public var mockPurchaseError: Error?
    public var mockRestoreError: Error?
    
    public var isProStream: AsyncStream<Bool> {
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
    
    public init(
        initialIsPro: Bool? = nil,
        preferencesStorage: UserPreferencesStorage? = nil,
        mockPackages: [PaywallPackage]? = nil
    ) {
        let storage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        self.preferencesStorage = storage
        self.isPro = initialIsPro ?? storage.debugProOverride
        self.mockPackages = mockPackages ?? Self.defaultLocalizedPackages()
    }
    
    public func configure() {}
    
    public func refreshStatus() async {}
    
    public func fetchOfferings() async throws -> [PaywallPackage] {
        if let mockFetchError {
            throw mockFetchError
        }
        return mockPackages
    }
    
    public func purchasePro() async throws {
        try await purchase(packageID: nil)
    }
    
    public func purchase(packageID: String?) async throws {
        if let mockPurchaseError {
            throw mockPurchaseError
        }
        setDebugProStatus(true)
    }
    
    public func restorePurchases() async throws {
        if let mockRestoreError {
            throw mockRestoreError
        }
        if !isPro {
            throw PurchaseError.entitlementNotActive
        }
        setDebugProStatus(true)
    }
    
    public func setDebugProStatus(_ isPro: Bool) {
        let didChange = (self.isPro != isPro)
        self.isPro = isPro
        preferencesStorage?.debugProOverride = isPro
        preferencesStorage?.cachedIsPro = isPro
        
        if didChange {
            for continuation in continuations.values {
                continuation.yield(isPro)
            }
        }
    }
    
    private static func defaultLocalizedPackages() -> [PaywallPackage] {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = Locale(identifier: "en_US")
        let lifetimePrice = formatter.string(from: NSDecimalNumber(string: "2.99")) ?? "2.99"
        return [
            PaywallPackage(
                id: "$rc_lifetime",
                title: "CoverMyMemory PRO",
                subtitle: "One-time purchase • Unlock forever",
                localizedPriceString: lifetimePrice,
                badgeText: "Lifetime",
                isRecommended: true
            )
        ]
    }
}
#endif
