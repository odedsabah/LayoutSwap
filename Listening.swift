// Listening.swift — what the island shows while LayoutSwap listens: a small dotted figure, in the
// orb's own style, that moves with the voice. Three figures were drawn; the bars are the one in use.

import SwiftUI

/// How loud the microphone is right now, 0…1. Written by the audio thread, read once per frame.
var micLevel: Float = 0

enum ListenStyle: String, CaseIterable {
    case pulse       // the globe inside a ring of dots that the voice pushes outward
    case bars        // a dotted equalizer
    case ripple      // rings of dots spreading from the middle

    static var current: ListenStyle {
        ListenStyle(rawValue: UserDefaults.standard.string(forKey: "listenStyle") ?? "") ?? .bars
    }
}

/// One frame of a listening figure. `level` 0 is silence, 1 is a loud voice.
func drawListening(_ ctx: inout GraphicsContext, style: ListenStyle, size: Double, seconds t: Double, level: Double, ink: OrbInk) {
    let c = size / 2, L = min(1, max(0, level))
    func dot(_ x: Double, _ y: Double, _ r: Double, _ a: Double) {
        guard a > 0.01, r > 0.05 else { return }
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                 with: .color(ink.color(0).opacity(min(1, a))))
    }
    switch style {
    case .pulse:
        drawOrb(&ctx, mode: .globe, size: size, seconds: t, speed: 1 + 2.2 * L, ink: ink, scale: 0.6 + 0.16 * L)
        let n = 26
        for i in 0..<n {
            let angle = Double(i) / Double(n) * 2 * .pi + t * 0.5
            let wobble = sin(angle * 3 + t * 5) * 0.5 + 0.5
            let r = size * (0.37 + 0.11 * L * (0.4 + 0.6 * wobble))
            dot(c + cos(angle) * r, c + sin(angle) * r, size * (0.016 + 0.014 * L * wobble), 0.22 + 0.78 * L * wobble)
        }
    case .bars:
        let columns = 7, step = size * 0.125, r = size * 0.042
        for i in 0..<columns {
            let fromMiddle = abs(Double(i) - Double(columns - 1) / 2)
            let x = c + (Double(i) - Double(columns - 1) / 2) * step
            let shape = 1 - fromMiddle / Double(columns) * 1.2                 // taller in the middle
            let move = 0.55 + 0.45 * sin(t * (6.5 + Double(i) * 0.9) + Double(i) * 1.7)
            let half = size * (0.02 + (0.03 + 0.40 * L * move) * shape)
            let count = max(1, Int((2 * half) / (r * 2.3)) + 1)
            for k in 0..<count {
                let along = count == 1 ? 0.5 : Double(k) / Double(count - 1)
                dot(x, c - half + 2 * half * along, r, (0.5 + 0.5 * L) * (1 - abs(along - 0.5) * 0.8))
            }
        }
    case .ripple:
        dot(c, c, size * (0.07 + 0.07 * L), 0.92)
        let rings = 3
        for k in 0..<rings {
            let phase = (t * (0.55 + 0.5 * L) + Double(k) / Double(rings)).truncatingRemainder(dividingBy: 1)
            let r = size * (0.15 + 0.33 * phase)
            let n = 10 + Int(phase * 16)
            for i in 0..<n {
                let angle = Double(i) / Double(n) * 2 * .pi + Double(k) * 0.6 + t * 0.3
                dot(c + cos(angle) * r, c + sin(angle) * r, size * (0.022 + 0.014 * L) * (1 - phase * 0.4),
                    (1 - phase) * (0.16 + 0.84 * L))
            }
        }
    }
}

/// Follows the microphone level: quick to rise, slow to fall, so the figure doesn't flicker.
private final class LevelSmoother {
    var shown = 0.0
    func step(_ target: Double) -> Double {
        shown += (target - shown) * (target > shown ? 0.45 : 0.12)
        return shown
    }
}

/// The listening figure, moving with `micLevel`.
struct ListeningOrb: View {
    var style: ListenStyle = .current
    var size: CGFloat = 24
    var probed = false                                   // the island's figure reports its frames to FrameProbe

    @State private var began = Date()
    @State private var smoother = LevelSmoother()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
            Canvas { ctx, _ in
                let paintBegan = CACurrentMediaTime()
                drawListening(&ctx, style: style, size: Double(size), seconds: timeline.date.timeIntervalSince(began),
                              level: smoother.step(Double(micLevel)), ink: .onDark)
                if probed { FrameProbe.shared.frame(paintTook: CACurrentMediaTime() - paintBegan) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A still picture of a listening figure at a given loudness, for previews.
struct ListeningStill: View {
    var style: ListenStyle
    var size: CGFloat = 24
    var level: Double = 0.5
    var seconds: Double = 1.3
    var body: some View {
        Canvas { ctx, _ in drawListening(&ctx, style: style, size: Double(size), seconds: seconds, level: level, ink: .onDark) }
            .frame(width: size, height: size)
    }
}
