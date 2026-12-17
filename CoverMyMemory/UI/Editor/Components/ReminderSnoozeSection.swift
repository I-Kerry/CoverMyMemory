//
//  ReminderSnoozeSection.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 15.12.2026.
//

import SwiftUI

public struct ReminderSnoozeSection: View {
    @Binding public var isSnoozeEnabled: Bool
    @Binding public var interval: SnoozeIntervalOption
    public let isPro: Bool
    public let onLockedTap: () -> Void
    
    public init(
        isSnoozeEnabled: Binding<Bool>,
        interval: Binding<SnoozeIntervalOption>,
        isPro: Bool,
        onLockedTap: @escaping () -> Void
    ) {
        self._isSnoozeEnabled = isSnoozeEnabled
        self._interval = interval
        self.isPro = isPro
        self.onLockedTap = onLockedTap
    }
    
    public var body: some View {
        Section {
            if isPro {
                Toggle(isOn: $isSnoozeEnabled.animation()) {
                    HStack(spacing: Constants.Spacing.xSmall) {
                        Image(systemName: AssetCatalog.Icons.bellBadgeFill)
                            .foregroundColor(.appTextUrgent)
                        Text("Repeat until done")
                            .font(.appSubheadline)
                            .foregroundColor(.appTextPrimary)
                    }
                }
                .tint(.appAccent)
                
                if isSnoozeEnabled {
                    VStack(alignment: .leading, spacing: Constants.Spacing.xSmall) {
                        Text("Repeat Interval")
                            .font(.appCaption)
                            .foregroundColor(.appTextSecondary)
                        
                        Picker("Repeat Interval", selection: $interval) {
                            ForEach(SnoozeIntervalOption.allCases) { option in
                                Text(option.shortTitle).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Button(action: onLockedTap) {
                    HStack(spacing: Constants.Spacing.xSmall) {
                        Image(systemName: AssetCatalog.Icons.lockFill)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        Text("Repeat until done")
                            .font(.appSubheadline)
                            .foregroundColor(.secondary)
                        
                        Text("PRO")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        
                        Spacer()
                        
                        Toggle("Repeat until done", isOn: .constant(false))
                            .labelsHidden()
                            .disabled(true)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Persistent Alerts")
        } footer: {
            Text(footerText)
                .font(.appCaption)
                .foregroundColor(.appTextSecondary)
        }
    }
    
    private var footerText: String {
        if !isPro {
            return "PRO feature: sends Time-Sensitive reminders every \(interval.rawValue) minutes after the deadline until you tap Mark Done."
        }
        return isSnoozeEnabled
            ? "Fires a gentle 1h warning before deadline, then Time-Sensitive alerts every \(interval.rawValue) min until Mark Done is tapped."
            : "Enable to keep receiving Time-Sensitive reminders every few minutes after the deadline passes."
    }
}

#Preview("Pro") {
    @Previewable @State var isSnoozeEnabled = true
    @Previewable @State var interval: SnoozeIntervalOption = .five

    ReminderSnoozeSection(
        isSnoozeEnabled: $isSnoozeEnabled,
        interval: $interval,
        isPro: true,
        onLockedTap: {
            print("Locked tapped")
        }
    )
    .padding()
}

#Preview("Free") {
    @Previewable @State var isSnoozeEnabled = false
    @Previewable @State var interval: SnoozeIntervalOption = .ten
    ReminderSnoozeSection(
        isSnoozeEnabled: $isSnoozeEnabled,
        interval: $interval,
        isPro: false,
        onLockedTap: {
            print("Show paywall")
        }
    )
    .padding()
}
