//
//  PaywallView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 11.12.2026.
//

import SwiftUI

public struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    
    private let purchaseManager: any PurchaseManaging
    public var onDismiss: (() -> Void)?
    
    public init(
        purchaseManager: (any PurchaseManaging)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.purchaseManager = purchaseManager ?? PurchaseManagerFactory.makeDefault()
        self.onDismiss = onDismiss
    }
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: Constants.Spacing.medium) {
                Spacer()
                
                Text("PRO")
                    .font(.appLargeTitle)
                    .foregroundColor(.appTextPrimary)
                
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appBackground)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                        onDismiss?()
                    } label: {
                        Image(systemName: AssetCatalog.Icons.xmark)
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}

#Preview {
    PaywallView()
}
