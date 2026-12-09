// Orb.swift — the "thinking orb": nine dotted 3-D figures that show LayoutSwap is working.
//
// A Swift port of thinking-orbs 0.3.2 by Jakub Antalik (MIT licence — see THIRD-PARTY-NOTICES.md).
// The figures, their numbers and the per-size tuning follow the original; the drawing is SwiftUI.

import SwiftUI

enum OrbMode: String, CaseIterable {
    case orbits, globe, rubik, wave, web, braid, ribbon, ring, morph
}

/// The colour the dots are drawn with. `white` 0 is full ink, 1 is the background.
struct OrbInk: Equatable {
    var r: Double, g: Double, b: Double
    var dark: Bool
    static let onDark = OrbInk(r: 232, g: 236, b: 255, dark: true)      // pale blue-white, for black
    static let onLight = OrbInk(r: 24, g: 26, b: 44, dark: false)       // near-black, for light windows

    func color(_ white: Double) -> Color {
        let w = min(1, max(0, white))
        if dark { return Color(red: r * (1 - w) / 255, green: g * (1 - w) / 255, blue: b * (1 - w) / 255) }
        return Color(red: (r + (255 - r) * w) / 255, green: (g + (255 - g) * w) / 255, blue: (b + (255 - b) * w) / 255)
    }
}

// MARK: - Geometry

struct OrbDot { var x: Double, y: Double, z: Double, r: Double, white: Double, a: Double }
struct OrbLine { var x1: Double, y1: Double, x2: Double, y2: Double, white: Double, a: Double, w: Double }
struct OrbFrame { var dots: [OrbDot] = []; var lines: [OrbLine] = [] }

private typealias V3 = (x: Double, y: Double, z: Double)

@inline(__always) private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) private func fract(_ x: Double) -> Double { x - x.rounded(.down) }
@inline(__always) private func rnd(_ a: Double, _ b: Double) -> Double { fract(sin(a * 12.9898 + b * 78.233) * 43758.5453) }
@inline(__always) private func smooth(_ t: Double) -> Double { let c = min(1, max(0, t)); return c * c * (3 - 2 * c) }

private func noise(_ x: Double, _ y: Double) -> Double {
    let xi = x.rounded(.down), yi = y.rounded(.down)
    let u = smooth(x - xi), v = smooth(y - yi)
    return mix(mix(rnd(xi, yi), rnd(xi + 1, yi), u), mix(rnd(xi, yi + 1), rnd(xi + 1, yi + 1), u), v)
}

/// Point `i` of `n` spread evenly over a unit sphere.
private func fib(_ i: Int, _ n: Int) -> V3 {
    let t = Double.pi * (3 - 5.0.squareRoot())
    let y = 1 - 2 * (Double(i) + 0.5) / Double(n)
    let r = max(0, 1 - y * y).squareRoot()
    return (r * cos(Double(i) * t), y, r * sin(Double(i) * t))
}

@inline(__always) private func angleBetween(_ a: Double, _ b: Double) -> Double { atan2(sin(a - b), cos(a - b)) }

/// Turns a 3-D point into screen x, y and a depth (positive = towards the viewer).
private struct Projector {
    let cosY: Double, sinY: Double, cosP: Double, sinP: Double, cx: Double, cy: Double, scale: Double
    init(yaw: Double, pitch: Double, center: Double, scale: Double) {
        cosY = cos(yaw); sinY = sin(yaw); cosP = cos(pitch); sinP = sin(pitch)
        cx = center; cy = center; self.scale = scale
    }
    @inline(__always) func callAsFunction(_ p: V3) -> V3 {
        let c = p.x * cosY + p.z * sinY
        let u = -p.x * sinY + p.z * cosY
        let g = p.y * cosP - u * sinP
        let b = p.y * sinP + u * cosP
        return (cx + c * scale, cy - g * scale, b)
    }
}

// MARK: - Numbers

struct OrbParams {
    var latRings = 0.0, lonDensity = 0.0, rings = 0.0, lanes = 0.0, segs = 0.0
    var orbitN = 0.0, ghostN = 0.0, nodeN = 0.0, strandN = 0.0, signals = 0.0
    var particles = 0.0, moveCount = 0.0, turns = 0.0
    var rBase = 0.0, rDepth = 0.0, rBoost = 0.0, rActive = 0.0, rDot = 0.0
    var ghostR = 0.0, ghostA = 0.0, partR = 0.0, partRDepth = 0.0, nodeR = 0.0, nodeRDepth = 0.0
    var lineW = 0.0, thr = 0.0, inkFar = 0.0, inkSpan = 0.0
    var rsPow = 0.6, rMin = 0.3, iconD = 1.0, faceOn = false
    var scanMul = 1.0, dimBase = 0.0, spin = 1.0, bandMul = 1.0, wobMul = 1.0, spread = 1.0
    var speed = 1.0

