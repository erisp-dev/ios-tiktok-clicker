import SwiftUI

private struct SpeedPreset: Identifiable {
    let id: String
    let label: String
    let icon: String?
    let intervalMs: Double
    let burst: Int
    let jitterMs: Double
    let isTurbo: Bool

    static let all: [SpeedPreset] = [
        SpeedPreset(id: "human", label: "Human", icon: nil, intervalMs: 120, burst: 1, jitterMs: 18, isTurbo: false),
        SpeedPreset(id: "fast", label: "Fast", icon: nil, intervalMs: 20, burst: 2, jitterMs: 5, isTurbo: false),
        SpeedPreset(id: "hyper", label: "Hyper", icon: "flame.fill", intervalMs: 5, burst: 5, jitterMs: 0, isTurbo: false),
        SpeedPreset(
            id: "turbo",
            label: "Turbo",
            icon: "bolt.fill",
            intervalMs: ClickerDefaults.turboIntervalMs,
            burst: ClickerDefaults.turboBurstCount,
            jitterMs: ClickerDefaults.turboJitterMs,
            isTurbo: true
        )
    ]
}

struct FloatingHUDView: View {
    @ObservedObject var engine: ClickerEngine
    let containerSize: CGSize

    @Namespace private var modeNamespace
    @State private var isCollapsed: Bool = false
    @State private var hudOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var isDraggingHUD: Bool = false

    private let crimson = Color(red: 1.0, green: 0.20, blue: 0.42)
    private let electricCyan = Color(red: 0.0, green: 0.88, blue: 1.0)
    private let turboAmber = Color(red: 1.0, green: 0.56, blue: 0.08)
    private let emerald = Color(red: 0.16, green: 0.86, blue: 0.52)

