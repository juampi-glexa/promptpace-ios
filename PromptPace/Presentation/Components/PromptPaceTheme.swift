import SwiftUI
import UIKit

extension Color {
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    static let promptBackground = adaptive(light: 0xF4F0E9, dark: 0x1C211E)
    static let promptSurface = adaptive(light: 0xFFFDFA, dark: 0x262B27)
    static let promptSoft = adaptive(light: 0xEAE0D7, dark: 0x343B35)
    static let promptTextPrimary = adaptive(light: 0x242824, dark: 0xF1EEE6)
    static let promptTextSecondary = adaptive(light: 0x596159, dark: 0xC5CBC2)
    static let promptLine = adaptive(light: 0xD2CFC4, dark: 0x5D645C)
    static let promptAccent = adaptive(light: 0x9B5542, dark: 0xE4A28F)
    static let promptOnAccent = adaptive(light: 0xFFFFFF, dark: 0x1C211E)
    static let promptNight = Color(red: 28 / 255, green: 33 / 255, blue: 30 / 255)
    static let promptNightSurface = Color(red: 38 / 255, green: 43 / 255, blue: 39 / 255)
    static let promptRecordingAccent = Color(red: 228 / 255, green: 162 / 255, blue: 143 / 255)
    static let promptRecordRed = Color(red: 214 / 255, green: 95 / 255, blue: 80 / 255)
}

struct StudioEyebrow: View {
    var color: Color = .promptAccent

    var body: some View {
        Text("studio_eyebrow")
            .font(.system(.caption2, design: .default, weight: .bold))
            .tracking(2.2)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

struct StudioCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.promptSurface, in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.promptLine.opacity(0.7), lineWidth: 1)
            }
    }
}

struct StudioPrimaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                if let systemImage {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
            }
            .font(.system(.body, design: .default, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(Color.promptOnAccent)
            .background(Color.promptAccent, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct PromptRoundIcon: View {
    let systemName: String
    var selected = false
    var size = 48.0

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.4, weight: .medium))
            .foregroundStyle(selected ? Color.promptNight : .white)
            .frame(width: size, height: size)
            .background(selected ? Color.white : Color.promptNightSurface.opacity(0.92), in: RoundedRectangle(cornerRadius: 14))
    }
}

extension View {
    func promptScreen() -> some View {
        toolbar(.hidden, for: .navigationBar)
            .background(Color.promptBackground)
    }
}
