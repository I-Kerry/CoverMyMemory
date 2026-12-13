//
//  LocationSearching.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 12.12.2026.
//

import Foundation

@MainActor
public protocol LocationSearching: AnyObject, Sendable {
    func search(query: String) async throws -> [LocationSearchResult]
}
