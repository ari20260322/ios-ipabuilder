import SwiftUI
import UIKit

struct ContentView: View {
    @State private var tapCount: Int = 0

    private let bgColor = Color(red: 0x1C / 255.0, green: 0x15 / 255.0, blue: 0x11 / 255.0)
    private let cardColor = Color(red: 0x2B / 255.0, green: 0x20 / 255.0, blue: 0x1A / 255.0)
    private let accentColor = Color(red: 0xE0 / 255.0, green: 0xA9 / 255.0, blue: 0x6D / 255.0)
    private let textPrimary = Color(red: 0xF5 / 255.0, green: 0xED / 255.0, blue: 0xE6 / 255.0)
    private let textSecondary = Color(red: 0xC4 / 255.0, green: 0xB2 / 255.0, blue: 0xA3 / 255.0)

    private var bundleId: String {
        Bundle.main.bundleIdentifier ?? "unknown"
    }

    private var versionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return "\(short) (build \(build))"
    }

    private var deviceText: String {
        let device = UIDevice.current
        return "\(device.model) / \(device.systemName) \(device.systemVersion)"
    }

    var body: some View {
        ZStack {
            bgColor.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 24)

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(accentColor)

                    VStack(spacing: 6) {
                        Text("IPA 疎通テスト OK")
                            .font(.title.bold())
                            .foregroundStyle(textPrimary)

                        Text("GitHub Actions (unsigned) → Sideloadly")
                            .font(.subheadline)
                            .foregroundStyle(textSecondary)
                    }

                    VStack(spacing: 12) {
                        infoRow(title: "Bundle ID", value: bundleId)
                        Divider().background(textSecondary.opacity(0.25))
                        infoRow(title: "Version", value: versionText)
                        Divider().background(textSecondary.opacity(0.25))
                        infoRow(title: "Device", value: deviceText)
                    }
                    .padding(16)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(spacing: 12) {
                        Text("タップ回数: \(tapCount)")
                            .font(.headline)
                            .foregroundStyle(textPrimary)

                        HStack(spacing: 12) {
                            Button {
                                tapCount += 1
                            } label: {
                                Text("タップテスト")
                                    .font(.headline)
                                    .foregroundStyle(bgColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            Button {
                                tapCount = 0
                            } label: {
                                Text("リセット")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 14)
                                    .background(cardColor)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(accentColor.opacity(0.5), lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 520)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(textSecondary)
                .frame(width: 76, alignment: .leading)

            Text(value)
                .font(.footnote.monospaced())
                .foregroundStyle(textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}
