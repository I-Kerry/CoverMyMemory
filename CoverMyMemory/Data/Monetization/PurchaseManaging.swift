//
//  PurchaseManaging.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 10.12.2026.
//

import Foundation

public protocol PurchaseManaging: AnyObject, Sendable {
    @MainActor var isPro: Bool { get }
    @MainActor var isProStream: AsyncStream<Bool> { get }
    
    @MainActor func configure()
    @MainActor func refreshStatus() async
    @MainActor func purchasePro() async throws
    @MainActor func restorePurchases() async throws
    
#if DEBUG
    @MainActor func setDebugProStatus(_ isPro: Bool)
#endif
}
