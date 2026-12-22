import SwiftUI

enum Theme {
    static let brownPrimary = Color(hex: 0x5D4037)
    static let brownDark = Color(hex: 0x4E342E)
    static let brownAccent = Color(hex: 0x8D6E63)
    static let bgChipInactive = Color(hex: 0xEFE7E0)
    static let bgSearch = Color(hex: 0xF3EAE2)
    static let bgCream = Color(hex: 0xFAF6F2)
    static let surfaceWhite = Color(hex: 0xFFFFFF)
    static let borderSoft = Color(hex: 0xE4D7CD)
    static let textPrimary = Color(hex: 0x3E2723)
    static let textSecondary = Color(hex: 0x7D6359)
    static let errorRed = Color(hex: 0xB3261E)
    static let errorBg = Color(hex: 0xFDECEC)
    static let errorBorder = Color(hex: 0xF3CACA)
    static let successGreen = Color(hex: 0x2E6F40)
    static let divider = Color(hex: 0xE6D9D1)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct OutlinedInputField: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var showPasswordToggle: Bool = false
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .never
    @State private var revealPassword = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 8) {
                Group {
                    if isSecure && !revealPassword {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text)
                    }
                }
                .font(.system(size: 14))
                .foregroundColor(Theme.textPrimary)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(autocapitalization)
                .autocorrectionDisabled(true)

                if showPasswordToggle {
                    Button {
                        revealPassword.toggle()
                    } label: {
                        Image(systemName: revealPassword ? "eye.slash" : "eye")
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textSecondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(Theme.surfaceWhite)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.borderSoft, lineWidth: 1)
            )
            .padding(.top, 7)

            Text(label)
                .font(.system(size: 11))
                .foregroundColor(Theme.textSecondary)
                .padding(.horizontal, 4)
                .background(Theme.surfaceWhite)
                .padding(.leading, 10)
        }
    }
}

struct ToastOverlay: View {
    let message: String?

    var body: some View {
        if let msg = message, !msg.isEmpty {
            VStack {
                Spacer()
                Text(msg)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color(red: 0x3E/255.0, green: 0x27/255.0, blue: 0x23/255.0, opacity: 0.94))
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            .allowsHitTesting(false)
            .zIndex(90)
        }
    }
}
