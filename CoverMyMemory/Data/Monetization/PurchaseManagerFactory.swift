//
//  PurchaseManagerFactory.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

public enum PurchaseManagerFactory {
    @MainActor
    public static func makeDefault(
        preferencesStorage: UserPreferencesStorage? = nil
    ) -> any PurchaseManaging {
#if DEBUG
        return MockPurchaseManager(preferencesStorage: preferencesStorage)
#else
        return RevenueCatPurchaseManager(preferencesStorage: preferencesStorage)
#endif
    }
}