    /// The original's defaults for a figure, tuned for the size it will be drawn at.
    static func tuned(_ mode: OrbMode, size: Double) -> OrbParams {
        var p = OrbParams()
        switch mode {
        case .globe:
            p.latRings = 17; p.lonDensity = 44; p.rBase = 0.6; p.rDepth = 1.7; p.rBoost = 1; p.inkFar = 0.62; p.inkSpan = 0.54
        case .orbits:
            p.orbitN = 12; p.ghostN = 40; p.ghostR = 0.9; p.ghostA = 0.5; p.particles = 3; p.partR = 1.2; p.partRDepth = 1.6
        case .rubik:
            p.latRings = 15; p.lonDensity = 40; p.moveCount = 14; p.rBase = 0.6; p.rDepth = 1.7; p.rActive = 0.3
            p.inkFar = 0.62; p.inkSpan = 0.54
        case .wave:
            p.rings = 15; p.lonDensity = 40; p.rBase = 0.6; p.rDepth = 1.7
        case .web:
            p.nodeN = 30; p.thr = 0.72; p.signals = 5; p.nodeR = 1.4; p.nodeRDepth = 1.8; p.lineW = 0.8
        case .braid:
            p.strandN = 52; p.turns = 3; p.ghostN = 150; p.rBase = 1.2; p.rDepth = 1.8
        case .ribbon:
            p.lanes = 5; p.segs = 88; p.ghostN = 150; p.rBase = 1.1; p.rDepth = 1.7
        case .ring:
            p.lanes = 5; p.segs = 88; p.ghostN = 0; p.faceOn = true; p.rBase = 1.1; p.rDepth = 1.7
        case .morph:
            p.rDot = 0.021; p.iconD = 1; p.rMin = 0.25
        }
        // Three tuned sizes (64, 32 and 20 points); a large "hero" orb is the 64 set with more, finer dots.
        let tier = size <= 25 ? 2 : size <= 46 ? 1 : 0
        let t = tuning[mode]![tier]
        let hero = size > 110
        p.scaleCount(t.count * (hero ? 1.8 : 1))
        p.scaleSize(t.size * (hero ? 0.8 : 1))
        p.speed = t.speed
        t.extra(&p)
        return p
    }

    private mutating func scaleCount(_ n: Double) {
        let root = n.squareRoot()
        func pair(_ v: Double) -> Double { v == 0 ? 0 : max(2, (v * root).rounded()) }
        func single(_ v: Double) -> Double { v == 0 ? 0 : max(1, (v * n).rounded()) }
        latRings = pair(latRings); lonDensity = pair(lonDensity); rings = pair(rings); lanes = pair(lanes); segs = pair(segs)
        orbitN = single(orbitN); ghostN = single(ghostN); nodeN = single(nodeN); strandN = single(strandN); signals = single(signals)
        iconD = max(0.02, iconD * n)
    }

    private mutating func scaleSize(_ n: Double) {
        rBase *= n; rDepth *= n; rActive *= n; rDot *= n; ghostR *= n
        partR *= n; partRDepth *= n; nodeR *= n; nodeRDepth *= n
    }
}

private struct OrbTune {
    var speed: Double, count: Double, size: Double
    var extra: (inout OrbParams) -> Void = { _ in }
}

