//
//  SettingsCoordinator.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 30.10.2026.
//

import UIKit
import SwiftUI

public final class SettingsCoordinator: Coordinator, PaywallPresenting {
    public var childCoordinators: [Coordinator] = []
    public var navigationController: UINavigationController
    private let purchaseManager: any PurchaseManaging
    private weak var settingsViewModel: SettingsViewModel?
    
    public init(
        navigationController: UINavigationController,
        purchaseManager: (any PurchaseManaging)? = nil
    ) {
        self.navigationController = navigationController
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
    }
    
    public func start() {
        let settingsVM = SettingsViewModel(purchaseManager: purchaseManager)
        self.settingsViewModel = settingsVM
        let settingsHostingVC = SettingsViewController(viewModel: settingsVM)
        settingsHostingVC.coordinator = self
        navigationController.setViewControllers([settingsHostingVC], animated: false)
    }
    
    public func showPaywall() {
        let paywallView = PaywallView(purchaseManager: purchaseManager) { [weak self] in
            self?.settingsViewModel?.syncProStatus()
        }
        let hostingVC = UIHostingController(rootView: paywallView)
        let appearance = UserDefaultsPreferencesStorage().selectedAppearance
        hostingVC.overrideUserInterfaceStyle = AppTheme.resolved(from: appearance).userInterfaceStyle
        hostingVC.modalPresentationStyle = .fullScreen
        navigationController.present(hostingVC, animated: true)
    }
}
