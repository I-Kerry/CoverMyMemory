//
//  LocationPickerView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 13.12.2026.
//

import SwiftUI
import MapKit
import CoreLocation

public struct LocationPickerView: View {
    @Environment(\.dismiss) private var dismiss
    
    private let searchService: LocationSearching
    @State private var searchQuery: String = ""
    @State private var searchResults: [LocationSearchResult] = []
    @State private var isSearching = false
    @State private var searchErrorMessage: String? = nil
    
    @State private var draftLocation: LocationSearchResult?
    @State private var draftRadius: Double
    @State private var cameraPosition: MapCameraPosition
    
    public let onRequestLocationPermission: (() async -> Void)?
    public let onConfirm: (LocationSearchResult, Double) -> Void
    
    public init(
        initialLocation: LocationSearchResult?,
        initialRadius: Double = Constants.Geofence.defaultRadius,
        searchService: LocationSearching? = nil,
        onRequestLocationPermission: (() async -> Void)? = nil,
        onConfirm: @escaping (LocationSearchResult, Double) -> Void
    ) {
        self.searchService = searchService ?? MapKitLocationSearchService()
        self.onRequestLocationPermission = onRequestLocationPermission
        self.onConfirm = onConfirm
        
        _draftLocation = State(initialValue: initialLocation)
        _draftRadius = State(initialValue: initialRadius)
        
        if let initialLocation {
            let coordinate = CLLocationCoordinate2D(
                latitude: initialLocation.latitude,
                longitude: initialLocation.longitude
            )
            let spanMeters = max(initialRadius * 4.5, 900)
            _cameraPosition = State(initialValue: .region(
                MKCoordinateRegion(
                    center: coordinate,
                    latitudinalMeters: spanMeters,
                    longitudinalMeters: spanMeters
                )
            ))
        } else {
            _cameraPosition = State(initialValue: .userLocation(fallback: .automatic))
        }
    }
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                
                if !searchResults.isEmpty || isSearching || searchErrorMessage != nil {
                    resultsList
                }
                
                mapPreviewSection
                
