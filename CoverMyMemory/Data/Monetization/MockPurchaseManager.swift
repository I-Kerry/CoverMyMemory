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
        preferencesStorage: UserPreferencesStorage? = nil
    ) {
        let storage = preferencesStorage ?? UserDefaultsPreferencesStorage()
        self.preferencesStorage = storage
        self.isPro = initialIsPro ?? storage.debugProOverride
    }
    
    public func configure() {}
    
    public func refreshStatus() async {}
    
    public func purchasePro() async throws {
        setDebugProStatus(true)
    }
    
    public func restorePurchases() async throws {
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
}
#endif
