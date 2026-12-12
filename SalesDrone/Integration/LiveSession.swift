import Foundation
import UIKit
#if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
import FirebaseCore
import FirebaseAuth
import FirebaseAppCheck
import GoogleSignIn

private final class AttestationFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG && targetEnvironment(simulator)
        // Firebase must explicitly authorize this simulator's debug token.
        return AppCheckDebugProvider(app: app)
        #else
        return AppAttestProvider(app: app)
        #endif
    }
}
#endif

@MainActor
protocol SessionAuthenticating {
    func restore() async throws -> LiveProfile?
    func signIn() async throws -> LiveProfile
    func signOut() throws
    func acceptInvitation(_ profile: LiveProfile) async throws -> LiveProfile
    func client(for profile: LiveProfile) throws -> SalesDroneAPI
    func googlePhotoURL(for uid: String) -> URL?
    func handle(_ url: URL) -> Bool
}

@MainActor
final class LiveSession: SessionAuthenticating {
    private var generation = UUID()
    private var origin: URL?
    var isConfigured: Bool { origin != nil }

    func googlePhotoURL(for uid: String) -> URL? {
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        guard isConfigured, let user = Auth.auth().currentUser, user.uid == uid,
              let google = user.providerData.first(where: { $0.providerID == "google.com" }) else { return nil }
        if let signedIn = GIDSignIn.sharedInstance.currentUser, signedIn.userID == google.uid,
           let photo = signedIn.profile?.imageURL(withDimension: 144),
           let url = LiveProfile.Identity.googlePhotoURL(photo.absoluteString) {
            return url
        }
        return LiveProfile.Identity.googlePhotoURL(google.photoURL?.absoluteString)
            ?? LiveProfile.Identity.googlePhotoURL(user.photoURL?.absoluteString)
        #else
        return nil
        #endif
    }

    init(enabled: Bool = true) {
        guard enabled else { return }
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path), options.bundleID == Bundle.main.bundleIdentifier,
              let clientID = options.clientID, !clientID.isEmpty,
              let project = options.projectID,
              project.range(of: "^[a-z0-9][a-z0-9-]+[a-z0-9]$", options: .regularExpression) != nil else { return }
        let callbackScheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        guard types?.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(callbackScheme) == true }) == true else { return }
        if FirebaseApp.app() == nil {
            AppCheck.setAppCheckProviderFactory(AttestationFactory())
            FirebaseApp.configure(options: options)
        }
        guard FirebaseApp.app()?.options.googleAppID == options.googleAppID else { return }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        origin = URL(string: "https://\(project).firebaseapp.com/api/v1")
        #endif
    }

    func signIn() async throws -> LiveProfile {
        guard isConfigured else { throw Self.configurationError }
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var presenter = scene?.keyWindow?.rootViewController else {
            throw APIError(status: 0, code: "NO_WINDOW", message: "Open SalesDrone to continue signing in.")
        }
        while let next = presenter.presentedViewController { presenter = next }
        let attempt = generation
        let google: GIDSignInResult
        do {
            google = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
        } catch let error as NSError where error.domain == kGIDSignInErrorDomain && error.code == GIDSignInError.canceled.rawValue {
            throw CancellationError()
        }
        guard attempt == generation, let token = google.user.idToken?.tokenString else { throw Self.sessionError }
        let credential = GoogleAuthProvider.credential(withIDToken: token, accessToken: google.user.accessToken.tokenString)
        let result = try await Auth.auth().signIn(with: credential)
        guard attempt == generation else { throw CancellationError() }
        return try await loadProfile(uid: result.user.uid)
        #else
        throw Self.configurationError
        #endif
    }

    func restore() async throws -> LiveProfile? {
        guard isConfigured else { return nil }
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        // The initial listener event waits for Firebase to restore credentials from Keychain.
        let uid: String? = await withCheckedContinuation { continuation in
            var handle: AuthStateDidChangeListenerHandle?
            handle = Auth.auth().addStateDidChangeListener { auth, user in
                guard let listener = handle else { return }
                handle = nil
                auth.removeStateDidChangeListener(listener)
                continuation.resume(returning: user?.uid)
            }
        }
        guard let uid else { return nil }
        return try await loadProfile(uid: uid)
        #else
        return nil
        #endif
    }

    func signOut() throws {
        generation = UUID()
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        if isConfigured {
            try Auth.auth().signOut()
            GIDSignIn.sharedInstance.signOut()
        }
        #endif
    }

    @discardableResult func handle(_ url: URL) -> Bool {
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        return isConfigured && GIDSignIn.sharedInstance.handle(url)
        #else
        return false
        #endif
    }

    func client(for profile: LiveProfile) throws -> SalesDroneAPI {
        guard profile.isMember else { throw APIError(status: 403, code: "DEMO_ONLY", message: "Workspace access is required.") }
        return try client(uid: profile.identity.uid)
    }

    func acceptInvitation(_ profile: LiveProfile) async throws -> LiveProfile {
        let api = try client(uid: profile.identity.uid)
        guard let invitation = profile.invitation else { return try await loadProfile(uid: profile.identity.uid) }
        do {
            let _: APIEmpty = try await api.request("/invitations/\(invitation.id)/accept", method: "POST",
                                                    body: [String: String]())
        } catch {
            // An accepted invitation disappears immediately. If the acknowledgement
            // was lost, current membership is the authoritative recovery check.
            if let current = try? await loadProfile(uid: profile.identity.uid), current.isMember { return current }
            throw error
        }
        return try await loadProfile(uid: profile.identity.uid)
    }

    private func loadProfile(uid: String) async throws -> LiveProfile {
        let profile = try await client(uid: uid).profile()
        guard profile.identity.uid == uid else { throw Self.sessionError }
        return profile
    }

    private func client(uid: String) throws -> SalesDroneAPI {
        guard let origin else { throw Self.configurationError }
        #if canImport(FirebaseCore) && canImport(FirebaseAuth) && canImport(FirebaseAppCheck) && canImport(GoogleSignIn)
        guard Auth.auth().currentUser?.uid == uid else { throw Self.sessionError }
        let active = generation
        return SalesDroneAPI(baseURL: origin, validateSession: { [weak self] in
            guard self?.generation == active && Auth.auth().currentUser?.uid == uid else { throw Self.sessionError }
        }) { refresh in
            guard let user = Auth.auth().currentUser, user.uid == uid else { throw Self.sessionError }
            let id = try await user.getIDToken(forcingRefresh: refresh)
            let proof = try await AppCheck.appCheck().token(forcingRefresh: refresh)
            return APIAuthorization(idToken: id, appCheckToken: proof.token)
        }
        #else
        throw Self.configurationError
        #endif
    }

    private static var sessionError: APIError {
        APIError(status: 401, code: "UNAUTHENTICATED", message: "Sign in again to open this workspace.")
    }

    private static var configurationError: APIError {
        APIError(status: 0, code: "SIGN_IN_CONFIG", message: "Google sign-in is awaiting the iOS Firebase configuration. You can try the demo.")
    }
}