private let tuning: [OrbMode: [OrbTune]] = [
    .orbits: [OrbTune(speed: 1.885, count: 1, size: 1),
              OrbTune(speed: 2.9072, count: 0.4251, size: 1.6849),
              OrbTune(speed: 3.9, count: 0.238, size: 2.4)],
    .globe: [OrbTune(speed: 2.015, count: 0.42, size: 1.15) { $0.scanMul = 4.08; $0.dimBase = 0.45 },
             OrbTune(speed: 2.3803, count: 0.1839, size: 1.4769) { $0.scanMul = 4.2301; $0.dimBase = 0.45 },
             OrbTune(speed: 2.665, count: 0.105, size: 1.75) { $0.scanMul = 4.335; $0.dimBase = 0.45 }],
    .rubik: [OrbTune(speed: 1.82, count: 0.35, size: 1.05),
             OrbTune(speed: 1.8964, count: 0.1537, size: 1.4951),
             OrbTune(speed: 1.95, count: 0.088, size: 1.9)],
    .wave: [OrbTune(speed: 4.388, count: 0.341, size: 1),
            OrbTune(speed: 4.1512, count: 0.169, size: 1.3232),
            OrbTune(speed: 3.998, count: 0.105, size: 1.6)],
    .web: [OrbTune(speed: 3.315, count: 1.35, size: 0.95),
           OrbTune(speed: 5.0104, count: 0.4942, size: 1.2571),
           OrbTune(speed: 6.63, count: 0.25, size: 1.52)],
    .braid: [OrbTune(speed: 1.625, count: 0.5, size: 1),
             OrbTune(speed: 2.2234, count: 0.2056, size: 1.2011),
             OrbTune(speed: 2.75, count: 0.1125, size: 1.36)],
    .ribbon: [OrbTune(speed: 2.34, count: 0.25, size: 0.85) { $0.spin = 0; $0.bandMul = 3.9; $0.wobMul = 1 },
              OrbTune(speed: 2.7776, count: 0.0969, size: 0.9766) { $0.spin = 0; $0.bandMul = 4.49; $0.wobMul = 1 },
              OrbTune(speed: 3.12, count: 0.051, size: 1.073) { $0.spin = 0; $0.bandMul = 4.94; $0.wobMul = 1 }],
    .ring: [OrbTune(speed: 3.24, count: 0.25, size: 0.956) { $0.spin = 0; $0.bandMul = 3.627; $0.wobMul = 0.368 },
            OrbTune(speed: 3.5517, count: 0.0678, size: 1.31) { $0.spin = 0; $0.bandMul = 3.8265; $0.wobMul = 0.4751 },
            OrbTune(speed: 3.78, count: 0.028, size: 1.622) { $0.spin = 0; $0.bandMul = 3.968; $0.wobMul = 0.565 }],
    .morph: [OrbTune(speed: 2.405, count: 0.702, size: 0.395) { $0.spread = 1.45 },
             OrbTune(speed: 2.2057, count: 0.5937, size: 0.6916) { $0.spread = 1.45 },
             OrbTune(speed: 2.08, count: 0.53, size: 1.011) { $0.spread = 1.45 }],
]

// MARK: - The nine figures

enum OrbFigure {
    /// One frame of `mode`, in a square of `size` points, at animation time `n` (already speed-scaled).
    static func frame(_ mode: OrbMode, size e: Double, time n: Double, _ p: OrbParams) -> OrbFrame {
        var f = OrbFrame()
        let rs = pow(e / 300, p.rsPow)
        switch mode {
        case .globe: globe(&f, e, n, p, rs)
        case .orbits: orbits(&f, e, n, p, rs)
        case .rubik: rubik(&f, e, n, p, rs)
        case .wave: wave(&f, e, n, p, rs)
        case .web: web(&f, e, n, p, rs)
        case .braid: braid(&f, e, n, p, rs)
        case .ribbon, .ring: ribbon(&f, e, n, p, rs)
        case .morph: morph(&f, e, n, p)
        }
        f.dots = f.dots.filter { $0.a >= 0.02 }.map { d in var d = d; d.r = max(p.rMin, d.r); return d }
        f.dots.sort { $0.z < $1.z }
        return f
    }

