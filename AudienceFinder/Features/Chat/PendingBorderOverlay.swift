import SwiftUI

/// Animated "spotlight sweeping clockwise" stroke that sits on the perimeter of
/// a rounded rectangle. Used to indicate a pending in-flight chat message.
struct PendingBorderOverlay: View {
    let cornerRadius: CGFloat
    @State private var phase: Double = 0

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(
                AngularGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear,                              location: 0.00),
                        .init(color: .clear,                              location: 0.65),
                        .init(color: Color.accentColor.opacity(0.20),     location: 0.80),
                        .init(color: Color.accentColor,                   location: 0.95),
                        .init(color: Color.accentColor.opacity(0.20),     location: 1.00)
                    ]),
                    center: .center,
                    angle: .degrees(phase)
                ),
                lineWidth: 1.5
            )
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 360
                }
            }
    }
}
