import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import GoogleSignInSwift
import SwiftUI
import UIKit

struct AuthenticationView: View {
    @State private var isSigningIn = false
    @State private var message: String?

    var body: some View {
        GoogleSignInButton { signIn() }
            .disabled(isSigningIn)
        if isSigningIn {
            ProgressView()
        }
        if let message {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func signIn() {
        message = nil
        guard let clientID = FirebaseApp.app()?.options.clientID, !clientID.isEmpty else {
            message = "Google sign-in hasn’t been configured for this build."
            return
        }

        let callbackScheme = clientID.components(separatedBy: ".").reversed().joined(separator: ".")
        let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        guard urlTypes.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(callbackScheme) == true }) else {
            message = "Google sign-in hasn’t been configured for this build."
            return
        }

        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow
        guard var presenter = window?.rootViewController else {
            message = "Could not open Google sign-in. Please try again."
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }

        isSigningIn = true
        Task {
            defer { isSigningIn = false }
            do {
                GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
                let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
                guard let idToken = result.user.idToken?.tokenString else {
                    GIDSignIn.sharedInstance.signOut()
                    message = "Google did not return an ID token. Please try again."
                    return
                }
                let credential = GoogleAuthProvider.credential(
                    withIDToken: idToken,
                    accessToken: result.user.accessToken.tokenString
                )
                try await Auth.auth().signIn(with: credential)
            } catch {
                GIDSignIn.sharedInstance.signOut()
                let signInError = error as NSError
                if signInError.domain != kGIDSignInErrorDomain ||
                    signInError.code != GIDSignInError.canceled.rawValue {
                    message = error.localizedDescription
                }
            }
        }
    }
}
