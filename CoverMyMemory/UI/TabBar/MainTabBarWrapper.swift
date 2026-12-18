//
//  MainTabBarWrapper.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 31.10.2026.
//

import SwiftUI
import UIKit

@MainActor
struct MainTabBarWrapper: UIViewControllerRepresentable {
    @AppStorage(Constants.UserDefaultsKeys.selectedAppearance) private var selectedAppearance = "System"
    private let purchaseManager: any PurchaseManaging
    
    public final class Coordinator {
        let appCoordinator: AppCoordinator
        init(purchaseManager: any PurchaseManaging) {
            self.appCoordinator = AppCoordinator(purchaseManager: purchaseManager)
            appCoordinator.start()
        }
    }
    
    public init(purchaseManager: (any PurchaseManaging)? = nil) {
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
    }
    
    public func makeCoordinator() -> Coordinator {
        Coordinator(purchaseManager: purchaseManager)
    }
    
    func makeUIViewController(context: Context) -> UIViewController {
        let tabBar = context.coordinator.appCoordinator.tabBarController
        applyTheme(to: tabBar)
        return tabBar
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        applyTheme(to: uiViewController)
    }
    
    func applyTheme(to viewController: UIViewController) {
        let style = AppTheme.resolved(from: selectedAppearance).userInterfaceStyle
        viewController.overrideUserInterfaceStyle = style
        viewController.view.window?.overrideUserInterfaceStyle = style
        AppTheme.applyToAllWindows(rawValue: selectedAppearance)
    }
}
