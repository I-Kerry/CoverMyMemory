//
//  PurchaseError.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

public enum PurchaseError: Error, Sendable, LocalizedError, Equatable {
    case missingAPIKey
    case notConfigured
    case offeringNotFound
    case purchaseCancelled
    case entitlementNotActive
    case underlying(String)
    
    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "RevenueCat API key is missing in Info.plist (\(Constants.Monetization.apiKeyInfoPlistKey))."
        case .notConfigured:
            return "Purchase service has not been configured yet."
        case .offeringNotFound:
            return "No PRO package is currently available for purchase."
        case .purchaseCancelled:
            return "Purchase was cancelled."
        case .entitlementNotActive:
            return "No active PRO entitlement was found."
        case .underlying(let message):
            return message
        }
    }
}
