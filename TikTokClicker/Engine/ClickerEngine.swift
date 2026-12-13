import Combine
import Foundation
import UIKit
import WebKit

@MainActor
final class ClickerEngine: ObservableObject {
    // MARK: - Published State

    @Published var isRunning: Bool = false
    @Published var mode: ClickerMode = .tap {
        didSet {
            guard oldValue != mode, isRunning else { return }
            stopInternalLoops()
            startActiveLoop()
        }
    }

    /// Tap interval in milliseconds (1ms – 2000ms).
    @Published var tapIntervalMs: Double = ClickerDefaults.defaultTapIntervalMs {
        didSet {
            if isTurboMode && tapIntervalMs != ClickerDefaults.turboIntervalMs {
                isTurboMode = false
            }
            pushTapConfigIfRunning()
        }
    }

    /// Random jitter added to tap interval in milliseconds (0ms – 30ms).
    @Published var tapJitterMs: Double = ClickerDefaults.defaultTapJitterMs {
        didSet {
            if isTurboMode && tapJitterMs != ClickerDefaults.turboJitterMs {
                isTurboMode = false
            }
            pushTapConfigIfRunning()
        }
    }

    /// Number of taps dispatched per tick (1x – 10x) for ultra-high CPS.
    @Published var burstCount: Int = ClickerDefaults.defaultBurstCount {
        didSet {
            if isTurboMode && burstCount != ClickerDefaults.turboBurstCount {
                isTurboMode = false
            }
            pushTapConfigIfRunning()
        }
    }

    /// One-tap max-speed Turbo preset (1ms interval, 0ms jitter, 10x burst).
    @Published var isTurboMode: Bool = false

    /// Auto-scroll interval in seconds (3s – 60s).
    @Published var scrollIntervalSec: Double = ClickerDefaults.defaultScrollIntervalSec

    /// Random jitter added to scroll interval in seconds (0s – 5s).
    @Published var scrollJitterSec: Double = ClickerDefaults.defaultScrollJitterSec

    /// Target reticle position in screen points (matches WKWebView viewport coordinates).
    @Published var reticlePosition: CGPoint = CGPoint(x: 200, y: 420) {
        didSet {
            pushTapConfigIfRunning()
        }
    }
    @Published var hasInitializedReticle: Bool = false

    /// Locks the reticle against accidental drags while active.
    @Published var isReticleLocked: Bool = false

    /// Keeps screen awake via UIApplication.shared.isIdleTimerDisabled while running.
    @Published var keepScreenAwake: Bool = true {
        didSet {
            updateIdleTimer()
        }
    }

    /// Keeps the clicker running when switching to other apps via silent audio keepalive.
    @Published var runInBackground: Bool = true {
        didSet {
            updateBackgroundKeepAlive()
        }
    }

    /// Total dispatched actions (taps or scrolls) in the current session.
    @Published var actionCount: Int = 0

    /// Live measured clicks/actions per second.
    @Published var currentCPS: Int = 0

    /// Incremented to animate a pulse on the reticle (throttled for smooth 60/120fps).
    @Published var pulseToken: Int = 0

    /// WebView navigation status.
    @Published var isLoadingPage: Bool = false
    @Published var canGoBack: Bool = false

    // MARK: - Internal References

    weak var webView: WKWebView?
    private let backgroundKeepAlive = BackgroundKeepAlive()
    private var scheduledScrollWorkItem: DispatchWorkItem?
    private var savedNormalIntervalMs: Double = ClickerDefaults.defaultTapIntervalMs
    private var savedNormalJitterMs: Double = ClickerDefaults.defaultTapJitterMs
    private var savedNormalBurstCount: Int = ClickerDefaults.defaultBurstCount
    private var lastConfigPushTime: CFAbsoluteTime = 0

    // Rolling CPS tracker (1-second window)
    private var recentTapBatches: [(timestamp: CFAbsoluteTime, count: Int)] = []

    // MARK: - Lifecycle & Control

