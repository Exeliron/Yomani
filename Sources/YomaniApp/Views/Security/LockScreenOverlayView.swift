import SwiftUI

public struct LockScreenOverlayView: View {
    @Bindable var lockManager: AppLockManager
    let palette: YomaniPalette
    let isBlurredOnly: Bool

    public var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            if !isBlurredOnly {
                VStack(spacing: 18) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(palette.accent)

                    Text("Yomani is Locked")
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)

                    Text("Unlock with Touch ID, Apple Watch, or your macOS password.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.secondaryText)

                    if let err = lockManager.lastAuthError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await lockManager.authenticate() }
                    } label: {
                        Label("Unlock Yomani", systemImage: "touchid")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
                .padding(34)
                .background(palette.canvasBackground.opacity(0.95))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.border, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
            }
        }
        .onAppear {
            if !isBlurredOnly {
                Task { await lockManager.authenticate() }
            }
        }
    }
}
