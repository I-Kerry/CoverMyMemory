//
//  ReminderLocationSection.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import SwiftUI
import MapKit

private enum GeofenceWeekdayOption: Int, CaseIterable, Identifiable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    
    var id: Int { rawValue }
    
    var shortLabel: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }
}

public struct ReminderLocationSection: View {
    public let selectedLocation: LocationSearchResult?
    @Binding public var radius: Double
    @Binding public var triggerEvent: LocationTriggerEvent
    @Binding public var repeatType: GeofenceRepeatType
    public let selectedWeekdays: [Int]
    public let statusHint: String?
    public let onSelectLocation: () -> Void
    public let onToggleWeekday: (Int) -> Void
    
    public init(
        selectedLocation: LocationSearchResult?,
        radius: Binding<Double>,
        triggerEvent: Binding<LocationTriggerEvent>,
        repeatType: Binding<GeofenceRepeatType>,
        selectedWeekdays: [Int],
        statusHint: String?,
        onSelectLocation: @escaping () -> Void,
        onToggleWeekday: @escaping (Int) -> Void
    ) {
        self.selectedLocation = selectedLocation
        self._radius = radius
        self._triggerEvent = triggerEvent
        self._repeatType = repeatType
        self.selectedWeekdays = selectedWeekdays
        self.statusHint = statusHint
        self.onSelectLocation = onSelectLocation
        self.onToggleWeekday = onToggleWeekday
    }
    
    public var body: some View {
        Group {
            locationDetailsSection
            repeatSection
        }
    }
    
    private var locationDetailsSection: some View {
        Section {
            Button(action: onSelectLocation) {
                HStack(spacing: Constants.Spacing.small) {
                    Image(systemName: AssetCatalog.Icons.mappinAndEllipse)
                        .font(.title3)
                        .foregroundColor(.appAccent)
                        .frame(width: 28)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedLocation?.name ?? "Choose Location")
                            .font(.appSubheadline)
                            .foregroundColor(selectedLocation == nil ? .appAccent : .appTextPrimary)
                            .lineLimit(1)
                        
                        if let subtitle = selectedLocation?.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.appCaption)
                                .foregroundColor(.appTextSecondary)
                                .lineLimit(1)
                        } else if selectedLocation == nil {
                            Text("Search address or pick on map")
                                .font(.appCaption)
                                .foregroundColor(.appTextSecondary)
                        }
                    }
                    
                    Spacer()
                    
                    Image(systemName: AssetCatalog.Icons.chevronRight)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.appTextSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            if let location = selectedLocation {
                miniMapPreview(for: location)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            
            VStack(alignment: .leading, spacing: Constants.Spacing.xSmall) {
                HStack {
                    Text("Radius")
                        .font(.appSubheadline)
                        .foregroundColor(.appTextPrimary)
                    
                    Spacer()
                    
                    Text("\(Int(radius)) m")
                        .font(.appSubheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.appAccent)
                        .monospacedDigit()
                }
                
                Slider(
                    value: $radius,
                    in: Constants.Geofence.minRadius...Constants.Geofence.maxRadius,
                    step: Constants.Geofence.radiusStep
                )
                .tint(.appAccent)
            }
            .padding(.vertical, 2)
            
            Picker("Trigger", selection: $triggerEvent) {
                ForEach(LocationTriggerEvent.allCases) { event in
                    Text(event.displayTitle).tag(event)
                }
            }
            .pickerStyle(.segmented)
            
            if let statusHint {
                HStack(alignment: .top, spacing: Constants.Spacing.xSmall) {
                    Image(systemName: AssetCatalog.Icons.exclamationmarkTriangleFill)
                        .foregroundColor(.orange)
                        .font(.subheadline)
                        .padding(.top, 1)
                    
                    Text(statusHint)
                        .font(.appCaption)
                        .foregroundColor(.appTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Constants.Spacing.small)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.small, style: .continuous))
            }
        } header: {
            Text("Location Trigger")
        } footer: {
            Text("Triggers once per zone event even when the app is closed. Re-arms automatically based on your repeat rule.")
                .font(.appCaption)
                .foregroundColor(.appTextSecondary)
        }
    }
    
    private var repeatSection: some View {
        Section {
            Picker("Repeat", selection: $repeatType.animation()) {
                ForEach(GeofenceRepeatType.allCases) { option in
                    Text(option.displayTitle).tag(option)
                }
            }
            .pickerStyle(.segmented)
            
            if repeatType == .specificDays {
                HStack(spacing: 6) {
                    ForEach(GeofenceWeekdayOption.allCases) { weekday in
                        let isSelected = selectedWeekdays.contains(weekday.id)
                        Button {
                            onToggleWeekday(weekday.id)
                        } label: {
                            Text(weekday.shortLabel)
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(isSelected ? Color.appAccent : Color(.secondarySystemFill))
                                .foregroundColor(isSelected ? .white : .appTextPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Repeat")
        } footer: {
            Text(repeatFooterText)
                .font(.appCaption)
                .foregroundColor(.appTextSecondary)
        }
    }
    
    private var repeatFooterText: String {
        switch repeatType {
        case .never:
            return "Fires once and moves to completed history once checked off."
        case .always:
            return "Remains in Today and re-arms every day you haven't completed it."
        case .specificDays:
            return selectedWeekdays.isEmpty
                ? "Select one or more days when this location reminder should be active."
                : "Appears in Today and monitors this location only on selected weekdays."
        }
    }
    
    private func miniMapPreview(for location: LocationSearchResult) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        let spanMeters = max(radius * 4.5, 650)
        let region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: spanMeters,
            longitudinalMeters: spanMeters
        )
        
        return Map(position: .constant(.region(region)), interactionModes: []) {
            Marker(location.name, coordinate: coordinate)
                .tint(Color.appAccent)
            MapCircle(center: coordinate, radius: radius)
                .foregroundStyle(Color.appAccent.opacity(0.18))
                .stroke(Color.appAccent, lineWidth: 2)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.small, style: .continuous))
        .onTapGesture {
            onSelectLocation()
        }
    }
}

#Preview {
    @Previewable @State var radius: Double = 250.0
    @Previewable @State var triggerEvent: LocationTriggerEvent = .depart
    @Previewable @State var repeatType: GeofenceRepeatType = .always

    ReminderLocationSection(
        selectedLocation: LocationSearchResult(name: "Check", latitude: 5.5, longitude: 6.2),
        radius: $radius,
        triggerEvent: $triggerEvent,
        repeatType: $repeatType,
        selectedWeekdays: [1, 2, 3],
        statusHint: "Notification will be at work in a certain area",
        onSelectLocation: {
            print("Choose the location")
        },
        onToggleWeekday: { day in
            print("Switch a day: \(day)")
        }
    )
}

#Preview {
    @Previewable @State var radius: Double = 250.0
    @Previewable @State var triggerEvent: LocationTriggerEvent = .depart
    @Previewable @State var repeatType: GeofenceRepeatType = .always

    ReminderLocationSection(
        selectedLocation: nil,
        radius: $radius,
        triggerEvent: $triggerEvent,
        repeatType: $repeatType,
        selectedWeekdays: [1, 2, 3],
        statusHint: "Notification will be at work in a certain area",
        onSelectLocation: {
            print("Choose the location")
        },
        onToggleWeekday: { day in
            print("Switch a day: \(day)")
        }
    )
}
