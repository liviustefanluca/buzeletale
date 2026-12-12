import SwiftUI

/// Splash on every cold launch, then auth until signed in, then the player app.
struct RootView: View {
    @Environment(AuthSession.self) private var auth
    @State private var splashDone = false

    var body: some View {
        ZStack {
            if !splashDone {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.6)) { splashDone = true }
                }
                .transition(.asymmetric(insertion: .identity, removal: .zoomBlur(scale: 1.8)))
                .zIndex(2)
            } else if auth.isSignedIn {
                PlayerAppView()
                    .transition(.zoomBlur(scale: 0.9))
            } else {
                AuthView()
                    .transition(.zoomBlur(scale: 1.1))
            }
        }
        .background(Theme.background)
        .animation(.spring(response: 0.6, dampingFraction: 0.86), value: auth.isSignedIn)
    }
}

private struct ZoomBlur: ViewModifier {
    var scale: CGFloat
    var blur: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// Scale + blur + fade; `scale` is the size of the view while it is off screen.
    static func zoomBlur(scale: CGFloat) -> AnyTransition {
        .modifier(active: ZoomBlur(scale: scale, blur: 24, opacity: 0),
                  identity: ZoomBlur(scale: 1, blur: 0, opacity: 1))
    }
}