    var body: some View {
        VStack(spacing: 0) {
            if isCollapsed {
                collapsedPill
            } else {
                expandedDeck
            }
        }
        .background(
            RoundedRectangle(cornerRadius: isCollapsed ? 28 : 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: isCollapsed ? 28 : 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.06, green: 0.07, blue: 0.11).opacity(0.76),
                                    Color(red: 0.04, green: 0.04, blue: 0.07).opacity(0.86)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: isCollapsed ? 28 : 24, style: .continuous)
                .strokeBorder(borderGradient, lineWidth: 1)
        )
        .shadow(
            color: (engine.isRunning ? activeTint : Color.black).opacity(engine.isRunning ? 0.28 : 0.55),
            radius: 20,
            x: 0,
            y: 10
        )
        .offset(clampedOffset)
        .gesture(dragGesture)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isCollapsed)
        .animation(.easeInOut(duration: 0.2), value: engine.isRunning)
        .animation(.easeInOut(duration: 0.2), value: engine.isTurboMode)
    }

    private var activeTint: Color {
        if engine.mode == .scroll { return electricCyan }
        return engine.isTurboMode ? turboAmber : crimson
    }

    private var borderGradient: LinearGradient {
        if engine.isRunning {
            return LinearGradient(
                colors: [activeTint.opacity(0.75), Color.white.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color.white.opacity(0.28), Color.white.opacity(0.07)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Dynamic Island–Inspired Collapsed Pill

    private var collapsedPill: some View {
        HStack(spacing: 10) {
            // Live status indicator
            ZStack {
                if engine.isRunning {
                    Circle()
                        .fill(activeTint.opacity(0.35))
                        .frame(width: 14, height: 14)
                }
                Circle()
                    .fill(engine.isRunning ? activeTint : Color.white.opacity(0.35))
                    .frame(width: 7, height: 7)
            }

            // Play / Stop circular button
            Button {
                Haptics.medium()
                engine.toggleRunning()
            } label: {
                Image(systemName: engine.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: engine.isRunning
                                        ? [crimson, Color(red: 0.85, green: 0.12, blue: 0.26)]
                                        : [emerald, Color(red: 0.06, green: 0.68, blue: 0.44)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .shadow(color: (engine.isRunning ? crimson : emerald).opacity(0.45), radius: 6, x: 0, y: 2)
            }

            // Tabular counter + live CPS
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(engine.actionCount)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                if engine.isRunning && engine.mode == .tap {
                    Text("\(engine.currentCPS)/s")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(activeTint)
                } else {
                    Text(engine.mode.rawValue.uppercased())
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundColor(.white.opacity(0.45))
                }
            }
            .frame(minWidth: 42, alignment: .trailing)

            if engine.isTurboMode {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(turboAmber)
            }

            // Expand button
            Button {
                Haptics.light()
                isCollapsed = false
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Expanded Precision Control Deck

    private var expandedDeck: some View {
        VStack(spacing: 11) {
            // Subtle top drag handle
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 34, height: 3.5)
                .padding(.top, 2)

            // Header bar: Wordmark + Live CPS + Counter + Collapse
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(engine.isRunning ? activeTint : Color.white.opacity(0.35))
                        .frame(width: 7, height: 7)
                        .shadow(color: engine.isRunning ? activeTint : .clear, radius: 4)

                    Text("StreamTap")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }

                if engine.isRunning && engine.mode == .tap {
                    HStack(spacing: 3) {
                        if engine.isTurboMode {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .black))
                        }
                        Text("\(engine.currentCPS) CPS")
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .monospacedDigit()
                    }
                    .foregroundColor(engine.isTurboMode ? .black : .white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(engine.isTurboMode ? turboAmber : emerald.opacity(0.85))
                    )
                    .transition(.scale.combined(with: .opacity))
                }

                Spacer()

                // Counter badge (tap to reset)
                Button {
                    Haptics.light()
                    engine.resetCounter()
                } label: {
                    HStack(spacing: 4) {
                        Text("\(engine.actionCount)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .foregroundColor(.white.opacity(0.95))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.09))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.75))
                    )
                }
                .accessibilityLabel("Reset counter")

                // Minimize button
                Button {
                    Haptics.light()
                    isCollapsed = true
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .accessibilityLabel("Minimize controls")
            }

            // Hero Row: Start/Stop Gradient CTA + Sliding Mode Switcher
            HStack(spacing: 8) {
                Button {
                    Haptics.medium()
                    engine.toggleRunning()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: engine.isRunning ? "stop.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(engine.isRunning ? "Stop" : "Start")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: engine.isRunning
                                        ? [crimson, Color(red: 0.82, green: 0.10, blue: 0.28)]
                                        : [emerald, Color(red: 0.05, green: 0.66, blue: 0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .shadow(color: (engine.isRunning ? crimson : emerald).opacity(0.35), radius: 8, x: 0, y: 3)
                }

                // Glass segmented mode toggle with spring matchedGeometryEffect
                HStack(spacing: 2) {
                    ForEach(ClickerMode.allCases) { mode in
                        let isSelected = engine.mode == mode
                        Button {
                            guard engine.mode != mode else { return }
                            Haptics.light()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                engine.mode = mode
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                            }
                            .foregroundColor(isSelected ? .black : .white.opacity(0.75))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.white)
                                        .matchedGeometryEffect(id: "modePill", in: modeNamespace)
                                }
                            }
                        }
                    }
                }
                .padding(2.5)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.10), lineWidth: 0.75)
                        )
                )
            }

            // One-tap Speed Presets (Tap mode)
            if engine.mode == .tap {
                HStack(spacing: 6) {
                    ForEach(SpeedPreset.all) { preset in
                        let selected = isPresetActive(preset)
                        Button {
                            applyPreset(preset)
                        } label: {
                            HStack(spacing: 3) {
                                if let icon = preset.icon {
                                    Image(systemName: icon)
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                Text(preset.label)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                            }
                            .foregroundColor(
                                selected
                                    ? (preset.isTurbo ? .black : .white)
                                    : (preset.isTurbo ? turboAmber : .white.opacity(0.72))
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        selected
                                            ? (preset.isTurbo ? turboAmber : crimson.opacity(0.9))
                                            : Color.white.opacity(0.07)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(
                                                preset.isTurbo
                                                    ? turboAmber.opacity(selected ? 0.9 : 0.45)
                                                    : Color.white.opacity(selected ? 0.25 : 0.08),
                                                lineWidth: 0.75
                                            )
                                    )
                            )
                        }
                    }
                }
            }

            // Recessed Dark-Glass Slider Well
            VStack(spacing: 8) {
                if engine.mode == .tap {
                    sliderRow(
                        title: "Interval",
                        valueText: "\(Int(engine.tapIntervalMs)) ms",
                        value: $engine.tapIntervalMs,
                        range: ClickerDefaults.minTapIntervalMs...ClickerDefaults.maxTapIntervalMs,
                        step: 1
                    )
                    sliderRow(
                        title: "Burst / Tick",
                        valueText: "\(engine.burstCount)×",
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
                } else {
                    sliderRow(
                        title: "Interval",
                        valueText: "\(Int(engine.scrollIntervalSec)) sec",
                        value: $engine.scrollIntervalSec,
                        range: ClickerDefaults.minScrollIntervalSec...ClickerDefaults.maxScrollIntervalSec,
                        step: 1
                    )
                    sliderRow(
                        title: "Random Jitter",
                        valueText: "+\(Int(engine.scrollJitterSec)) sec",
                        value: $engine.scrollJitterSec,
                        range: ClickerDefaults.minScrollJitterSec...ClickerDefaults.maxScrollJitterSec,
                        step: 1
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.75)
                    )
            )

            // Bottom Utility Dock: Lock, Awake, BG, Web/Mob + Browser Navigation
            HStack(spacing: 4.5) {
                toggleChip(
                    icon: engine.isReticleLocked ? "lock.fill" : "lock.open.fill",
                    label: engine.isReticleLocked ? "Lock" : "Aim",
                    isActive: engine.isReticleLocked,
                    activeColor: Color.white
                ) {
                    Haptics.rigid()
                    engine.isReticleLocked.toggle()
                }

                toggleChip(
                    icon: engine.keepScreenAwake ? "sun.max.fill" : "moon.fill",
                    label: "Awake",
                    isActive: engine.keepScreenAwake,
                    activeColor: Color(red: 1.0, green: 0.84, blue: 0.30)
                ) {
                    Haptics.light()
                    engine.keepScreenAwake.toggle()
                }

                toggleChip(
                    icon: "arrow.triangle.2.circlepath",
                    label: "BG",
                    isActive: engine.runInBackground,
                    activeColor: electricCyan
                ) {
                    Haptics.light()
                    engine.runInBackground.toggle()
                }

                toggleChip(
                    icon: engine.useDesktopMode ? "desktopcomputer" : "iphone",
                    label: engine.useDesktopMode ? "Web" : "Mob",
                    isActive: engine.useDesktopMode,
                    activeColor: Color(red: 0.65, green: 0.55, blue: 1.0)
                ) {
                    Haptics.light()
                    engine.toggleDesktopMode()
                }

                Spacer(minLength: 2)

                iconButton("chevron.left", disabled: !engine.canGoBack) {
                    Haptics.light()
                    engine.goBack()
                }
                iconButton("arrow.clockwise", disabled: false) {
                    Haptics.light()
                    engine.reload()
                }
                iconButton("house.fill", disabled: false) {
                    Haptics.light()
                    engine.goHome()
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: min(334, max(284, containerSize.width - 20)))
    }

    // MARK: - Presets

    private func isPresetActive(_ preset: SpeedPreset) -> Bool {
        if preset.isTurbo {
            return engine.isTurboMode
        }
        return !engine.isTurboMode
            && Int(engine.tapIntervalMs) == Int(preset.intervalMs)
            && engine.burstCount == preset.burst
            && Int(engine.tapJitterMs) == Int(preset.jitterMs)
    }

    private func applyPreset(_ preset: SpeedPreset) {
        if preset.isTurbo {
            Haptics.success()
            if !engine.isTurboMode {
                engine.toggleTurboMode()
            }
        } else {
            Haptics.light()
            engine.isTurboMode = false
            engine.tapIntervalMs = preset.intervalMs
            engine.burstCount = preset.burst
            engine.tapJitterMs = preset.jitterMs
        }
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
                    .foregroundColor(.white.opacity(0.68))
                Spacer()
                Text(valueText)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(.white)
            }
            Slider(value: value, in: range, step: step)
                .tint(activeTint)
        }
    }

    private func toggleChip(
        icon: String,
        label: String,
        isActive: Bool,
        activeColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            }
            .foregroundColor(isActive ? .black : .white.opacity(0.75))
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(isActive ? activeColor : Color.white.opacity(0.08))
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(isActive ? 0.0 : 0.10), lineWidth: 0.75)
                    )
            )
        }
    }

    private func iconButton(_ systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(disabled ? 0.25 : 0.85))
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .overlay(Circle().stroke(Color.white.opacity(0.10), lineWidth: 0.75))
                )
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
