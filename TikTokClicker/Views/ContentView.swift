import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: ClickerEngine

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Full-screen TikTok WebView
                WebViewContainer(engine: engine)
                    .ignoresSafeArea()

                // Ultra-thin top loading progress indicator
                if engine.isLoadingPage {
                    VStack {
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.20, blue: 0.42),
                                Color(red: 0.0, green: 0.88, blue: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(height: 2.5)
                        .padding(.top, geometry.safeAreaInsets.top)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // Precision 48x48pt Optical Target Reticle
                TargetReticleView(engine: engine, containerSize: geometry.size)

                // Collapsible, draggable dark-glass Floating HUD
                VStack {
                    Spacer()
                    FloatingHUDView(engine: engine, containerSize: geometry.size)
                        .padding(.bottom, max(16, geometry.safeAreaInsets.bottom + 8))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(.easeInOut(duration: 0.25), value: engine.isLoadingPage)
            .onAppear {
                engine.initializeReticleIfNeeded(in: geometry.size)
            }
            .onChange(of: geometry.size) { newSize in
                engine.initializeReticleIfNeeded(in: newSize)
            }
        }
        .ignoresSafeArea()
    }
}
