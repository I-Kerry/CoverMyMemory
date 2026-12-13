//
//  LocationAlwaysOnboardingView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 13.12.2026.
//

import SwiftUI
import UIKit

public struct LocationAlwaysOnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: Constants.Spacing.large) {
                Spacer()
                
                ZStack {
                    Circle()
                        .fill(Color.appAccent.opacity(0.14))
                        .frame(width: 88, height: 88)
                    
                    Image(systemName: AssetCatalog.Icons.locationFill)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundColor(.appAccent)
                }
                
                VStack(spacing: Constants.Spacing.small) {
                    Text("\"Always\" Location Access Required")
                        .font(.appTitle2)
                        .foregroundColor(.appTextPrimary)
                        .multilineTextAlignment(.center)
                    
                    Text("To notify you right when you arrive at or leave a place—even when CoverMyMemory is closed—iOS requires Location access set to Always.")
                        .font(.appSubheadline)
                        .foregroundColor(.appTextSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Constants.Spacing.large)
                
                VStack(alignment: .leading, spacing: Constants.Spacing.small) {
                    stepRow(number: "1", text: "Tap Open Settings below")
                    stepRow(number: "2", text: "Select Location")
                    stepRow(number: "3", text: "Choose Always")
                }
                .padding(Constants.Spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
                .padding(.horizontal, Constants.Spacing.large)
                
                Spacer()
                
                VStack(spacing: Constants.Spacing.small) {
                    Button {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            openURL(settingsURL)
                        }
                        dismiss()
                    } label: {
                        Text("Open Settings")
                            .font(.appButton)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Constants.Spacing.medium)
                            .background(Color.appAccent)
                            .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.medium, style: .continuous))
                    }
                    
                    Button("Not Now") {
                        dismiss()
                    }
                    .font(.appSubheadline)
                    .foregroundColor(.appTextSecondary)
                    .padding(.vertical, Constants.Spacing.xSmall)
                }
                .padding(.horizontal, Constants.Spacing.large)
                .padding(.bottom, Constants.Spacing.large)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
    
    private func stepRow(number: String, text: String) -> some View {
        HStack(spacing: Constants.Spacing.small) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Color.appAccent)
                .clipShape(Circle())
            
            Text(text)
                .font(.appSubheadline)
                .foregroundColor(.appTextPrimary)
        }
    }
}

#Preview {
    LocationAlwaysOnboardingView()
}
