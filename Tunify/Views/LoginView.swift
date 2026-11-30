import SwiftUI

/// Pantalla de bienvenida: inicio de sesión con Google.
struct LoginView: View {
    @EnvironmentObject var account: AccountManager

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            LinearGradient(colors: [Color(hex: 0x1E5C3A).opacity(0.75), Color.clear],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle().fill(Theme.accent).frame(width: 96, height: 96)
                    Image(systemName: "music.note")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(.black)
                }
                Text("Tunify")
                    .font(.system(size: 38, weight: .heavy))
                    .foregroundColor(.white)
                    .padding(.top, 20)
                Text("Tu música, tu biblioteca y tus recomendaciones. Inicia sesión para guardar todo en tu cuenta.")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                    .padding(.top, 10)
                Spacer()

                if let message = account.errorMessage {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.bottom, 12)
                }

                Button {
                    Haptics.tap()
                    account.signIn()
                } label: {
                    HStack(spacing: 12) {
                        if account.state == .signingIn {
                            ProgressView().tint(.black)
                        } else {
                            Text("G")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(Color(hex: 0x4285F4))
                                .frame(width: 26, height: 26)
                                .background(Color.white)
                                .clipShape(Circle())
                        }
                        Text(account.state == .signingIn ? "Conectando…" : "Continuar con Google")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Color.white)
                    .clipShape(Capsule())
                }
                .disabled(account.state == .signingIn)
                .padding(.horizontal, 32)

                Text("Tus favoritos, listas, historial y recomendaciones se guardan en una carpeta privada de la app en tu Google Drive. Nadie más puede verla.")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Avatar circular con la inicial del nombre de la cuenta de Google.
struct UserAvatar: View {
    @EnvironmentObject var account: AccountManager
    var size: CGFloat = 36

    var body: some View {
        Circle()
            .fill(Theme.accent)
            .frame(width: size, height: size)
            .overlay(
                Text(account.profile?.initial ?? "T")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundColor(.black)
            )
    }
}

/// Estado vacío reutilizable (cuenta nueva, listas sin elementos...).
struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundColor(Theme.textSecondary)
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .padding(.vertical, 36)
    }
}
