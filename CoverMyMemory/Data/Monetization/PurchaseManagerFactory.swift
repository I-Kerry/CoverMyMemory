//
//  PurchaseManagerFactory.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

public enum PurchaseManagerFactory {
    
    @MainActor
    private static var sharedDefaultInstance: (any PurchaseManaging)?
    
    @MainActor
    public static func makeDefault(
        preferencesStorage: UserPreferencesStorage? = nil
    ) -> any PurchaseManaging {
        if let preferencesStorage {
#if DEBUG
            return MockPurchaseManager(preferencesStorage: preferencesStorage)
#else
            return RevenueCatPurchaseManager(preferencesStorage: preferencesStorage)
#endif
        }
        
        if let sharedDefaultInstance {
            return sharedDefaultInstance
        }
        
#if DEBUG
        let instance: any PurchaseManaging = MockPurchaseManager()
#else
        let instance: any PurchaseManaging = RevenueCatPurchaseManager()
#endif
        sharedDefaultInstance = instance
        return instance
    }
}