                bottomControlPanel
            }
            .navigationTitle("Pick Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        if let draftLocation {
                            onConfirm(draftLocation, draftRadius)
                            dismiss()
                        }
                    }
                    .disabled(draftLocation == nil)
                    .fontWeight(.semibold)
                }
            }
            .task {
                await onRequestLocationPermission?()
            }
            .task(id: searchQuery) {
                await performDebouncedSearch(query: searchQuery)
            }
        }
    }
    
    private var searchBar: some View {
        HStack(spacing: Constants.Spacing.xSmall) {
            Image(systemName: AssetCatalog.Icons.magnifyingglass)
                .foregroundColor(.appTextSecondary)
            
            TextField("Search address, store, or place", text: $searchQuery)
                .textInputAutocapitalization(.words)
                .submitLabel(.search)
                .onSubmit {
                    Task { await executeSearch(query: searchQuery) }
                }
            
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                    searchResults = []
                    searchErrorMessage = nil
                } label: {
                    Image(systemName: AssetCatalog.Icons.xmarkCircleFill)
                        .foregroundColor(.appTextSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Constants.Spacing.small)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: Constants.Radius.small, style: .continuous))
        .padding(.horizontal, Constants.Spacing.medium)
        .padding(.vertical, Constants.Spacing.small)
    }
    
    private var resultsList: some View {
        VStack(spacing: 0) {
            if isSearching {
                HStack(spacing: Constants.Spacing.xSmall) {
                    ProgressView()
                    Text("Searching places...")
                        .font(.appCaption)
                        .foregroundColor(.appTextSecondary)
                    Spacer()
                }
                .padding(.horizontal, Constants.Spacing.medium)
                .padding(.vertical, Constants.Spacing.xSmall)
            } else if let searchErrorMessage {
                Text(searchErrorMessage)
                    .font(.appCaption)
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Constants.Spacing.medium)
                    .padding(.vertical, Constants.Spacing.xSmall)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(searchResults) { result in
                            Button {
                                selectSearchResult(result)
                            } label: {
                                HStack(spacing: Constants.Spacing.small) {
                                    Image(systemName: AssetCatalog.Icons.mappinAndEllipse)
                                        .foregroundColor(.appAccent)
                                        .frame(width: 22)
                                    
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.name)
                                            .font(.appSubheadline)
                                            .foregroundColor(.appTextPrimary)
                                            .lineLimit(1)
                                        
                                        if !result.subtitle.isEmpty {
                                            Text(result.subtitle)
                                                .font(.appCaption)
                                                .foregroundColor(.appTextSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    
                                    Spacer()
                                }
                                .padding(.horizontal, Constants.Spacing.medium)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            
                            Divider()
                                .padding(.leading, 48)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
            
            Divider()
        }
        .background(Color(.systemBackground))
    }
    
    private var mapPreviewSection: some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                UserAnnotation()
                
                if let location = draftLocation {
                    let coordinate = CLLocationCoordinate2D(
                        latitude: location.latitude,
                        longitude: location.longitude
                    )
                    Marker(location.name, coordinate: coordinate)
                        .tint(Color.appAccent)
                    
                    MapCircle(center: coordinate, radius: draftRadius)
                        .foregroundStyle(Color.appAccent.opacity(0.2))
                        .stroke(Color.appAccent, lineWidth: 2)
                }
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .onTapGesture { screenPoint in
                if let coordinate = proxy.convert(screenPoint, from: .local) {
                    Task {
                        await selectCoordinateFromMapTap(coordinate)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var bottomControlPanel: some View {
        VStack(alignment: .leading, spacing: Constants.Spacing.small) {
            if let draftLocation {
                HStack(spacing: Constants.Spacing.xSmall) {
                    Image(systemName: AssetCatalog.Icons.locationFill)
                        .foregroundColor(.appAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draftLocation.name)
                            .font(.appSubheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.appTextPrimary)
                            .lineLimit(1)
                        
                        if !draftLocation.subtitle.isEmpty {
                            Text(draftLocation.subtitle)
                                .font(.appCaption)
                                .foregroundColor(.appTextSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
            } else {
                Text("Search for a place above or tap anywhere on the map to drop a pin.")
                    .font(.appCaption)
                    .foregroundColor(.appTextSecondary)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Trigger Radius")
                        .font(.appSubheadline)
                        .foregroundColor(.appTextPrimary)
                    
                    Spacer()
                    
                    Text("\(Int(draftRadius)) m")
                        .font(.appSubheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.appAccent)
                        .monospacedDigit()
                }
                
                Slider(
                    value: $draftRadius,
                    in: Constants.Geofence.minRadius...Constants.Geofence.maxRadius,
                    step: Constants.Geofence.radiusStep
                )
                .tint(.appAccent)
                .onChange(of: draftRadius) { _, _ in
                    if let current = draftLocation {
                        focusCamera(on: current, animated: false)
                    }
                }
            }
        }
        .padding(Constants.Spacing.medium)
        .background(Color(.secondarySystemGroupedBackground))
    }
    
    // MARK: - Search & Selection Actions
    private func performDebouncedSearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            searchErrorMessage = nil
            isSearching = false
            return
        }
        
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        await executeSearch(query: trimmed)
    }
    
    private func executeSearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        isSearching = true
        searchErrorMessage = nil
        
        do {
            let items = try await searchService.search(query: trimmed)
            guard !Task.isCancelled else { return }
            searchResults = items
        } catch is CancellationError {
        } catch {
            searchErrorMessage = "Couldn't search places right now. Try again or tap the map."
        }
        
        isSearching = false
    }
    
    private func selectSearchResult(_ result: LocationSearchResult) {
        draftLocation = result
        searchResults = []
        searchErrorMessage = nil
        focusCamera(on: result, animated: true)
    }
    
    private func selectCoordinateFromMapTap(_ coordinate: CLLocationCoordinate2D) async {
        let fallbackName = String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
        let provisional = LocationSearchResult(
            name: fallbackName,
            subtitle: "Dropped Pin",
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        draftLocation = provisional
        focusCamera(on: provisional, animated: true)
        
        let clLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let placemark = try? await CLGeocoder().reverseGeocodeLocation(clLocation).first {
            let primaryName = placemark.name ?? placemark.thoroughfare ?? placemark.locality ?? fallbackName
            let subtitleParts = [placemark.thoroughfare, placemark.locality, placemark.administrativeArea]
                .compactMap { $0 }
                .filter { !$0.isEmpty && $0 != primaryName }
            let resolved = LocationSearchResult(
                name: primaryName,
                subtitle: subtitleParts.joined(separator: ", "),
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            draftLocation = resolved
        }
    }
    
    private func focusCamera(on location: LocationSearchResult, animated: Bool) {
        let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        let spanMeters = max(draftRadius * 4.5, 900)
        let targetPosition: MapCameraPosition = .region(
            MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: spanMeters,
                longitudinalMeters: spanMeters
            )
        )
        if animated {
            withAnimation(.easeInOut(duration: 0.3)) {
                cameraPosition = targetPosition
            }
        } else {
            cameraPosition = targetPosition
        }
    }
}

#Preview {
    LocationPickerView(initialLocation: nil, initialRadius: 5, searchService: nil, onConfirm: { _,_ in })
}
