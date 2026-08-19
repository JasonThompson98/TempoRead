import SwiftUI

extension ReaderTheme {
    var backgroundColor: Color {
        switch self {
        case .system: return Color(uiColor: .systemBackground)
        case .paper: return Color(red: 0.98, green: 0.97, blue: 0.93)
        case .sepia: return Color(red: 0.94, green: 0.88, blue: 0.75)
        case .night: return Color(red: 0.07, green: 0.07, blue: 0.08)
        }
    }

    var foregroundColor: Color {
        switch self {
        case .system: return .primary
        case .paper: return Color(red: 0.16, green: 0.15, blue: 0.13)
        case .sepia: return Color(red: 0.22, green: 0.16, blue: 0.09)
        case .night: return Color(red: 0.88, green: 0.88, blue: 0.9)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .paper, .sepia: return .light
        case .night: return .dark
        }
    }
}
