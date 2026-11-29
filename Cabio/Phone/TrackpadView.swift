import SwiftUI
import UIKit

/// iPhone ekranını araç ekranındaki tarayıcı için trackpad'e çevirir.
/// - Sol alan: tek parmak imleç, dokunma tıklama
/// - Sağ şerit: tek parmakla yukarı/aşağı kaydırma (fare tekerleği gibi)
/// - İki parmak: her yerde kaydırma
struct TrackpadView: UIViewRepresentable {
    static let stripRatio: CGFloat = 0.2

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = UIColor(white: 0.14, alpha: 1)

        let strip = UIView()
        strip.backgroundColor = UIColor(white: 0.2, alpha: 1)
        strip.isUserInteractionEnabled = false
        strip.translatesAutoresizingMaskIntoConstraints = false
        let icon = UIImageView(image: UIImage(systemName: "arrow.up.and.down"))
        icon.tintColor = UIColor(white: 0.55, alpha: 1)
        icon.translatesAutoresizingMaskIntoConstraints = false
        strip.addSubview(icon)
        v.addSubview(strip)
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: v.topAnchor),
            strip.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            strip.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            strip.widthAnchor.constraint(equalTo: v.widthAnchor, multiplier: Self.stripRatio),
            icon.centerXAnchor.constraint(equalTo: strip.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: strip.centerYAnchor),
        ])

        let one = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        one.minimumNumberOfTouches = 1
        one.maximumNumberOfTouches = 1

        let two = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.scroll(_:)))
        two.minimumNumberOfTouches = 2
        two.maximumNumberOfTouches = 2

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.click(_:)))

        [one, two, tap].forEach { v.addGestureRecognizer($0) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        private var haptic: UIImpactFeedbackGenerator?
        private var scrollingInStrip = false

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            if g.state == .began {
                let x = g.location(in: view).x
                scrollingInStrip = x > view.bounds.width * (1 - TrackpadView.stripRatio)
            }
            let t = g.translation(in: view)
            if scrollingInStrip {
                CarSession.shared.scroll(dy: -t.y * AppConfig.Trackpad.scrollGain)
            } else {
                let k = AppConfig.Trackpad.pointerGain
                CarSession.shared.moveCursor(dx: t.x * k, dy: t.y * k)
            }
            g.setTranslation(.zero, in: view)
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
