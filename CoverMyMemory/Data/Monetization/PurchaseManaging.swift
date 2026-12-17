//
//  PurchaseManaging.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

public nonisolated struct PaywallPackage: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let localizedPriceString: String
    public let badgeText: String?
    public let isRecommended: Bool
    
    public init(
        id: String,
        title: String,
        subtitle: String,
        localizedPriceString: String,
        badgeText: String? = nil,
        isRecommended: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.localizedPriceString = localizedPriceString
        self.badgeText = badgeText
        self.isRecommended = isRecommended
    }
}

public protocol PurchaseManaging: AnyObject, Sendable {
    @MainActor var isPro: Bool { get }
    @MainActor var isProStream: AsyncStream<Bool> { get }
    
    @MainActor func configure()
    @MainActor func refreshStatus() async
    @MainActor func fetchOfferings() async throws -> [PaywallPackage]
    @MainActor func purchase(packageID: String?) async throws
    @MainActor func purchasePro() async throws
    @MainActor func restorePurchases() async throws
    
#if DEBUG
    @MainActor func setDebugProStatus(_ isPro: Bool)
#endif
}

public extension PurchaseManaging {
    @MainActor
    func purchase(packageID: String?) async throws {
        try await purchasePro()
    }
}
