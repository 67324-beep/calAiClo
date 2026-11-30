import SwiftUI
import UIKit

/// Swift mirror of replica/design/tokens.json (light) and tokens.dark.json (dark).
/// Views use these roles, never raw hex values.
enum DS {
    enum Colors {
        static let bg = Color(light: 0xFFFFFF, dark: 0x000000)
        static let surface = Color(light: 0xF4F4F6, dark: 0x1A1A1D)
        static let border = Color(light: 0xE4E4E8, dark: 0x2C2C31)
        static let borderInput = Color(light: 0x8A8A93, dark: 0x7D7D87)
        static let text = Color(light: 0x121214, dark: 0xF5F5F7)
        static let textMuted = Color(light: 0x5F5F68, dark: 0xA1A1AA)
        static let accent = Color(light: 0x121214, dark: 0xF5F5F7)
        static let onAccent = Color(light: 0xFFFFFF, dark: 0x000000)
        static let danger = Color(light: 0xC42B2B, dark: 0xFF6B6B)
        static let success = Color(light: 0x1D7A4A, dark: 0x4CC38A)
        static let protein = Color(light: 0xC2364F, dark: 0xFF6B81)
        static let carbs = Color(light: 0xB45F06, dark: 0xF5A524)
        static let fat = Color(light: 0x2F6BC4, dark: 0x5B9CF5)
        static let ringTrack = Color(light: 0xE4E4E8, dark: 0x2C2C31)
    }

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 10
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
    }

    enum Font {
        static let caption = SwiftUI.Font.system(size: 12, weight: .medium)
        static let footnote = SwiftUI.Font.system(size: 13)
        static let body = SwiftUI.Font.system(size: 16)
        static let headline = SwiftUI.Font.system(size: 17, weight: .semibold)
        static let title = SwiftUI.Font.system(size: 22, weight: .bold)
        static let number = SwiftUI.Font.system(size: 34, weight: .bold, design: .rounded)
        static let display = SwiftUI.Font.system(size: 44, weight: .heavy, design: .rounded)
        static func rounded(_ size: CGFloat, _ weight: SwiftUI.Font.Weight = .semibold) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .rounded)
        }
    }

    enum Motion {
        static let base = Animation.spring(response: 0.35, dampingFraction: 0.85)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
