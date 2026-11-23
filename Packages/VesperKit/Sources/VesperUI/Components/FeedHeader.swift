import SwiftUI

/// Its room in the layout never changes while it slides, so the feed never jumps.
public struct FeedHeader<Actions: View, Accessory: View>: ViewModifier {
    let header: Header
    let title: Text
    let pinned: Bool
    let actions: Actions
    let accessory: Accessory
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    public func body(content: Content) -> some View {
        #if os(iOS)
        content
            .navigationTitle(title)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .safeAreaPadding(.top, header.height)
            .overlay(alignment: .top) {
                Bar(header: header, title: title, actions: actions, accessory: accessory)
            }
            .overlay(alignment: .top) {
                Color.clear
                    .frame(height: 0)
                    .background(Theme.background.ignoresSafeArea(edges: .top))
            }
            .environment(header)
            .onChange(of: pinned || voiceOver, initial: true) { _, held in
                header.held = held
                if held {
                    withAnimation(Theme.Motion.quick) { header.shift = 0 }
                }
            }
        #else
        content
            .navigationTitle(title)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) { actions }
            }
            .safeAreaBar(edge: .top) { accessory }
        #endif
    }
}

#if os(iOS)
private struct Bar<Actions: View, Accessory: View>: View {
    let header: Header
    let title: Text
    let actions: Actions
    let accessory: Accessory

    var body: some View {
        VStack(spacing: 0) {
            title
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 104)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(alignment: .trailing) {
                    GlassEffectContainer(spacing: Theme.Space.xs) {
                        HStack(spacing: Theme.Space.xs) { actions }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .padding(.horizontal)
                }
            accessory
        }
        .background {
            VStack(spacing: 0) {
                Theme.background
                LinearGradient(colors: [Theme.background, Theme.background.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Theme.Space.md)
            }
            .padding(.bottom, -Theme.Space.md)
            .ignoresSafeArea(edges: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header.height = $0 }
        .offset(y: -header.shift)
        .opacity(1 - header.progress)
    }
}
#endif

/// The rubber band at either end is left alone, so a bounce never tugs the header.
public struct Retracts: ViewModifier {
    let header: Header

    public func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollEdgeEffectHidden(true, for: .top)
            .onScrollGeometryChange(for: ScrollTravel.self) { geometry in
                ScrollTravel(
                    offset: geometry.contentOffset.y,
                    depth: geometry.contentOffset.y + geometry.contentInsets.top,
                    overscrolled: geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom > geometry.contentSize.height
                )
            } action: { old, new in
                guard !header.held else { return }
                if new.depth <= 0 {
                    header.shift = 0
                } else if !old.overscrolled && !new.overscrolled {
                    header.shift = min(max(header.shift + new.offset - old.offset, 0), header.height)
                }
            }
            .onScrollPhaseChange { _, phase, context in
                guard phase == .idle, !header.held else { return }
                let depth = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                let away = header.shift > header.height / 2 && depth > header.height
                withAnimation(Theme.Motion.quick) { header.shift = away ? header.height : 0 }
            }
            .onDisappear { header.shift = 0 }
        #else
        content
        #endif
    }
}

extension View {
    public func header<Actions: View, Accessory: View>(
        _ header: Header,
        title: Text,
        pinned: Bool = false,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        modifier(FeedHeader(header: header, title: title, pinned: pinned, actions: actions(), accessory: accessory()))
    }

    /// Apply to the feed's scroll view.
    public func retracts(_ header: Header) -> some View {
        modifier(Retracts(header: header))
    }
}
