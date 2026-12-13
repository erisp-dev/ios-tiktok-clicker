import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: ClickerEngine

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Full-screen TikTok WebView
                WebViewContainer(engine: engine)
                    .ignoresSafeArea()

                // Draggable 48x48pt Target Reticle
                TargetReticleView(engine: engine, containerSize: geometry.size)

                // Collapsible, draggable dark-glass Floating HUD
                VStack {
                    Spacer()
                    FloatingHUDView(engine: engine, containerSize: geometry.size)
                        .padding(.bottom, max(16, geometry.safeAreaInsets.bottom + 8))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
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
