import SwiftUI
import AppKit
import YomaniCore

public struct YomaniPalette: Sendable {
    public let canvasBackground: Color
    public let surfaceBackground: Color
    public let sidebarBackground: Color
    public let border: Color
    public let primaryText: Color
    public let secondaryText: Color
    public let mutedText: Color
    public let accent: Color
    public let warmGold: Color
    public let successGreen: Color
    public let nsCanvasBackground: NSColor
    public let nsPrimaryText: NSColor
    public let nsSecondaryText: NSColor
    public let nsAccent: NSColor
    public let preferredColorScheme: ColorScheme?

    public static func forMode(_ mode: YomaniThemeMode, systemScheme: ColorScheme = .light) -> YomaniPalette {
        let resolved: YomaniThemeMode
        if mode == .system {
            resolved = systemScheme == .dark ? .editorialDark : .warmLight
        } else {
            resolved = mode
        }

        switch resolved {
        case .warmLight, .system:
            return YomaniPalette(
                canvasBackground: Color(hex: "#FAF8F5"),
                surfaceBackground: Color(hex: "#F3EFE9"),
                sidebarBackground: Color(hex: "#EFECE6"),
                border: Color(hex: "#E4DDD3"),
                primaryText: Color(hex: "#231F1D"),
                secondaryText: Color(hex: "#5E554E"),
                mutedText: Color(hex: "#8E837A"),
                accent: Color(hex: "#C66B3D"),
                warmGold: Color(hex: "#D49B3B"),
                successGreen: Color(hex: "#4B8B6F"),
                nsCanvasBackground: NSColor(hex: "#FAF8F5"),
                nsPrimaryText: NSColor(hex: "#231F1D"),
                nsSecondaryText: NSColor(hex: "#7A7067"),
                nsAccent: NSColor(hex: "#C66B3D"),
                preferredColorScheme: mode == .system ? nil : .light
            )
        case .editorialDark:
            return YomaniPalette(
                canvasBackground: Color(hex: "#18181B"),
                surfaceBackground: Color(hex: "#202024"),
                sidebarBackground: Color(hex: "#141417"),
                border: Color(hex: "#2E2E34"),
                primaryText: Color(hex: "#EDEAE4"),
                secondaryText: Color(hex: "#A8A29E"),
                mutedText: Color(hex: "#78716C"),
                accent: Color(hex: "#DF8454"),
                warmGold: Color(hex: "#E5B45B"),
                successGreen: Color(hex: "#62A988"),
                nsCanvasBackground: NSColor(hex: "#18181B"),
                nsPrimaryText: NSColor(hex: "#EDEAE4"),
                nsSecondaryText: NSColor(hex: "#9A948E"),
                nsAccent: NSColor(hex: "#DF8454"),
                preferredColorScheme: .dark
            )
        case .sepiaBook:
            return YomaniPalette(
                canvasBackground: Color(hex: "#F4ECD8"),
                surfaceBackground: Color(hex: "#ECE1C6"),
                sidebarBackground: Color(hex: "#E6D9B8"),
                border: Color(hex: "#D7C6A1"),
                primaryText: Color(hex: "#30241A"),
                secondaryText: Color(hex: "#675442"),
                mutedText: Color(hex: "#8F7A65"),
                accent: Color(hex: "#B55A2D"),
                warmGold: Color(hex: "#C58C2D"),
                successGreen: Color(hex: "#447C61"),
                nsCanvasBackground: NSColor(hex: "#F4ECD8"),
                nsPrimaryText: NSColor(hex: "#30241A"),
                nsSecondaryText: NSColor(hex: "#77624E"),
                nsAccent: NSColor(hex: "#B55A2D"),
                preferredColorScheme: .light
            )
        }
    }

    public static func editorNSFont(family: EditorFontFamily, size: Double, weight: NSFont.Weight = .regular) -> NSFont {
        let cgSize = CGFloat(size)
        switch family {
        case .editorialSerif:
            if let descriptor = NSFontDescriptor.preferredFontDescriptor(forTextStyle: .body)
                .withDesign(.serif)?
                .addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: weight]]),
               let font = NSFont(descriptor: descriptor, size: cgSize) {
                return font
            }
            return NSFont(name: "Iowan Old Style", size: cgSize) ?? NSFont.systemFont(ofSize: cgSize, weight: weight)
        case .cleanSans:
            return NSFont.systemFont(ofSize: cgSize, weight: weight)
        case .studioMono:
            return NSFont.monospacedSystemFont(ofSize: cgSize - 0.5, weight: weight)
        }
    }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (198, 107, 61)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

public extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}