    /// Dots on the rings of latitude of a unit sphere.
    private static func sphereGrid(_ latRings: Double, _ lonDensity: Double, _ body: (V3, Double) -> Void) {
        let rows = max(1, Int(latRings))
        for i in 0...rows {
            let lat = -Double.pi / 2 + Double.pi * Double(i) / Double(rows)
            let count = max(1, Int((abs(cos(lat)) * lonDensity).rounded()))
            for j in 0..<count {
                let lon = 2 * Double.pi * Double(j) / Double(count)
                body((cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon)), lon)
            }
        }
    }

    private static func ghostSphere(_ f: inout OrbFrame, _ count: Double, _ radius: Double, _ proj: Projector, _ rs: Double) {
        let n = Int(count)
        guard n > 0 else { return }
        for i in 0..<n {
            let s = fib(i, n), q = proj((s.x * radius, s.y * radius, s.z * radius))
            let d = (q.z / radius + 1) / 2
            f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / radius - 2, r: 0.8 * rs, white: 0.78, a: 0.1 + 0.22 * d))
        }
    }

    private static func globe(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let proj = Projector(yaw: n * 0.5, pitch: 0.4 + 0.06 * sin(n * 0.35), center: e / 2, scale: e / 2 * 0.82)
        let scan = n * (0.5 + 1.2 * p.scanMul)
        sphereGrid(p.latRings, p.lonDensity) { s, lon in
            let q = proj(s), d = (q.z + 1) / 2
            let diff = angleBetween(lon + n * 0.5, scan)
            let glow = exp(-diff * diff / 0.18) * max(0, q.z)
            f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z, r: (p.rBase + p.rDepth * d + p.rBoost * glow) * rs,
                                 white: p.inkFar - p.inkSpan * d, a: p.dimBase + (1 - p.dimBase) * min(1, glow)))
        }
    }

    private static func orbits(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let R = e / 2 * 0.82
        let proj = Projector(yaw: n * 0.12, pitch: 0.3, center: e / 2, scale: 1)
        let ghosts = Int(p.ghostN), parts = Int(p.particles)
        for o in 0..<Int(p.orbitN) {
            let a = rnd(Double(o), 1.7), b = rnd(Double(o), 5.2), z = rnd(Double(o), 8.9)
            let radius = R * (0.45 + 0.52 * a)
            let theta = a * 2 * Double.pi, phi = acos(2 * b - 1)
            let nx = sin(phi) * cos(theta), ny = cos(phi), nz = sin(phi) * sin(theta)
            // Two directions at right angles to the orbit's normal.
            var ux = -nz, uy = 0.0, uz = nx
            var len = (ux * ux + uz * uz).squareRoot()
            if len < 1e-6 { ux = 1; uz = 0; len = 1 }
            ux /= len; uz /= len
            let vx = ny * uz - nz * uy, vy = nz * ux - nx * uz, vz = nx * uy - ny * ux
            func at(_ ang: Double) -> V3 {
                let c = cos(ang) * radius, s = sin(ang) * radius
                return proj((ux * c + vx * s, uy * c + vy * s, uz * c + vz * s))
            }
            for g in 0..<ghosts {
                let q = at(2 * Double.pi * Double(g) / Double(ghosts)), d = (q.z / R + 1) / 2
                f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / R - 2, r: p.ghostR * rs, white: 0.72, a: p.ghostA * (0.4 + 0.6 * d)))
            }
            let rate = (0.25 + 0.55 * z) * (z > 0.5 ? 1 : -1)
            for k in 0..<parts {
                let q = at(n * rate + Double(k) / Double(parts) * 2 * Double.pi + b * 6), d = (q.z / R + 1) / 2
                f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / R, r: (p.partR + p.partRDepth * d) * rs, white: 0.3 - 0.22 * d, a: 1))
            }
        }
    }

    private static func rubik(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let proj = Projector(yaw: n * 0.55, pitch: 0.35 + 0.1 * sin(n * 0.9), center: e / 2, scale: e / 2 * 0.82)
        let moves = Int(p.moveCount), step = 0.42
        let forward = Double(moves) * step, period = 2 * forward + 1.2
        var s = n.truncatingRemainder(dividingBy: period)
        if s < 0 { s += period }
        func ease(_ d: Double) -> Double { let m = 1 - min(1, d / 0.7); return 1 - m * m * m }
        // How far each slice turn has gone: the turns are played in order, held, then undone in reverse.
        var amount = [Double](repeating: 0, count: moves)
        if s < forward {
            let k = Int(s / step)
            for i in 0..<moves { amount[i] = i < k ? 1 : i == k ? ease(s / step - Double(k)) : 0 }
        } else if s < forward + 0.6 {
            amount = [Double](repeating: 1, count: moves)
        } else if s < 2 * forward + 0.6 {
            let t = s - forward - 0.6, k = Int(t / step), m = moves - 1 - k
            for i in 0..<moves { amount[i] = i < m ? 1 : i == m ? 1 - ease(t / step - Double(k)) : 0 }
        }
        struct Move { var axis: Int, lo: Double, angle: Double }
        let list = (0..<moves).map { i -> Move in
            Move(axis: min(2, Int(rnd(Double(i), 2.3) * 3)), lo: -1 + 0.5 * Double(min(3, Int(rnd(Double(i), 5.9) * 4))),
                 angle: (rnd(Double(i), 7.7) < 0.5 ? 1 : -1) * Double.pi / 2)
        }
        sphereGrid(p.latRings, p.lonDensity) { start, _ in
            var v = [start.x, start.y, start.z], active = false
            for (i, m) in list.enumerated() where amount[i] > 0 {
                guard v[m.axis] >= m.lo, v[m.axis] < m.lo + 0.5 else { continue }
                if amount[i] < 1 { active = true }
                let a = m.angle * amount[i], i1 = (m.axis + 1) % 3, i2 = (m.axis + 2) % 3
                let x = v[i1], y = v[i2]
                v[i1] = x * cos(a) - y * sin(a)
                v[i2] = x * sin(a) + y * cos(a)
            }
            let q = proj((v[0], v[1], v[2])), d = (q.z + 1) / 2
            f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z, r: (p.rBase + p.rDepth * d + (active ? p.rActive : 0)) * rs,
                                 white: p.inkFar - p.inkSpan * d - (active ? 0.14 : 0), a: 0.5 + 0.5 * d))
        }
    }

    private static func wave(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let R = e / 2 * 0.874
        let proj = Projector(yaw: n * 0.18, pitch: 0.38, center: e / 2, scale: 1)
        let rings = max(1, Int(p.rings))
        for k in 0..<rings {
            let swell = 0.62 * sin(n * 2.1 - Double(k) * 0.52) + 0.38 * sin(n * 1.27 + Double(k) * 0.83)
            let radius = R * (0.88 + 0.105 * swell)
            let lat = -Double.pi / 2 + Double.pi * (Double(k) + 0.5) / Double(rings)
            let count = max(1, Int((abs(cos(lat)) * p.lonDensity).rounded()))
            for j in 0..<count {
                let lon = 2 * Double.pi * Double(j) / Double(count)
                let q = proj((cos(lat) * cos(lon) * radius, sin(lat) * radius, cos(lat) * sin(lon) * radius))
                let d = min(1, max(0, (q.z / R + 1) / 2)), up = max(0, swell)
                f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / R, r: (p.rBase + p.rDepth * d) * (1 + 0.4 * up) * rs,
                                     white: 0.66 - 0.56 * d - 0.1 * up, a: 0.45 + 0.55 * d))
            }
        }
    }

    private static func web(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let proj = Projector(yaw: n * 0.12, pitch: 0.32, center: e / 2, scale: e / 2 * 0.8 * p.spread)
        let count = Int(p.nodeN)
        guard count > 1 else { return }
        var nodes: [V3] = []
        for m in 0..<count {
            var s = fib(m, count)
            let dm = Double(m)
            s.x += 0.3 * (noise(dm * 0.31 + 9, n * 0.24) - 0.5) * 2
            s.y += 0.3 * (noise(dm * 0.53 + 27, n * 0.21) - 0.5) * 2
            s.z += 0.3 * (noise(dm * 0.77 + 55, n * 0.27) - 0.5) * 2
            let len = max(1e-6, (s.x * s.x + s.y * s.y + s.z * s.z).squareRoot())
            nodes.append((s.x / len, s.y / len, s.z / len))
        }
        let shown = nodes.map { proj($0) }
        var near = [[Int]](repeating: [], count: count)
        for i in 0..<count {
            for j in (i + 1)..<max(i + 1, count) {
                let dx = nodes[i].x - nodes[j].x, dy = nodes[i].y - nodes[j].y, dz = nodes[i].z - nodes[j].z
                let dist = (dx * dx + dy * dy + dz * dz).squareRoot()
                guard dist < p.thr else { continue }
                near[i].append(j); near[j].append(i)
                let d = ((shown[i].z + shown[j].z) / 2 + 1) / 2
                f.lines.append(OrbLine(x1: shown[i].x, y1: shown[i].y, x2: shown[j].x, y2: shown[j].y, white: 0.42,
                                       a: (1 - dist / p.thr) * (0.3 + 0.55 * d), w: max(0.6, p.lineW * rs)))
            }
        }
        for m in 0..<count {
            let q = shown[m], d = (q.z + 1) / 2
            f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z, r: (p.nodeR + p.nodeRDepth * d) * (1 + 0.25 * sin(n * 1.4 + Double(m) * 2.7)) * rs,
                                 white: 0.55 - 0.45 * d, a: 1))
        }
        // Bright signals that travel from a node to one of its neighbours.
        for m in 0..<Int(p.signals) {
            let phase = n * 0.55 + Double(m) * 7.31, hop = phase.rounded(.down)
            let from = min(count - 1, Int(rnd(Double(m) + hop * 1.37, 3.1) * Double(count)))
            guard !near[from].isEmpty else { continue }
            let to = near[from][min(near[from].count - 1, Int(rnd(Double(m) + hop * 2.11, 8.4) * Double(near[from].count)))]
            let t = smooth(phase - hop)
            let q = proj((mix(nodes[from].x, nodes[to].x, t), mix(nodes[from].y, nodes[to].y, t), mix(nodes[from].z, nodes[to].z, t)))
            let d = (q.z + 1) / 2
            f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z + 0.01, r: (p.nodeR * 1.5 + p.nodeRDepth * d) * rs, white: 0.05, a: 0.5 + 0.5 * d))
        }
    }

    private static func braid(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let R = e / 2 * 0.76
        let proj = Projector(yaw: n * 0.4, pitch: 0.3, center: e / 2, scale: 1)
        ghostSphere(&f, p.ghostN, R, proj, rs)
        let count = Int(p.strandN)
        guard count > 0 else { return }
        for strand in 0..<3 {
            let phase = Double(strand) / 3 * 2 * Double.pi
            for i in 0..<count {
                let y = (fract(Double(i) / Double(count) + n * 0.045) * 2 - 1) * 0.96
                let rad = max(0, 1 - y * y).squareRoot()
                let fade = min(1, (1 - abs(y)) / 0.1)
                let ang = y * Double.pi * p.turns + phase
                let wobble = 1 + 0.075 * sin(y * Double.pi * p.turns * 2 + phase * 2 + n * 0.8)
                let q = proj((rad * cos(ang) * wobble * R, y * R, rad * sin(ang) * wobble * R))
                let d = min(1, max(0, (q.z / R + 1) / 2))
                f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / R, r: (p.rBase + p.rDepth * d) * rs,
                                     white: 0.55 - 0.45 * d, a: fade * (0.45 + 0.55 * d)))
            }
        }
    }

    /// A band of dotted rings around the sphere: tilted and rippling (ribbon) or facing the viewer (ring).
    private static func ribbon(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams, _ rs: Double) {
        let R = e / 2 * 0.78
        let proj = Projector(yaw: n * 0.1 * p.spin, pitch: 0.3, center: e / 2, scale: 1)
        ghostSphere(&f, p.ghostN, R, proj, rs)
        let turn = n * 0.24 * p.spin
        let tilt = p.faceOn ? -0.3 : 0.55 + 0.3 * sin(n * 0.18) * p.spin
        let bands = max(1, Int((p.lanes * p.bandMul).rounded())), segs = max(3, Int(p.segs))
        let mid = Double(bands - 1) / 2
        let ringRadius = R / (1 + 0.85 * 0.23 * p.wobMul)
        for band in 0..<bands {
            let offset = (Double(band) - mid) * 0.075
            let edge = mid > 0 ? abs(Double(band) - mid) / mid : 0
            for s in 0..<segs {
                let w = 2 * Double.pi * Double(s) / Double(segs)
                let ripple = (0.16 * sin(3 * w - 1.7 * n + 0.22 * Double(band)) + 0.07 * sin(5 * w + 1.1 * n)) * p.wobMul
                // In the band's own frame: a circle in the x–y plane, the bands stacked along z.
                var x = cos(w + turn), y = sin(w + turn), z = p.faceOn ? offset : offset + ripple
                let len = (x * x + y * y + z * z).squareRoot()
                let radius = p.faceOn ? ringRadius * (1 + ripple) : R
                x = x / len * radius; y = y / len * radius; z = z / len * radius
                // Lean the plane back, then look at it through the usual camera.
                let q = proj((x, y * cos(tilt) - z * sin(tilt), y * sin(tilt) + z * cos(tilt)))
                let d = min(1, max(0, (q.z / R + 1) / 2))
                f.dots.append(OrbDot(x: q.x, y: q.y, z: q.z / R, r: (p.rBase + p.rDepth * d) * (1 - 0.25 * edge) * rs,
                                     white: 0.52 - 0.44 * d + 0.18 * edge, a: 0.4 + 0.6 * d))
            }
        }
    }

    /// A flat outline that changes from circle to triangle to square and round again.
    private static func morph(_ f: inout OrbFrame, _ e: Double, _ n: Double, _ p: OrbParams) {
        func circle(_ u: Double) -> (Double, Double) {
            let a = -Double.pi / 2 + 2 * Double.pi * u
            return (0.24 * cos(a), 0.24 * sin(a))
        }
        func outline(_ pts: [(Double, Double)]) -> (Double) -> (Double, Double) {
            let closed = pts + [pts[0]]
            var lengths: [Double] = [], total = 0.0
            for i in 0..<(closed.count - 1) {
                let l = hypot(closed[i + 1].0 - closed[i].0, closed[i + 1].1 - closed[i].1)
                lengths.append(l); total += l
            }
            return { u in
                var left = fract(u) * total
                for i in 0..<lengths.count {
                    if left <= lengths[i] || i == lengths.count - 1 {
                        let t = lengths[i] > 0 ? min(1, left / lengths[i]) : 0
                        return (mix(closed[i].0, closed[i + 1].0, t), mix(closed[i].1, closed[i + 1].1, t))
                    }
                    left -= lengths[i]
                }
                return closed[0]
            }
        }
        let shapes: [(Double) -> (Double, Double)] = [
            circle,
            outline([(0, -0.26), (0.24, 0.16), (-0.24, 0.16)]),
            outline([(0, -0.2), (0.2, -0.2), (0.2, 0.2), (-0.2, 0.2), (-0.2, -0.2)]),
        ]
        let hold = 1.4, change = 0.9, slot = hold + change
        var time = n.truncatingRemainder(dividingBy: slot * 3)
        if time < 0 { time += slot * 3 }
        let index = min(2, Int(time / slot)), local = time - Double(index) * slot
        let t = local < hold ? 0 : smooth((local - hold) / change)
        let from = shapes[index], to = shapes[(index + 1) % 3]
        let count = max(6, Int((34 * p.iconD).rounded()))
        let breath = 1 + 0.02 * sin(n * 3.1)
        let r = max(0.35, p.rDot * 1.35 * p.spread * e)
        for k in 0..<count {
            let u = Double(k) / Double(count), a = from(u), b = to(u)
            f.dots.append(OrbDot(x: e / 2 + mix(a.0, b.0, t) * e * p.spread * breath,
                                 y: e / 2 + mix(a.1, b.1, t) * e * p.spread * breath, z: 0, r: r, white: 0.1, a: 1))
        }
    }
}