    func initializeReticleIfNeeded(in size: CGSize) {
        guard !hasInitializedReticle, size.width > 0, size.height > 0 else { return }
        reticlePosition = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        hasInitializedReticle = true
    }

    func toggleTurboMode() {
        if isTurboMode {
            isTurboMode = false
            tapIntervalMs = savedNormalIntervalMs
            tapJitterMs = savedNormalJitterMs
            burstCount = savedNormalBurstCount
        } else {
            savedNormalIntervalMs = tapIntervalMs
            savedNormalJitterMs = tapJitterMs
            savedNormalBurstCount = burstCount
            mode = .tap
            tapIntervalMs = ClickerDefaults.turboIntervalMs
            tapJitterMs = ClickerDefaults.turboJitterMs
            burstCount = ClickerDefaults.turboBurstCount
            isTurboMode = true
        }
        pushTapConfigIfRunning(force: true)
    }

    func toggleRunning() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        recentTapBatches.removeAll()
        currentCPS = 0
        updateIdleTimer()
        updateBackgroundKeepAlive()
        startActiveLoop()
    }

    func stop() {
        stopInternalLoops()
        isRunning = false
        currentCPS = 0
        recentTapBatches.removeAll()
        updateIdleTimer()
        updateBackgroundKeepAlive()
    }

    func resetCounter() {
        actionCount = 0
        currentCPS = 0
        recentTapBatches.removeAll()
    }

    func handleAppBackgrounded() {
        if isRunning && !runInBackground {
            stop()
        }
    }

    /// Re-attaches the in-page high-speed tap loop if navigation finishes while running.
    func handleWebViewDidFinishNavigation() {
        guard isRunning, mode == .tap else { return }
        startInPageTapEngine()
    }

    /// Receives batched tap counts from the in-page JS engine (every ~100ms).
    func recordTapBatch(_ delta: Int) {
        guard delta > 0 else { return }
        actionCount += delta
        pulseToken &+= 1

        let now = CFAbsoluteTimeGetCurrent()
        recentTapBatches.append((timestamp: now, count: delta))
        recentTapBatches.removeAll { now - $0.timestamp > 1.0 }
        currentCPS = recentTapBatches.reduce(0) { $0 + $1.count }
    }

    // MARK: - Browser Actions

    func goBack() {
        webView?.goBack()
    }

    func reload() {
        webView?.reload()
    }

    func goHome() {
        webView?.load(URLRequest(url: ClickerDefaults.tiktokURL))
    }

    // MARK: - Idle Timer & Background Keepalive

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isRunning && keepScreenAwake
    }

    private func updateBackgroundKeepAlive() {
        if isRunning && runInBackground {
            backgroundKeepAlive.start()
        } else {
            backgroundKeepAlive.stop()
        }
    }

    // MARK: - Active Loop Management

    private func startActiveLoop() {
        switch mode {
        case .tap:
            startInPageTapEngine()
        case .scroll:
            scheduleNextScroll(immediate: true)
        }
    }

    private func stopInternalLoops() {
        scheduledScrollWorkItem?.cancel()
        scheduledScrollWorkItem = nil
        webView?.evaluateJavaScript("window.__streamTap && window.__streamTap.stop();", completionHandler: nil)
    }

    private func clampedReticleCoords() -> (x: Double, y: Double)? {
        guard let bounds = webView?.bounds, bounds.width > 0, bounds.height > 0 else {
            return nil
        }
        let x = min(max(Double(reticlePosition.x), 1), Double(bounds.width) - 1)
        let y = min(max(Double(reticlePosition.y), 1), Double(bounds.height) - 1)
        return (x, y)
    }

    private func startInPageTapEngine() {
        guard let webView, let coords = clampedReticleCoords() else { return }
        let script = Self.bootstrapAndStartTapEngineScript(
            x: coords.x,
            y: coords.y,
            intervalMs: max(ClickerDefaults.minTapIntervalMs, tapIntervalMs),
            jitterMs: max(0, tapJitterMs),
            burst: max(ClickerDefaults.minBurstCount, min(ClickerDefaults.maxBurstCount, burstCount))
        )
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func pushTapConfigIfRunning(force: Bool = false) {
        guard isRunning, mode == .tap, let webView, let coords = clampedReticleCoords() else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastConfigPushTime) < 0.04 {
            return
        }
        lastConfigPushTime = now

        let interval = max(ClickerDefaults.minTapIntervalMs, tapIntervalMs)
        let jitter = max(0, tapJitterMs)
        let burst = max(ClickerDefaults.minBurstCount, min(ClickerDefaults.maxBurstCount, burstCount))
        let updateJS = String(
            format: "window.__streamTap && window.__streamTap.update(%.2f, %.2f, %.2f, %.2f, %d);",
            coords.x, coords.y, interval, jitter, burst
        )
        webView.evaluateJavaScript(updateJS, completionHandler: nil)
    }

    // MARK: - Auto-Scroll Loop

    private func nextScrollDelaySeconds() -> TimeInterval {
        let baseSec = max(ClickerDefaults.minScrollIntervalSec, scrollIntervalSec)
        let jitterRange = max(0, scrollJitterSec)
        let jitterSec = jitterRange > 0 ? Double.random(in: 0...jitterRange) : 0
        return baseSec + jitterSec
    }

    private func scheduleNextScroll(immediate: Bool) {
        scheduledScrollWorkItem?.cancel()
        guard isRunning, mode == .scroll else { return }

        let delay = immediate ? 0.05 : nextScrollDelaySeconds()
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.mode == .scroll else { return }
                self.performScrollAction()
                self.scheduleNextScroll(immediate: false)
            }
        }
        scheduledScrollWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func performScrollAction() {
        guard let webView, let coords = clampedReticleCoords() else { return }
        actionCount += 1
        pulseToken &+= 1
        let script = Self.autoScrollScript(x: coords.x, y: coords.y)
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: - High-Speed In-Page Tap Engine (Zero Per-Tap IPC Overhead)

    static let statsHandlerName = "streamTapStats"

    private static func bootstrapAndStartTapEngineScript(
        x: Double,
        y: Double,
        intervalMs: Double,
        jitterMs: Double,
        burst: Int
    ) -> String {
        let xStr = String(format: "%.2f", x)
        let yStr = String(format: "%.2f", y)
        let intStr = String(format: "%.2f", intervalMs)
        let jitStr = String(format: "%.2f", jitterMs)

        return """
        (function() {
          if (!window.__streamTap) {
            var state = {
              running: false,
              x: 0,
              y: 0,
              intervalMs: 30,
              jitterMs: 5,
              burst: 1,
              timerId: null,
              statsTimerId: null,
              pendingCount: 0,
              cachedTarget: null,
              cachedX: -1,
              cachedY: -1,
              touchSeq: 1
            };

            function getTarget(x, y) {
              if (
                state.cachedTarget &&
                state.cachedTarget.isConnected &&
                Math.abs(state.cachedX - x) < 2 &&
                Math.abs(state.cachedY - y) < 2
              ) {
                return state.cachedTarget;
              }
              var el = document.elementFromPoint(x, y) || document.body;
              state.cachedTarget = el;
              state.cachedX = x;
              state.cachedY = y;
              return el;
            }

            function fireTap(tx, ty, syncRelease) {
              var target = getTarget(tx, ty);
              if (!target) return;

              var common = {
                bubbles: true,
                cancelable: true,
                composed: true,
                view: window,
                clientX: tx,
                clientY: ty,
                screenX: tx,
                screenY: ty
              };

              var touch = null;
              if (typeof Touch !== 'undefined') {
                try {
                  state.touchSeq = (state.touchSeq + 1) % 100000;
                  touch = new Touch({
                    identifier: state.touchSeq,
                    target: target,
                    clientX: tx,
                    clientY: ty,
                    screenX: tx,
                    screenY: ty,
                    pageX: tx + window.scrollX,
                    pageY: ty + window.scrollY,
                    radiusX: 11.5,
                    radiusY: 11.5,
                    rotationAngle: 0,
                    force: 0.55
                  });
                } catch (e) {}
              }

              if (touch && typeof TouchEvent !== 'undefined') {
                try {
                  target.dispatchEvent(new TouchEvent('touchstart', {
                    bubbles: true,
                    cancelable: true,
                    composed: true,
                    touches: [touch],
                    targetTouches: [touch],
                    changedTouches: [touch]
                  }));
                } catch (e) {}
              }

              if (typeof PointerEvent !== 'undefined') {
                target.dispatchEvent(new PointerEvent('pointerdown', Object.assign({}, common, {
                  pointerId: 1,
                  pointerType: 'touch',
                  isPrimary: true,
                  button: 0,
                  buttons: 1,
                  pressure: 0.5
                })));
              }

              target.dispatchEvent(new MouseEvent('mousedown', Object.assign({}, common, {
                button: 0,
                buttons: 1
              })));

              function release() {
                if (touch && typeof TouchEvent !== 'undefined') {
                  try {
                    target.dispatchEvent(new TouchEvent('touchend', {
                      bubbles: true,
                      cancelable: true,
                      composed: true,
                      touches: [],
                      targetTouches: [],
                      changedTouches: [touch]
                    }));
                  } catch (e) {}
                }

                if (typeof PointerEvent !== 'undefined') {
                  target.dispatchEvent(new PointerEvent('pointerup', Object.assign({}, common, {
                    pointerId: 1,
                    pointerType: 'touch',
                    isPrimary: true,
                    button: 0,
                    buttons: 0,
                    pressure: 0
                  })));
                }

                target.dispatchEvent(new MouseEvent('mouseup', Object.assign({}, common, {
                  button: 0,
                  buttons: 0
                })));

                target.dispatchEvent(new MouseEvent('click', Object.assign({}, common, {
                  button: 0,
                  buttons: 0,
                  detail: 1
                })));
              }

              if (syncRelease) {
                release();
              } else {
                setTimeout(release, 10 + Math.floor(Math.random() * 14));
              }
            }

            function flushStats() {
              if (state.pendingCount <= 0) return;
              var delta = state.pendingCount;
              state.pendingCount = 0;
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(statsHandlerName)) {
                  window.webkit.messageHandlers.\(statsHandlerName).postMessage(delta);
                }
              } catch (e) {}
            }

            function tick() {
              if (!state.running) return;

              var syncRelease = state.intervalMs < 25 || state.burst > 1;
              var tickStart = performance.now();
              var maxBudgetMs = 7.0;

              // Refresh cached target periodically in case DOM swapped underneath
              if (state.pendingCount % 30 === 0) {
                state.cachedTarget = null;
              }

              for (var i = 0; i < state.burst; i++) {
                var jx = state.jitterMs > 0 ? (Math.random() * 3.0 - 1.5) : 0;
                var jy = state.jitterMs > 0 ? (Math.random() * 3.0 - 1.5) : 0;
                fireTap(state.x + jx, state.y + jy, syncRelease);
                state.pendingCount++;
                if (i > 0 && (performance.now() - tickStart) >= maxBudgetMs) {
                  break;
                }
              }

              var delay = state.intervalMs + (state.jitterMs > 0 ? Math.random() * state.jitterMs : 0);
              state.timerId = setTimeout(tick, Math.max(0, delay));
            }

            window.__streamTap = {
              start: function(x, y, intervalMs, jitterMs, burst) {
                this.stop();
                state.x = x;
                state.y = y;
                state.intervalMs = Math.max(1, intervalMs);
                state.jitterMs = Math.max(0, jitterMs);
                state.burst = Math.max(1, Math.min(10, burst | 0));
                state.cachedTarget = null;
                state.running = true;
                state.statsTimerId = setInterval(flushStats, 100);
                tick();
              },
              update: function(x, y, intervalMs, jitterMs, burst) {
                if (Math.abs(state.x - x) > 1 || Math.abs(state.y - y) > 1) {
                  state.cachedTarget = null;
                }
                state.x = x;
                state.y = y;
                state.intervalMs = Math.max(1, intervalMs);
                state.jitterMs = Math.max(0, jitterMs);
                state.burst = Math.max(1, Math.min(10, burst | 0));
              },
              stop: function() {
                state.running = false;
                if (state.timerId !== null) {
                  clearTimeout(state.timerId);
                  state.timerId = null;
                }
                if (state.statsTimerId !== null) {
                  clearInterval(state.statsTimerId);
                  state.statsTimerId = null;
                }
                flushStats();
              }
            };
          }

          window.__streamTap.start(\(xStr), \(yStr), \(intStr), \(jitStr), \(burst));
        })();
        """
    }

    private static func autoScrollScript(x: Double, y: Double) -> String {
        let xStr = String(format: "%.2f", x)
        let yStr = String(format: "%.2f", y)

        return """
        (function() {
          var x = \(xStr);
          var y = \(yStr);
          var vh = window.innerHeight || document.documentElement.clientHeight || 800;

          function findScrollable(startEl) {
            var el = startEl;
            while (el && el !== document.body && el !== document.documentElement) {
              var style = window.getComputedStyle(el);
              var oy = style ? style.overflowY : '';
              if ((oy === 'auto' || oy === 'scroll') && el.scrollHeight > el.clientHeight + 20) {
                return el;
              }
              el = el.parentElement;
            }
            return document.scrollingElement || document.documentElement || document.body;
          }

          var hit = document.elementFromPoint(x, y) || document.body;
          var container = findScrollable(hit);
          var beforeTop = container ? container.scrollTop : window.scrollY;
          var step = Math.round((container && container.clientHeight > 200 ? container.clientHeight : vh) * 0.96);

          if (container && typeof container.scrollBy === 'function') {
            container.scrollBy({ top: step, behavior: 'smooth' });
          } else {
            window.scrollBy({ top: step, behavior: 'smooth' });
          }

          setTimeout(function() {
            var afterTop = container ? container.scrollTop : window.scrollY;
            if (Math.abs(afterTop - beforeTop) > 10) return;

            var target = document.elementFromPoint(x, y) || document.body;
            if (!target) return;

            var startY = Math.min(vh * 0.78, vh - 40);
            var endY = Math.max(vh * 0.22, 40);
            var steps = 6;
            var touchId = Date.now() % 100000;

            function makeTouch(cy) {
              try {
                return new Touch({
                  identifier: touchId,
                  target: target,
                  clientX: x,
                  clientY: cy,
                  screenX: x,
                  screenY: cy,
                  pageX: x,
                  pageY: cy,
                  radiusX: 12,
                  radiusY: 12,
                  force: 0.5
                });
              } catch (e) {
                return null;
              }
            }

            var t0 = makeTouch(startY);
            if (t0 && typeof TouchEvent !== 'undefined') {
              try {
                target.dispatchEvent(new TouchEvent('touchstart', {
                  bubbles: true, cancelable: true, composed: true,
                  touches: [t0], targetTouches: [t0], changedTouches: [t0]
                }));
              } catch (e) {}

              for (var i = 1; i <= steps; i++) {
                (function(idx) {
                  setTimeout(function() {
                    var cy = startY + ((endY - startY) * idx) / steps;
                    var tm = makeTouch(cy);
                    if (!tm) return;
                    try {
                      target.dispatchEvent(new TouchEvent('touchmove', {
                        bubbles: true, cancelable: true, composed: true,
                        touches: [tm], targetTouches: [tm], changedTouches: [tm]
                      }));
                    } catch (e) {}
                    if (idx === steps) {
                      try {
                        target.dispatchEvent(new TouchEvent('touchend', {
                          bubbles: true, cancelable: true, composed: true,
                          touches: [], targetTouches: [], changedTouches: [tm]
                        }));
                      } catch (e) {}
                    }
                  }, idx * 24);
                })(i);
              }
            }

            target.dispatchEvent(new KeyboardEvent('keydown', {
              key: 'ArrowDown',
              code: 'ArrowDown',
              keyCode: 40,
              which: 40,
              bubbles: true,
              cancelable: true
            }));
          }, 160);
        })();
        """
    }
}
