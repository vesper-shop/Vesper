import SwiftUI
import VesperUI

struct Splash: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var gathered = false

    var body: some View {
        Backdrop()
            .overlay {
                VStack(spacing: Theme.Space.xl) {
                    Image("Qiye")
                        .resizable()
                        .scaledToFit()
                        .padding(Theme.Space.xxs)
                        .offset(y: gathered ? 4 : 18)
                        .frame(width: 112, height: 112)
                        .background(Theme.lilac.gradient)
                        .clipShape(.rect(cornerRadius: 26))
                        .shadow(color: Theme.shadow.opacity(0.14), radius: 18, y: 10)
                        .scaleEffect(gathered ? 1 : 0.82)
                        .opacity(gathered ? 1 : 0)
                        .animation(still ? nil : .spring(duration: 0.7, bounce: 0.35), value: gathered)
                    VStack(spacing: Theme.Space.md) {
                        Text("Vesper")
                            .font(Theme.Font.display)
                            .tracking(gathered ? 4 : 14)
                            .foregroundStyle(Theme.foreground)
                        Capsule()
                            .fill(Theme.accent)
                            .frame(height: 2)
                            .phaseAnimator(still ? [true] : [false, true]) { line, wide in
                                line.frame(width: wide ? 40 : 12).opacity(wide ? 1 : 0.4)
                            } animation: { _ in
                                .easeInOut(duration: 0.9)
                            }
                    }
                    .opacity(gathered ? 1 : 0)
                    .animation(still ? nil : .smooth(duration: 0.8).delay(0.15), value: gathered)
                }
            }
            .onAppear { gathered = true }
            .accessibilityHidden(true)
    }
}

#Preview {
    Splash()
}
