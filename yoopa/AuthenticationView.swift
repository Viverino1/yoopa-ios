import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import SwiftUI
import UIKit

/// Sign-in screen in the Yoopa style: Live-style glow orb, Unbounded headline, white capsule CTA.
struct AuthenticationView: View {
    @State private var isSigningIn = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            VStack(spacing: 10) {
                Image("YoopaLogoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                    .accessibilityHidden(true)
                Text("yoopa")
                    .font(.unbounded(38, .bold))
                    .tracking(-1.5)
                    .foregroundStyle(.ypText)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach([Color.ypOrange, .ypTeal, .ypPink], id: \.self) { color in
                            Circle().fill(color).frame(width: 6, height: 6)
                        }
                    }
                    .accessibilityHidden(true)
                    Text("phones down, together")
                        .font(.ui(14, .medium))
                        .foregroundStyle(.ypSecondaryText)
                }
            }
            Spacer(minLength: 32)
            VStack(spacing: 10) {
                Text("Hang out for real.")
                    .font(.unbounded(28))
                    .tracking(-0.5)
                    .foregroundStyle(.ypText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("When a friend is within 50 m, Yoopa locks your apps and starts the clock. Color shows up when people do.")
                    .font(.ui(15))
                    .lineSpacing(3)
                    .foregroundStyle(.ypSecondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 32)
            VStack(spacing: 12) {
                Button { signIn() } label: {
                    HStack(spacing: 12) {
                        if isSigningIn {
                            ProgressView()
                        } else {
                            Text("Continue with Google").font(.ui(17, .bold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .tint(.ypOrange)
                .disabled(isSigningIn)
                .accessibilityLabel(isSigningIn ? "Signing in" : "Continue with Google")
                if let message {
                    Text(message)
                        .font(.ui(13))
                        .foregroundStyle(.ypPinkText)
                        .multilineTextAlignment(.center)
                }
                Text("Your friends see your latest location only after you accept their invite.")
                    .font(.ui(12))
                    .foregroundStyle(.ypSecondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, YoopaLayout.horizontalPadding)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ypBackground)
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

#Preview("Sign in") {
    AuthenticationView()
        .preferredColorScheme(.dark)
}