// MARK: - Drawing

/// Draws one frame of one figure into a SwiftUI canvas.
func drawOrb(_ ctx: inout GraphicsContext, mode: OrbMode, size: Double, seconds: Double, speed: Double = 1,
             ink: OrbInk, opacity: Double = 1, scale: Double = 1, blur: Double = 0) {
    guard opacity > 0.01 else { return }
    let p = OrbParams.tuned(mode, size: size)
    let frame = OrbFigure.frame(mode, size: size, time: seconds * p.speed * speed, p)
    ctx.drawLayer { layer in
        layer.opacity = opacity
        if blur > 0.05 { layer.addFilter(.blur(radius: blur)) }
        if scale != 1 {
            layer.translateBy(x: size / 2, y: size / 2)
            layer.scaleBy(x: scale, y: scale)
            layer.translateBy(x: -size / 2, y: -size / 2)
        }
        for l in frame.lines {
            var path = Path()
            path.move(to: CGPoint(x: l.x1, y: l.y1))
            path.addLine(to: CGPoint(x: l.x2, y: l.y2))
            layer.stroke(path, with: .color(ink.color(l.white).opacity(l.a)), lineWidth: l.w)
        }
        for d in frame.dots {
            layer.fill(Path(ellipseIn: CGRect(x: d.x - d.r, y: d.y - d.r, width: d.r * 2, height: d.r * 2)),
                       with: .color(ink.color(d.white).opacity(min(1, d.a))))
        }
    }
}

