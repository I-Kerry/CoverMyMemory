//
//  HomeCoordinator.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 30.10.2026.
//

import UIKit
import SwiftUI

public final class HomeCoordinator: Coordinator, PaywallPresenting {
    public var childCoordinators: [Coordinator] = []
    public var navigationController: UINavigationController
    private let purchaseManager: any PurchaseManaging
    private let geofenceScheduler: GeofenceScheduling
    
    public init(
        navigationController: UINavigationController,
        purchaseManager: (any PurchaseManaging)? = nil,
        geofenceScheduler: GeofenceScheduling? = nil
    ) {
        self.navigationController = navigationController
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
        self.geofenceScheduler = geofenceScheduler ?? CoreLocationGeofenceScheduler()
    }
    
    public func start() {
        let homeVM = HomeViewModel(
            geofenceScheduler: geofenceScheduler,
            purchaseManager: purchaseManager
        )
        let homeVC = HomeViewController(viewModel: homeVM)
        homeVC.coordinator = self
        navigationController.setViewControllers([homeVC], animated: true)
    }
    
    public func showCreateReminder() {
        let homeVC = navigationController.viewControllers.compactMap { $0 as? HomeViewController }.first
        let selectedDate = homeVC?.viewModel?.selectedDate ?? Date()
        
        let editorVM = ReminderEditorViewModel(
            reminderId: nil,
            geofenceScheduler: geofenceScheduler,
            purchaseManager: purchaseManager,
            initialDate: selectedDate
        )
        editorVM.onPaywallRequested = { [weak self] in
            self?.showPaywall()
        }
        
        let editorVC = ReminderEditorViewController(viewModel: editorVM)
        editorVC.onDismissOrSaved = { [weak homeVC] in
            Task { @MainActor [weak homeVC] in
                await homeVC?.viewModel?.loadData()
            }
        }
        
        editorVC.modalPresentationStyle = .pageSheet
        if let sheet = editorVC.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        navigationController.present(editorVC, animated: true)
    }
    
    public func showEditReminder(reminderId: UUID) {
        let homeVC = navigationController.viewControllers.compactMap { $0 as? HomeViewController }.first
        
        let editorVM = ReminderEditorViewModel(
            reminderId: reminderId,
            geofenceScheduler: geofenceScheduler,
            purchaseManager: purchaseManager
        )
        
        editorVM.onPaywallRequested = { [weak self] in
            self?.showPaywall()
        }
        
        let editorVC = ReminderEditorViewController(viewModel: editorVM)
        editorVC.onDismissOrSaved = { [weak homeVC] in
            Task { @MainActor [weak homeVC] in
                await homeVC?.viewModel?.loadData()
            }
        }
        
        editorVC.modalPresentationStyle = .pageSheet
        if let sheet = editorVC.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        navigationController.present(editorVC, animated: true)    }
    
    public func showCameraCompletion(reminderId: UUID) {
        let homeVC = navigationController.viewControllers.compactMap { $0 as? HomeViewController }.first
        let selectedDate = homeVC?.viewModel?.selectedDate ?? Date()
        
        let completionView = CompletionSheetView(
            reminderId: reminderId,
            targetDate: selectedDate,
            geofenceScheduler: geofenceScheduler
        ) { [weak homeVC] in
            Task { @MainActor [weak homeVC] in
                await homeVC?.viewModel?.loadData()
            }
        }
        
        let hostingVC = UIHostingController(rootView: completionView)
        hostingVC.modalPresentationStyle = .pageSheet
        if let sheet = hostingVC.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        navigationController.present(hostingVC, animated: true)
    }
    
    public func showPaywall() {
        let presenter = topMostPresenter(from: navigationController)
        let paywallView = PaywallView(purchaseManager: purchaseManager)
        let hostingVC = UIHostingController(rootView: paywallView)
        let appearance = UserDefaultsPreferencesStorage().selectedAppearance
        hostingVC.overrideUserInterfaceStyle = AppTheme.resolved(from: appearance).userInterfaceStyle
        hostingVC.modalPresentationStyle = .fullScreen
        presenter.present(hostingVC, animated: true)
    }
    
    private func topMostPresenter(from root: UIViewController) -> UIViewController {
        var current = root
        while let presented = current.presentedViewController {
            current = presented
        }
        return current
    }
}
