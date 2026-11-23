import SwiftUI

public struct ToastModifier: ViewModifier {
    @Binding var message: ToastMessage?
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    public func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    HStack(spacing: 14) {
                        Text(message.text)
                            .font(Theme.Font.meta.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(2)
                        if let action = message.action {
                            Button(action.title) {
                                self.message = nil
                                action.perform()
                            }
                            .font(Theme.Font.meta.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .offset(y: drag > 0 ? drag : drag / 4)
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .updating($drag) { value, drag, _ in drag = value.translation.height }
                            .onEnded { value in
                                guard value.translation.height > 24 || value.predictedEndTranslation.height > 80 else { return }
                                withAnimation(Theme.Motion.quick) { self.message = nil }
                            }
                    )
                    .animation(Theme.Motion.bouncy, value: drag == 0)
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.sm)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityElement(children: .combine)
                    .task(id: message.id) {
                        AccessibilityNotification.Announcement(message.text).post()
                        do {
                            try await Task.sleep(for: .seconds(voiceOver && message.action != nil ? 12 : 4))
                        } catch {
                            return
                        }
                        withAnimation(Theme.Motion.quick) { self.message = nil }
                    }
                }
            }
            .animation(Theme.Motion.quick, value: message)
    }
}

extension View {
    public func toast(_ message: Binding<ToastMessage?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}