/// A fresh random order of the nine figures for every appearance of the orb. The first figure is
/// drawn from a shuffled bag of all nine, so each start differs from the one before and all nine
/// get a turn before any comes back. Main thread only.
enum OrbOrder {
    private static var bag: [OrbMode] = []
    private static var last: OrbMode?

    static func next() -> [OrbMode] {
        if bag.isEmpty {
            bag = OrbMode.allCases.shuffled()
            if bag.last == last, bag.count > 1 { bag.swapAt(0, bag.count - 1) }
        }
        let first = bag.removeLast()
        last = first
        var out = [first] + OrbMode.allCases.filter { $0 != first }.shuffled()
        while out.count < 54 {
            var round = OrbMode.allCases.shuffled()
            if round.first == out.last { round.swapAt(0, round.count - 1) }
            out += round
        }
        if out.first == out.last { out.removeLast() }
        return out
    }
}

/// Counts the island orb's frames while it is working, so the log can say whether the animation
/// ran smoothly — and, if not, whether the main thread was held up or the frames were just slow.
final class FrameProbe {
    static let shared = FrameProbe()
    private var running = false
    private var first = 0.0, last = 0.0, frames = 0, longest = 0.0, late = 0, slowest = 0.0, paintTotal = 0.0
    private var stall = 0.0                              // longest wait for the main thread
    private var pinger: DispatchSourceTimer?

