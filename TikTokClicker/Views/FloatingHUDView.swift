import SwiftUI

struct FloatingHUDView: View {
    @ObservedObject var engine: ClickerEngine
    let containerSize: CGSize

    @State private var isCollapsed: Bool = false
    @State private var hudOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var isDraggingHUD: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            if isCollapsed {
                collapsedPill
            } else {
                expandedPanel
            }
        }
        .background(
            RoundedRectangle(cornerRadius: isCollapsed ? 24 : 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: isCollapsed ? 24 : 20, style: .continuous)
                        .fill(Color.black.opacity(0.45))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: isCollapsed ? 24 : 20, style: .continuous)
                .stroke(
                    engine.isTurboMode && engine.isRunning
                        ? Color.orange.opacity(0.75)
                        : Color.white.opacity(0.18),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
        .offset(clampedOffset)
        .gesture(dragGesture)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isCollapsed)
    }

    // MARK: - Collapsed Pill

    private var collapsedPill: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(engine.isRunning ? (engine.isTurboMode ? Color.orange : Color.green) : Color.gray.opacity(0.7))
                .frame(width: 8, height: 8)

            Button {
                engine.toggleRunning()
            } label: {
                Image(systemName: engine.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        engine.isRunning ? Color.red.opacity(0.85) : Color.green.opacity(0.85),
                        in: Circle()
                    )
            }

            VStack(alignment: .trailing, spacing: 0) {
                Text("\(engine.actionCount)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.95))
                if engine.isRunning && engine.mode == .tap {
                    Text("\(engine.currentCPS)/s")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(engine.isTurboMode ? .orange : .green)
                }
            }
            .frame(minWidth: 34, alignment: .trailing)

            Button {
                isCollapsed = false
            } label: {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Expanded Control Panel

    private var expandedPanel: some View {
        VStack(spacing: 10) {
            // Header bar (drag handle + live CPS + counter + collapse)
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))

                Text("StreamTap")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                if engine.isRunning && engine.mode == .tap {
                    Text("\(engine.currentCPS) CPS")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundColor(engine.isTurboMode ? .black : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            engine.isTurboMode ? Color.orange : Color.green.opacity(0.8),
                            in: Capsule()
                        )
                }

                Spacer()

                // Action counter + reset
                Button {
                    engine.resetCounter()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "number")
                            .font(.system(size: 10, weight: .bold))
                        Text("\(engine.actionCount)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }
                .accessibilityLabel("Reset counter")

                // Collapse HUD
                Button {
                    isCollapsed = true
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(0.75))
                }
                .accessibilityLabel("Minimize controls")
            }

            // Primary controls: Start/Stop + Mode Picker
            HStack(spacing: 8) {
                Button {
                    engine.toggleRunning()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: engine.isRunning ? "stop.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(engine.isRunning ? "Stop" : "Start")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        engine.isRunning ? Color.red.opacity(0.88) : Color.green.opacity(0.85),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }

                // Tap / Scroll mode toggle
                HStack(spacing: 2) {
                    ForEach(ClickerMode.allCases) { mode in
                        Button {
                            engine.mode = mode
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundColor(engine.mode == mode ? .black : .white.opacity(0.8))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                engine.mode == mode ? Color.white : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Speed, Burst & Jitter Sliders
            if engine.mode == .tap {
                VStack(spacing: 6) {
                    sliderRow(
                        title: "Interval",
                        valueText: "\(Int(engine.tapIntervalMs)) ms",
                        value: $engine.tapIntervalMs,
                        range: ClickerDefaults.minTapIntervalMs...ClickerDefaults.maxTapIntervalMs,
                        step: 1
                    )
                    sliderRow(
                        title: "Burst / Tick",
                        valueText: "\(engine.burstCount)x",
                        value: Binding(
                            get: { Double(engine.burstCount) },
                            set: { engine.burstCount = Int($0.rounded()) }
                        ),
                        range: Double(ClickerDefaults.minBurstCount)...Double(ClickerDefaults.maxBurstCount),
                        step: 1
                    )
                    sliderRow(
                        title: "Jitter",
                        valueText: "±\(Int(engine.tapJitterMs)) ms",
                        value: $engine.tapJitterMs,
                        range: ClickerDefaults.minTapJitterMs...ClickerDefaults.maxTapJitterMs,
                        step: 1
                    )
                }
            } else {
                VStack(spacing: 6) {
                    sliderRow(
                        title: "Every",
                        valueText: "\(Int(engine.scrollIntervalSec)) s",
                        value: $engine.scrollIntervalSec,
                        range: ClickerDefaults.minScrollIntervalSec...ClickerDefaults.maxScrollIntervalSec,
                        step: 1
                    )
                    sliderRow(
                        title: "Jitter",
                        valueText: "+\(Int(engine.scrollJitterSec)) s",
                        value: $engine.scrollJitterSec,
                        range: ClickerDefaults.minScrollJitterSec...ClickerDefaults.maxScrollJitterSec,
                        step: 1
                    )
                }
            }

            // Bottom utility row: Turbo, Lock reticle, Keep Awake, Browser nav
            HStack(spacing: 6) {
                toggleChip(
                    icon: "bolt.fill",
                    label: "Turbo",
                    isActive: engine.isTurboMode,
                    activeColor: .orange
                ) {
                    engine.toggleTurboMode()
                }

                toggleChip(
                    icon: engine.isReticleLocked ? "lock.fill" : "lock.open.fill",
                    label: engine.isReticleLocked ? "Lock" : "Free",
                    isActive: engine.isReticleLocked
                ) {
                    engine.isReticleLocked.toggle()
                }

                toggleChip(
                    icon: engine.keepScreenAwake ? "sun.max.fill" : "moon.fill",
                    label: "Awake",
                    isActive: engine.keepScreenAwake
                ) {
                    engine.keepScreenAwake.toggle()
                }

                toggleChip(
                    icon: "arrow.triangle.2.circlepath",
                    label: "BG",
                    isActive: engine.runInBackground,
                    activeColor: .cyan
                ) {
                    engine.runInBackground.toggle()
                }

                Spacer(minLength: 2)

                iconButton("chevron.left", disabled: !engine.canGoBack) {
                    engine.goBack()
                }
                iconButton("arrow.clockwise", disabled: false) {
                    engine.reload()
                }
                iconButton("house.fill", disabled: false) {
                    engine.goHome()
                }
            }
        }
        .padding(12)
        .frame(width: min(320, max(276, containerSize.width - 20)))
    }

    // MARK: - Subcomponents

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
            }
            Slider(value: value, in: range, step: step)
                .tint(
                    engine.isTurboMode
                        ? Color.orange
                        : (engine.mode == .tap ? Color(red: 1.0, green: 0.22, blue: 0.42) : .cyan)
                )
        }
    }

    private func toggleChip(
        icon: String,
        label: String,
        isActive: Bool,
        activeColor: Color = Color.white.opacity(0.92),
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(isActive ? .black : .white.opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                isActive ? activeColor : Color.white.opacity(0.12),
                in: Capsule()
            )
        }
    }

    private func iconButton(_ systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(disabled ? 0.3 : 0.85))
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.10), in: Circle())
        }
        .disabled(disabled)
    }

    // MARK: - Drag Handling

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if !isDraggingHUD {
                    isDraggingHUD = true
                    dragStartOffset = hudOffset
                }
                hudOffset = CGSize(
                    width: dragStartOffset.width + value.translation.width,
                    height: dragStartOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                isDraggingHUD = false
                hudOffset = clampedOffset
            }
    }

    private var clampedOffset: CGSize {
        let maxX = max(40, (containerSize.width - 140) / 2)
        let maxY = max(80, containerSize.height - 220)
        return CGSize(
            width: min(max(hudOffset.width, -maxX), maxX),
            height: min(max(hudOffset.height, -maxY), 20)
        )
    }
}
