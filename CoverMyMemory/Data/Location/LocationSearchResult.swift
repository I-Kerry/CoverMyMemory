//
//  LocationSearchResult.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import Foundation

public nonisolated struct LocationSearchResult: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let subtitle: String
    public let latitude: Double
    public let longitude: Double
    
    public init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
    }
}