    /// Main thread.
    func start() {
        guard !running else { return }
        running = true
        (first, last, frames, longest, late, slowest, paintTotal, stall) = (0, 0, 0, 0, 0, 0, 0, 0)
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            let asked = CACurrentMediaTime()
            DispatchQueue.main.async { if let self, self.running { self.stall = max(self.stall, CACurrentMediaTime() - asked) } }
        }
        timer.resume()
        pinger = timer
    }

    /// Main thread, once per frame drawn.
    func frame(paintTook: Double) {
        guard running else { return }
        let now = CACurrentMediaTime()
        if frames == 0 { first = now } else {
            let gap = now - last
            longest = max(longest, gap)
            if gap > 0.05 { late += 1 }
        }
        last = now; frames += 1; slowest = max(slowest, paintTook); paintTotal += paintTook
    }

    /// Main thread. A line for the log, or nil if there was nothing to measure.
    func stop() -> String? {
        guard running else { return nil }
        running = false
        pinger?.cancel(); pinger = nil
        guard frames > 1, last > first else { return frames == 0 ? "no frames drawn" : nil }
        func ms(_ v: Double) -> String { String(format: "%.0f ms", v * 1000) }
        return "\(frames) frames in \(String(format: "%.1f", last - first)) s (\(String(format: "%.0f", Double(frames - 1) / (last - first))) a second), "
            + "longest gap \(ms(longest)), \(late) gaps over 50 ms, drawing a frame took \(String(format: "%.1f", paintTotal / Double(frames) * 1000)) ms "
            + "(slowest \(ms(slowest))), main thread held up for at most \(ms(stall))"
    }
}

