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
    
    public init(navigationController: UINavigationController, purchaseManager: (any PurchaseManaging)? = nil) {
        self.navigationController = navigationController
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
    }
    
    public func start() {
        let settingsHostingVC = SettingsViewController()
        settingsHostingVC.coordinator = self
        navigationController.setViewControllers([settingsHostingVC], animated: false)
    }
    
    public func showPaywall() {
        let paywallView = PaywallView(purchaseManager: purchaseManager)
        let hostingVC = UIHostingController(rootView: paywallView)
        hostingVC.modalPresentationStyle = .fullScreen
//        if let sheet = hostingVC.sheetPresentationController {
//            sheet.detents = [.large()]
//            sheet.prefersGrabberVisible = true
//        }
        navigationController.present(hostingVC, animated: true)
    }
}
