import SwiftUI
import UIKit

/// iPhone ekranını araç ekranındaki tarayıcı için trackpad'e çevirir.
struct TrackpadView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .secondarySystemBackground

        let move = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.move(_:)))
        move.minimumNumberOfTouches = 1
        move.maximumNumberOfTouches = 1

        let scroll = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.scroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.click(_:)))

        [move, scroll, tap].forEach { v.addGestureRecognizer($0) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        private var haptic: UIImpactFeedbackGenerator?

        @objc func move(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            let k = AppConfig.Trackpad.pointerGain
            CarSession.shared.moveCursor(dx: t.x * k, dy: t.y * k)
            g.setTranslation(.zero, in: g.view)
        }

        @objc func scroll(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            CarSession.shared.scroll(dy: -t.y * AppConfig.Trackpad.scrollGain)
            g.setTranslation(.zero, in: g.view)
        }

        @objc func click(_ g: UITapGestureRecognizer) {
            if haptic == nil { haptic = UIImpactFeedbackGenerator(style: .light) }
            haptic?.impactOccurred()
            CarSession.shared.click()
        }
    }
}