/// One order of figures per orb on screen, chosen when the orb first appears.
final class OrbDeck: ObservableObject {
    let order = OrbOrder.next()
}

/// The animated orb. With a `mode` it stays on that figure (and fades when the mode changes);
/// without one it starts on a random figure and keeps moving through all nine.
struct OrbView: View {
    var mode: OrbMode? = nil
    var size: CGFloat = 64
    var speed: Double = 1.6
    var ink: OrbInk = .onDark
    var probed = false                                   // the island's orb reports its frames to FrameProbe
    var paused = false                                   // stands still: for a window that can't be seen

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date()
    @State private var current: OrbMode?
    @State private var leaving: OrbMode?
    @State private var changed = Date.distantPast
    @StateObject private var deck = OrbDeck()
    private var order: [OrbMode] { deck.order }

    private static let hold = 1.15, fade = 0.4
    private static func ease(_ t: Double) -> Double { smooth(t) }

    var body: some View {
        Group {
            if reduceMotion {
                Canvas { ctx, _ in
                    drawOrb(&ctx, mode: mode ?? order.first ?? .globe, size: Double(size), seconds: 0.6, ink: ink)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { timeline in
                    Canvas { ctx, _ in paint(&ctx, at: timeline.date) }
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear { current = mode }
        .onChange(of: mode) { new in
            leaving = current
            current = new
            changed = Date()
        }
        .accessibilityHidden(true)
    }

    private func paint(_ ctx: inout GraphicsContext, at date: Date) {
        let paintBegan = CACurrentMediaTime()
        defer { if probed { FrameProbe.shared.frame(paintTook: CACurrentMediaTime() - paintBegan) } }
        let t = date.timeIntervalSince(began), s = Double(size)
        func pair(_ out: OrbMode, _ into: OrbMode, _ k: Double) {
            drawOrb(&ctx, mode: out, size: s, seconds: t, speed: speed, ink: ink, opacity: 1 - k, scale: 1 + 0.05 * k)
            drawOrb(&ctx, mode: into, size: s, seconds: t, speed: speed, ink: ink, opacity: k, scale: 0.94 + 0.06 * k,
                    blur: s * 0.04 * (1 - k))
        }
        func cycling(_ time: Double) -> (OrbMode, OrbMode, Double) {
            let slot = Self.hold + Self.fade, i = Int(time / slot), local = time - Double(i) * slot
            let k = local < Self.hold ? 0 : Self.ease((local - Self.hold) / Self.fade)
            return (order[i % order.count], order[(i + 1) % order.count], k)
        }
        let sinceChange = date.timeIntervalSince(changed)
        let (a, b, k): (OrbMode, OrbMode, Double) = mode.map { ($0, $0, 0) } ?? cycling(max(0, sinceChange > 1e6 ? t : sinceChange))
        let target = k > 0.5 ? b : a
        if sinceChange < 0.5, let leaving, leaving != target {            // the mode was just changed: fade across
            pair(leaving, target, Self.ease(sinceChange / 0.5))
        } else if k > 0 {
            pair(a, b, k)
        } else {
            drawOrb(&ctx, mode: a, size: s, seconds: t, speed: speed, ink: ink)
        }
    }
}

/// A still picture of one figure, for previews, the app icon and Reduce Motion.
struct OrbStill: View {
    var mode: OrbMode
    var size: CGFloat
    var seconds: Double = 0.6
    var ink: OrbInk = .onDark
    var body: some View {
        Canvas { ctx, _ in drawOrb(&ctx, mode: mode, size: Double(size), seconds: seconds, ink: ink) }
            .frame(width: size, height: size)
    }
}
