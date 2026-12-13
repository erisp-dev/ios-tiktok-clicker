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
            if isRunning {
                rescheduleLoop()
            }
        }
    }

    /// Tap interval in milliseconds (30ms – 2000ms).
    @Published var tapIntervalMs: Double = ClickerDefaults.defaultTapIntervalMs

    /// Random jitter added to tap interval in milliseconds (0ms – 30ms).
    @Published var tapJitterMs: Double = ClickerDefaults.defaultTapJitterMs

    /// Auto-scroll interval in seconds (3s – 60s).
    @Published var scrollIntervalSec: Double = ClickerDefaults.defaultScrollIntervalSec

    /// Random jitter added to scroll interval in seconds (0s – 5s).
    @Published var scrollJitterSec: Double = ClickerDefaults.defaultScrollJitterSec

    /// Target reticle position in screen points (matches WKWebView viewport coordinates).
    @Published var reticlePosition: CGPoint = CGPoint(x: 200, y: 420)
    @Published var hasInitializedReticle: Bool = false

    /// Locks the reticle against accidental drags while active.
    @Published var isReticleLocked: Bool = false

    /// Keeps screen awake via UIApplication.shared.isIdleTimerDisabled while running.
    @Published var keepScreenAwake: Bool = true {
        didSet {
            updateIdleTimer()
        }
    }

    /// Total dispatched actions (taps or scrolls) in the current session.
    @Published var actionCount: Int = 0

    /// Incremented on every fired action so the reticle can animate a subtle pulse.
    @Published var pulseToken: Int = 0

    /// WebView navigation status.
    @Published var isLoadingPage: Bool = false
    @Published var canGoBack: Bool = false

    // MARK: - Internal References

    weak var webView: WKWebView?
    private var scheduledWorkItem: DispatchWorkItem?

    // MARK: - Lifecycle & Control

    func initializeReticleIfNeeded(in size: CGSize) {
        guard !hasInitializedReticle, size.width > 0, size.height > 0 else { return }
        // Default near center-right (convenient for TikTok Live likes / feed center).
        reticlePosition = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        hasInitializedReticle = true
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
        updateIdleTimer()
        scheduleNextTick(immediate: true)
    }

    func stop() {
        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        isRunning = false
        updateIdleTimer()
    }

    func resetCounter() {
        actionCount = 0
    }

    func handleAppBackgrounded() {
        if isRunning {
            stop()
        }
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

    // MARK: - Idle Timer

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isRunning && keepScreenAwake
    }

    // MARK: - Scheduling Loop

    private func rescheduleLoop() {
        scheduledWorkItem?.cancel()
        scheduledWorkItem = nil
        if isRunning {
            scheduleNextTick(immediate: false)
        }
    }

    private func nextDelaySeconds() -> TimeInterval {
        switch mode {
        case .tap:
            let baseMs = max(ClickerDefaults.minTapIntervalMs, tapIntervalMs)
            let jitterRange = max(0, tapJitterMs)
            let jitterMs = jitterRange > 0 ? Double.random(in: 0...jitterRange) : 0
            return (baseMs + jitterMs) / 1000.0
        case .scroll:
            let baseSec = max(ClickerDefaults.minScrollIntervalSec, scrollIntervalSec)
            let jitterRange = max(0, scrollJitterSec)
            let jitterSec = jitterRange > 0 ? Double.random(in: 0...jitterRange) : 0
            return baseSec + jitterSec
        }
    }

    private func scheduleNextTick(immediate: Bool) {
        scheduledWorkItem?.cancel()
        guard isRunning else { return }

        let delay = immediate ? 0.05 : nextDelaySeconds()
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.performAction()
                self.scheduleNextTick(immediate: false)
            }
        }
        scheduledWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    // MARK: - Action Dispatch

    private func performAction() {
        guard let webView else { return }

        let bounds = webView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        // Slight sub-pixel coordinate micro-jitter (±1.5pt) in tap mode for realism.
        let clampedX = min(max(reticlePosition.x, 1), bounds.width - 1)
        let clampedY = min(max(reticlePosition.y, 1), bounds.height - 1)

        actionCount += 1
        pulseToken &+= 1

        switch mode {
        case .tap:
            let offsetX = Double.random(in: -1.5...1.5)
            let offsetY = Double.random(in: -1.5...1.5)
            let tapX = min(max(clampedX + offsetX, 1), bounds.width - 1)
            let tapY = min(max(clampedY + offsetY, 1), bounds.height - 1)
            let script = Self.tapScript(x: tapX, y: tapY)
            webView.evaluateJavaScript(script, completionHandler: nil)

        case .scroll:
            let script = Self.autoScrollScript(x: clampedX, y: clampedY)
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    // MARK: - JavaScript Payloads

    private static func tapScript(x: Double, y: Double) -> String {
        let holdMs = Int.random(in: 12...28)
        let xStr = String(format: "%.2f", x)
        let yStr = String(format: "%.2f", y)

        return """
        (function() {
          var x = \(xStr);
          var y = \(yStr);
          var target = document.elementFromPoint(x, y) || document.body;
          if (!target) return;

          var common = {
            bubbles: true,
            cancelable: true,
            composed: true,
            view: window,
            clientX: x,
            clientY: y,
            screenX: x,
            screenY: y
          };

          function makeTouch(el) {
            try {
              return new Touch({
                identifier: Date.now() % 100000,
                target: el,
                clientX: x,
                clientY: y,
                screenX: x,
                screenY: y,
                pageX: x + window.scrollX,
                pageY: y + window.scrollY,
                radiusX: 11.5,
                radiusY: 11.5,
                rotationAngle: 0,
                force: 0.55
              });
            } catch (e) {
              return null;
            }
          }

          var touch = makeTouch(target);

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

          setTimeout(function() {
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
          }, \(holdMs));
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

          // Fallback for swipe-driven feeds if scrollTop did not advance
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
