//
//  MapKitLocationSearchService.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import Foundation
import MapKit

@MainActor
public final class MapKitLocationSearchService: LocationSearching {
    
    private var activeSearch: MKLocalSearch?
    
    public init() {}
    
    public func search(query: String) async throws -> [LocationSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            activeSearch?.cancel()
            activeSearch = nil
            return []
        }
        
        activeSearch?.cancel()
        
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        
        let localSearch = MKLocalSearch(request: request)
        activeSearch = localSearch
        
        let response = try await localSearch.start()
        return response.mapItems.compactMap { item -> LocationSearchResult? in
            let placemark = item.placemark
            let coordinate = placemark.coordinate
            guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
            
            let primaryName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackName = placemark.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = (primaryName?.isEmpty == false ? primaryName : fallbackName) ?? "Selected Location"
            
            let addressComponents = [
                placemark.thoroughfare,
                placemark.subThoroughfare,
                placemark.locality,
                placemark.administrativeArea
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            
            let subtitle: String
            if let formatted = placemark.title?.trimmingCharacters(in: .whitespacesAndNewlines),
               !formatted.isEmpty,
               formatted != resolvedName {
                subtitle = formatted
            } else {
                subtitle = addressComponents.joined(separator: ", ")
            }
            
            return LocationSearchResult(
                name: resolvedName,
                subtitle: subtitle,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        }
    }
}
