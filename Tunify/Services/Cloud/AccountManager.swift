import Foundation
import UIKit
import GoogleSignIn

struct UserProfile: Codable, Equatable {
    var id: String
    var name: String
    var givenName: String
    var email: String

    /// Inicial para el avatar circular.
    var initial: String {
        let source = [givenName, name, email].first { !$0.trimmed.isEmpty } ?? "T"
        return String(source.trimmed.prefix(1)).uppercased()
    }

    /// Nombre corto para "Hecho para …".
    var shortName: String {
        let n = givenName.trimmed
        if !n.isEmpty { return n }
        return name.trimmed.split(separator: " ").first.map(String.init) ?? email
    }
}

enum AuthState: Equatable {
    case checking, signedOut, signingIn, signedIn
}

enum AuthError: LocalizedError {
    case notConfigured
    case notSignedIn
    case noWindow
    case unknown

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Falta configurar Google Sign-In: pon tu Client ID y el esquema URL en project.yml (mira la guía)."
        case .notSignedIn: return "No hay una sesión de Google activa."
        case .noWindow: return "No se pudo abrir la ventana de inicio de sesión."
        case .unknown: return "Ocurrió un error desconocido al iniciar sesión."
        }
    }
}

/// Inicio de sesión con Google (SDK oficial GoogleSignIn). Pide además el permiso
/// drive.appdata: una carpeta oculta y privada de la app en el Drive del usuario.
final class AccountManager: ObservableObject {
    static let driveScope = "https://www.googleapis.com/auth/drive.appdata"
    private static let profileKey = "tunify.profile"

    @Published private(set) var state: AuthState = .checking
    @Published private(set) var profile: UserProfile? = nil
    @Published var errorMessage: String? = nil
    @Published private(set) var driveGranted = true

    /// Client ID leído de Info.plist (GIDClientID); nil si sigue con el valor de ejemplo.
    static var clientID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              id.hasSuffix(".apps.googleusercontent.com"), !id.contains("REEMPLAZA") else { return nil }
        return id
    }

    /// El esquema URL inverso debe estar registrado o el SDK se cierra con una excepción.
    static var isConfigured: Bool {
        guard let id = clientID else { return false }
        let reversed = "com.googleusercontent.apps." + id.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return types.contains { ($0["CFBundleURLSchemes"] as? [String] ?? []).contains(reversed) }
    }

    init() {
        if let id = AccountManager.clientID {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: id)
        }
        let stored = AccountManager.loadStoredProfile()
        guard AccountManager.isConfigured else {
            state = .signedOut
            return
        }
        if GIDSignIn.sharedInstance.hasPreviousSignIn() {
            if let stored = stored {
                // Arranque sin internet: se confía en la sesión guardada.
                profile = stored
                state = .signedIn
            }
            restore()
        } else {
            state = .signedOut
        }
    }

    // MARK: - Sesión

    private func restore() {
        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let user = user {
                    self.adopt(user)
                } else if let error = error {
                    let ns = error as NSError
                    let noAuth = ns.domain == kGIDSignInErrorDomain && ns.code == GIDSignInError.hasNoAuthInKeychain.rawValue
                    if noAuth || self.profile == nil { self.dropSession() }
                    // Otros errores (sin red): se mantiene la sesión local.
                }
            }
        }
    }

    func signIn() {
        errorMessage = nil
        guard AccountManager.isConfigured else {
            errorMessage = AuthError.notConfigured.localizedDescription
            return
        }
        guard let presenter = AccountManager.topViewController() else {
            errorMessage = AuthError.noWindow.localizedDescription
            return
        }
        state = .signingIn
        GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: nil,
                                        additionalScopes: [AccountManager.driveScope]) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let user = result?.user {
                    self.adopt(user)
                    return
                }
                self.state = .signedOut
                if let error = error {
                    let ns = error as NSError
                    if ns.domain == kGIDSignInErrorDomain && ns.code == GIDSignInError.canceled.rawValue { return }
                    self.errorMessage = "No se pudo iniciar sesión: \(error.localizedDescription)"
                } else {
                    self.errorMessage = AuthError.unknown.localizedDescription
                }
            }
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        dropSession()
    }

    private func dropSession() {
        UserDefaults.standard.removeObject(forKey: AccountManager.profileKey)
        profile = nil
        state = .signedOut
    }

    private func adopt(_ user: GIDGoogleUser) {
        let email = user.profile?.email ?? ""
        let name = user.profile?.name ?? email
        let new = UserProfile(id: user.userID ?? email, name: name,
                              givenName: user.profile?.givenName ?? "", email: email)
        if let data = try? JSONEncoder().encode(new) {
            UserDefaults.standard.set(data, forKey: AccountManager.profileKey)
        }
        driveGranted = user.grantedScopes?.contains(AccountManager.driveScope) ?? false
        if profile != new { profile = new }
        state = .signedIn
    }

    private static func loadStoredProfile() -> UserProfile? {
        guard let data = UserDefaults.standard.data(forKey: profileKey) else { return nil }
        return try? JSONDecoder().decode(UserProfile.self, from: data)
    }

    // MARK: - Drive

    /// Token de acceso vigente para llamar a la API de Drive.
    func accessToken() async throws -> String {
        guard let user = GIDSignIn.sharedInstance.currentUser else { throw AuthError.notSignedIn }
        let fresh: GIDGoogleUser = try await withCheckedThrowingContinuation { cont in
            user.refreshTokensIfNeeded { refreshed, error in
                if let refreshed = refreshed {
                    cont.resume(returning: refreshed)
                } else {
                    cont.resume(throwing: error ?? AuthError.unknown)
                }
            }
        }
        return fresh.accessToken.tokenString
    }

    /// Si el usuario desmarcó el permiso de Drive en la pantalla de Google, se vuelve a pedir.
    func grantDriveAccess() {
        guard let user = GIDSignIn.sharedInstance.currentUser,
              let presenter = AccountManager.topViewController() else { return }
        user.addScopes([AccountManager.driveScope], presenting: presenter) { [weak self] result, error in
            DispatchQueue.main.async {
                if let user = result?.user {
                    self?.adopt(user)
                } else if let error = error {
                    self?.errorMessage = "No se pudo conceder el acceso a Drive: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Utilidades

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
