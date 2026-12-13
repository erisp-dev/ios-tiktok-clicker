import SwiftUI

struct TargetReticleView: View {
    @ObservedObject var engine: ClickerEngine
    let containerSize: CGSize

    @State private var isPulsing: Bool = false

    private let reticleDiameter: CGFloat = 48

    var body: some View {
        ZStack {
            // Outer ripple ring on each dispatched tap/scroll
            Circle()
                .stroke(accentColor.opacity(isPulsing ? 0.0 : 0.65), lineWidth: 2)
                .frame(width: reticleDiameter, height: reticleDiameter)
                .scaleEffect(isPulsing ? 1.45 : 1.0)
                .animation(.easeOut(duration: 0.22), value: isPulsing)

            // Translucent circular target body (48x48pt)
            Circle()
                .fill(accentColor.opacity(engine.isRunning ? 0.22 : 0.14))
                .frame(width: reticleDiameter, height: reticleDiameter)
                .overlay(
                    Circle()
                        .stroke(
                            accentColor.opacity(engine.isReticleLocked ? 0.95 : 0.8),
                            style: StrokeStyle(
                                lineWidth: 2,
                                dash: engine.isReticleLocked ? [] : [5, 3]
                            )
                        )
                )

            // Crosshair lines
            Rectangle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 14, height: 1.5)
            Rectangle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 1.5, height: 14)

            // Center dot
            Circle()
                .fill(accentColor)
                .frame(width: 6, height: 6)

            // Lock indicator badge
            if engine.isReticleLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .padding(3)
                    .background(Color.black.opacity(0.75), in: Circle())
                    .offset(x: 18, y: -18)
            }
        }
        .frame(width: reticleDiameter, height: reticleDiameter)
        .contentShape(Circle())
        .position(clampedPosition)
        .allowsHitTesting(!engine.isReticleLocked)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !engine.isReticleLocked else { return }
                    let margin = reticleDiameter / 2
                    let maxX = max(margin, containerSize.width - margin)
                    let maxY = max(margin, containerSize.height - margin)
                    engine.reticlePosition = CGPoint(
                        x: min(max(value.location.x, margin), maxX),
                        y: min(max(value.location.y, margin), maxY)
                    )
                }
        )
        .onChange(of: engine.pulseToken) { _ in
            isPulsing = false
            withAnimation(.easeOut(duration: 0.22)) {
                isPulsing = true
            }
        }
    }

    private var accentColor: Color {
        if engine.isRunning {
            return engine.mode == .tap ? Color(red: 1.0, green: 0.22, blue: 0.42) : Color.cyan
        }
        return Color.white
    }

    private var clampedPosition: CGPoint {
        let margin = reticleDiameter / 2
        let maxX = max(margin, containerSize.width - margin)
        let maxY = max(margin, containerSize.height - margin)
        return CGPoint(
            x: min(max(engine.reticlePosition.x, margin), maxX),
            y: min(max(engine.reticlePosition.y, margin), maxY)
        )
    }
}
