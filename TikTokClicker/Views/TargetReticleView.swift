import SwiftUI

struct TargetReticleView: View {
    @ObservedObject var engine: ClickerEngine
    let containerSize: CGSize

    @State private var isPulsing: Bool = false
    @State private var isDragging: Bool = false

    private let reticleDiameter: CGFloat = 48

    var body: some View {
        ZStack {
            // Expanding radar ripple on every dispatched action
            Circle()
                .stroke(accentColor.opacity(isPulsing ? 0.0 : 0.7), lineWidth: 2)
                .frame(width: reticleDiameter, height: reticleDiameter)
                .scaleEffect(isPulsing ? 1.55 : 1.0)
                .animation(.easeOut(duration: 0.24), value: isPulsing)

            // Frosted optical sight ring (48x48pt)
            Circle()
                .fill(.ultraThinMaterial.opacity(engine.isRunning ? 0.55 : 0.4))
                .frame(width: reticleDiameter, height: reticleDiameter)
                .overlay(
                    Circle()
                        .fill(accentColor.opacity(engine.isRunning ? 0.18 : 0.08))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    accentColor.opacity(0.95),
                                    accentColor.opacity(0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(
                                lineWidth: isDragging ? 2.5 : 1.8,
                                dash: engine.isReticleLocked ? [] : [6, 3]
                            )
                        )
                )
                .shadow(color: accentColor.opacity(engine.isRunning ? 0.45 : 0.2), radius: 8, x: 0, y: 0)

            // Precision cardinal sight ticks (N/S/E/W)
            ForEach(0..<4, id: \.self) { idx in
                Capsule()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 1.5, height: 7)
                    .offset(y: -15)
                    .rotationEffect(.degrees(Double(idx) * 90))
            }

            // Luminous center core dot
            Circle()
                .fill(accentColor)
                .frame(width: 6.5, height: 6.5)
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.9), lineWidth: 1)
                )

            // Lock micro-badge
            if engine.isReticleLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(3.5)
                    .background(
                        Circle()
                            .fill(Color.black.opacity(0.85))
                            .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.75))
                    )
                    .offset(x: 18, y: -18)
                    .transition(.scale.combined(with: .opacity))
            }

            // Live coordinate readout while dragging
            if isDragging {
                Text("\(Int(clampedPosition.x)) · \(Int(clampedPosition.y))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.82))
                            .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.75))
                    )
                    .offset(y: -38)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .frame(width: reticleDiameter, height: reticleDiameter)
        .scaleEffect(isDragging ? 1.12 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isDragging)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: engine.isReticleLocked)
        .contentShape(Circle())
        .position(clampedPosition)
        .allowsHitTesting(!engine.isReticleLocked)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !engine.isReticleLocked else { return }
                    if !isDragging {
                        isDragging = true
                        Haptics.light()
                    }
                    let margin = reticleDiameter / 2
                    let maxX = max(margin, containerSize.width - margin)
                    let maxY = max(margin, containerSize.height - margin)
                    engine.reticlePosition = CGPoint(
                        x: min(max(value.location.x, margin), maxX),
                        y: min(max(value.location.y, margin), maxY)
                    )
                }
                .onEnded { _ in
                    isDragging = false
                    Haptics.light()
                }
        )
        .onChange(of: engine.pulseToken) { _ in
            isPulsing = false
            withAnimation(.easeOut(duration: 0.24)) {
                isPulsing = true
            }
        }
    }

    private var accentColor: Color {
        if engine.isRunning {
            if engine.mode == .scroll {
                return Color(red: 0.0, green: 0.88, blue: 1.0)
            }
            if engine.isTurboMode {
                return Color(red: 1.0, green: 0.58, blue: 0.08)
            }
            return Color(red: 1.0, green: 0.20, blue: 0.42)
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
