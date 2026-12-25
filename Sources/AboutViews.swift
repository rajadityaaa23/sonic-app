import AppKit
import SwiftUI

/// Where the About section, What's New, and Settings links point.
enum SonicLinks {
    static let portfolio = URL(string: "https://github.com/rajadityaaa23")!
    static let source = URL(string: "https://github.com/rajadityaaa23/sonic-app")!
    static let changes = URL(string: "https://github.com/rajadityaaa23/sonic-app/blob/main/CHANGELOG.md")!
    static let author = "ADITYA RAJ"

    static func open(_ url: URL) { NSWorkspace.shared.open(url) }
}
