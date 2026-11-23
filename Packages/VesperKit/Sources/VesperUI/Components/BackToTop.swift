import SwiftUI

/// Under a feed header the pill rides the header's lower edge, so the two move as one.
public struct BackToTop: ViewModifier {
    @State private var position = ScrollPosition(edge: .top)
    @State private var away = false
    @Environment(\.accessibilityReduceMotion) private var still

    public func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > geometry.containerSize.height * 1.5
            } action: { _, far in
                withAnimation(still ? nil : Theme.Motion.bouncy) { away = far }
            }
            .overlay(alignment: .top) {
                if away {
                    Pill {
                        withAnimation(still ? nil : Theme.Motion.gentle) {
                            position.scrollTo(edge: .top)
                        }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
    }
}

private struct Pill: View {
    let action: () -> Void
    @Environment(Header.self) private var header: Header?

    var body: some View {
        Button(action: action) {
            Label("Top", systemImage: "arrow.up")
                .font(Theme.Font.meta.weight(.semibold))
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .help("Back to top")
        .padding(.top, Theme.Space.xs)
        .offset(y: -(header?.shift ?? 0))
    }
}

extension View {
    public func backToTop() -> some View {
        modifier(BackToTop())
    }
}
