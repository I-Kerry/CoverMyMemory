//
//  SafariView.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 18.12.2026.
//

import SwiftUI
import SafariServices

public struct IdentifiableURL: Identifiable, Sendable, Equatable {
    public let url: URL
    public var id: String { url.absoluteString }
    
    public init(url: URL) {
        self.url = url
    }
}

public struct SafariView: UIViewControllerRepresentable {
    public let url: URL
    
    public init(url: URL) {
        self.url = url
    }
    
    public func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor.appAccent
        return controller
    }
    
    public func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
