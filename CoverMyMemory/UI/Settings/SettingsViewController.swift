//
//  SettingsViewController.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 30.10.2026.
//

import UIKit
import SwiftUI

public final class SettingsViewController: UIHostingController<SettingsView> {
    
    private let settingsViewModel: SettingsViewModel
    
    public weak var coordinator: SettingsCoordinator? {
        didSet {
            rootView.onShowPaywall = { [weak self] in
                self?.coordinator?.showPaywall()
            }
        }
    }
    
    public init(viewModel: SettingsViewModel? = nil) {
        let resolvedViewModel = viewModel ?? SettingsViewModel()
        self.settingsViewModel = resolvedViewModel
        super.init(rootView: SettingsView(viewModel: resolvedViewModel))
        title = "Settings"
        tabBarItem = UITabBarItem(
            title: "Settings",
            image: UIImage(systemName: AssetCatalog.Icons.settings),
            selectedImage: UIImage(systemName: AssetCatalog.Icons.settings)
        )
    }
    
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.navigationBar.prefersLargeTitles = true
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        settingsViewModel.syncProStatus()
    }
}
