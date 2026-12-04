import SwiftUI

// MARK: - Moments between the badges (30 Nov 2026)
// Three sizes of win, one celebration per ride: a badge (rare, kept), a climb PR (earned by a clear margin),
// a level (every 500 km, 5,000 m, 25 hours, 25 rides). Each gets a burst of dots in the ride card's five
// stripe colours, sized to the win; none with Reduce Motion. Mock: the canvas's "Sixth pass".

/// A burst of round dots that shoot out, hang, then fall and fade. Drawn centred in a large, see-through
/// square so nothing it sits in clips it: place it with `.position` at the point it comes from.
struct DotBurst: View {
    /// Training wins (4 Dec 2026): a job done (small), the week done (bigger), the goal reached (the biggest of all);
    /// a goal marker gets the badge's burst.
    enum Size { case badge, pr, level, job, week, goal }

    let size: Size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false
    private let dots: [Dot]
    private let duration: Double

    static let extent: CGFloat = 1600

    struct Dot {
        let dx: CGFloat, dy: CGFloat, fall: CGFloat, r: CGFloat, delay: Double, color: Color
    }

    init(_ size: Size, seed: UInt64 = 7) {
        self.size = size
        var s = seed &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> CGFloat {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((s >> 33) % 10_000) / 10_000
        }
        // How many, how far, how big, how far they fall, how long: as tuned on the canvas.
        let (n, near, far, lift, small, big, fallMin, fallMax, dur): (Int, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Double)
        switch size {
        case .badge: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (96, 160, 620, 0, 7, 15, 340, 600, 3.6)
        case .level: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (40, 90, 260, 60, 6, 12, 170, 320, 2.9)
        case .pr: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (26, 45, 140, 20, 5, 10, 90, 170, 2.3)
        case .job: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (30, 50, 160, 20, 5, 10, 100, 190, 2.4)
        case .week: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (64, 120, 420, 40, 6, 13, 240, 440, 3.2)
        case .goal: (n, near, far, lift, small, big, fallMin, fallMax, dur) = (150, 180, 760, 0, 7, 17, 420, 720, 4.2)
        }
        duration = dur
        dots = (0..<n).map { i in
            // A badge fans upward from its line; the smaller ones burst all round.
            let fans = size == .badge || size == .goal
            let a = fans ? -CGFloat.pi * (0.02 + rnd() * 0.96) : rnd() * 2 * .pi
            let r = near + rnd() * (far - near)
            let squash: CGFloat = fans ? 1.15 : 0.8
            return Dot(dx: cos(a) * r, dy: sin(a) * r * squash - lift, fall: fallMin + rnd() * (fallMax - fallMin),
                       r: (small + rnd() * (big - small)) / 2, delay: Double(rnd()) * 0.15,
                       color: Theme.stripes[i % Theme.stripes.count])
        }
    }

    var body: some View {
        Group {
            if reduceMotion || finished {
                Color.clear
            } else {
                TimelineView(.animation) { tl in
                    Canvas { g, sz in
                        let t = tl.date.timeIntervalSince(start)
                        let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                        for d in dots {
                            let u = (t - d.delay) / duration
                            guard u > 0, u < 1 else { continue }
                            let (x, y, scale, alpha) = Self.place(d, u)
                            let rr = d.r * scale
                            g.fill(Path(ellipseIn: CGRect(x: c.x + x - rr, y: c.y + y - rr, width: rr * 2, height: rr * 2)),
                                   with: .color(d.color.opacity(alpha)))
                        }
                    }
                }
            }
        }
        .frame(width: Self.extent, height: Self.extent)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(duration + 0.2))
            finished = true
        }
    }

    /// Out fast and slowing to the top of the arc (the first 28%), then falling faster and faster; solid
    /// until the last 12%, then fading.
    private static func place(_ d: Dot, _ u: Double) -> (CGFloat, CGFloat, CGFloat, Double) {
        let split = 0.28
        if u < split {
            let p = CGFloat(1 - pow(1 - u / split, 3))
            return (d.dx * p, d.dy * p, 0.3 + 0.7 * p, 1)
        }
        let q = CGFloat((u - split) / (1 - split))
        let alpha = u < 0.88 ? 1 : max(0, 1 - (u - 0.88) / 0.12)
        return (d.dx * (1 + 0.12 * q), d.dy + d.fall * q * q, 1 - 0.15 * q, alpha)
    }
}

// MARK: - Levels

enum LevelText {
    /// "4,000 km", "30,000 m", "225 hours", "200 rides": the round number a level is.
    static func threshold(_ tally: String, _ v: Double) -> String {
        let n = Format.number(v, decimals: 0)
        switch tally {
        case "km": return "\(n) km"
        case "ascent": return "\(n) m"
        case "hours": return "\(n) hours"
        default: return "\(n) rides"
        }
    }

    /// "46 km to 4,000", "5.8 h to 225", "10 rides to 200".
    static func toNext(_ t: CollectionSummary.Levels.Tally) -> String {
        let next = Format.number(t.next, decimals: 0)
        switch t.id {
        case "km": return "\(Format.number(t.toNext, decimals: t.toNext < 10 ? 1 : 0)) km to \(next)"
        case "ascent": return "\(Format.number(t.toNext, decimals: 0)) m to \(next)"
        case "hours": return "\(Format.number(t.toNext, decimals: 1)) h to \(next)"
        default: return "\(Format.number(t.toNext, decimals: 0)) ride\(t.toNext == 1 ? "" : "s") to \(next)"
        }
    }
}

/// A level passed, as a sand chip: "4,000 KM · LEVEL 8".
struct LevelChip: View {
    let crossing: CollectionSummary.Levels.Crossing

    var body: some View {
        HStack(spacing: 6) {
            Text("\(crossing.level)").font(Theme.mono(10)).foregroundStyle(Theme.sand)
                .frame(width: 20, height: 20).background(Theme.cobalt, in: Circle())
            Text("\(LevelText.threshold(crossing.tally, crossing.threshold)) · level \(crossing.level)".uppercased())
                .font(Theme.mono(11)).tracking(1.2).foregroundStyle(Theme.ink)
        }
        .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
        .background(Theme.sand, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Level \(crossing.level): \(LevelText.threshold(crossing.tally, crossing.threshold))")
    }
}

/// On You's totals: the level, ten dots to the next one, and how far that is.
struct LevelLine: View {
    let tally: CollectionSummary.Levels.Tally
    var empty: Color = Color(hex: 0x3352A6)   // cobaltLine in design/tokens.json
    var text: Color = Color(hex: 0xE3E8F7)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The dots light one by one the first time you see them, and the next one pulses when you're within 5% of
    /// it (polish audit 17, 4 Dec 2026).
    @State private var lit = false
    @State private var pulse = false

    var body: some View {
        let filled = Int((tally.progress * 10).rounded(.down))
        let close = filled < 10 && tally.progress >= 0.95       // within 5% of the next level
        HStack(spacing: 8) {
            Text("LV \(tally.level)").font(Theme.mono(10)).tracking(1.2).foregroundStyle(Theme.ink)
                .padding(.horizontal, 7).padding(.vertical, 3).background(Theme.sand, in: Capsule())
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    let on = i < filled && (lit || reduceMotion)
                    Circle().fill(on ? Theme.sand : empty).frame(width: 6, height: 6)
                        .scaleEffect(on && !reduceMotion ? 1 : (i < filled ? 0.6 : 1))
                        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5)
                            .delay(0.3 + Double(i) * 0.07), value: lit)
                        .overlay {
                            if close && i == filled && !reduceMotion {
                                Circle().stroke(Theme.sand, lineWidth: 1.5)
                                    .scaleEffect(pulse ? 2 : 1).opacity(pulse ? 0 : 0.9)
                                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                            }
                        }
                }
            }
            Text(LevelText.toNext(tally)).font(Theme.mono(11)).foregroundStyle(text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(tally.level). \(LevelText.toNext(tally)).")
        .onFirstSeen {
            lit = true
            Task { try? await Task.sleep(for: .seconds(1.2)); pulse = true }
        }
    }
}

// MARK: - Climb PRs on the ride page

/// PRs (and near misses) on the climbs you repeat. A PR's chip pops with a few dots the first time you see it.
struct PRPanel: View {
    let rideId: String
    let prs: [RideProfile.PR]
    @Binding var scrub: Scrub
    @AppStorage("prs.seen") private var seen: String = ""
    @State private var fire = 0
    @State private var popped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MonoLabel(prs.contains { $0.kind == "pr" } ? "Climb PR" : "Close to a climb PR")
                .padding(.bottom, 8)
            ForEach(Array(prs.enumerated()), id: \.offset) { _, pr in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.snappy) { scrub = Scrub(idx: pr.a, span: pr.a...max(pr.a, pr.b), focus: "e") }
                } label: { row(pr) }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard()
        .onAppear {
            let ids = Set(seen.split(separator: ",").map(String.init))
            if prs.contains(where: { $0.kind == "pr" }) && !ids.contains(rideId) {
                seen = (ids.union([rideId])).sorted().suffix(200).joined(separator: ",")
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { popped = true }
                    fire += 1
                }
            } else {
                popped = true
            }
        }
        .sensoryFeedback(.success, trigger: fire)
    }

    private func row(_ pr: RideProfile.PR) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pr.name ?? "A climb you repeat").font(Theme.text(15, .semibold)).foregroundStyle(Theme.ink)
                    if let km = pr.km {
                        Text("\(Format.number(km, decimals: 1)) KM\(pr.grade.map { " · \(Format.number($0, decimals: 1))%" } ?? "")")
                            .font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
                    }
                }
                Spacer(minLength: 0)
                Text(Self.clock(pr.seconds)).font(Theme.hero(26)).foregroundStyle(Theme.ink)
                if pr.kind == "pr" {
                    Text("PR").font(Theme.mono(11)).tracking(1.2).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.stripes[3], in: Capsule())
                        .scaleEffect(popped ? 1 : 0.3).opacity(popped ? 1 : 0)
                        .overlay {
                            if fire > 0 { DotBurst(.pr, seed: UInt64(fire)).id(fire) }
                        }
                } else {
                    Text("CLOSE").font(Theme.mono(10)).tracking(1.2).foregroundStyle(Theme.inkMuted)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .overlay(Capsule().stroke(Theme.line))
                }
            }
            Text(line(pr)).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10).padding(.horizontal, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func line(_ pr: RideProfile.PR) -> String {
        let best = Self.clock(pr.bestBefore)
        let when = Date(timeIntervalSince1970: pr.bestBeforeStart).formatted(.dateTime.day().month(.abbreviated))
        if pr.kind == "pr" {
            let nth = pr.nth.map { $0 > 1 ? " Your \(Self.ordinal($0)) PR up here." : " Your first PR up here." } ?? ""
            return "\(pr.fasterS) s faster than your best, \(best) on \(when).\(nth)"
        }
        return "\(pr.fasterS) s faster than your best (\(best)). A PR takes \(pr.neededS) s: close."
    }

    static func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix)"
    }
}

/// Where a burst comes from: the first badge's mark, the first PR's chip, or the total that passed a level.
struct BurstOriginKey: PreferenceKey {
    static var defaultValue: [DotBurst.Size: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [DotBurst.Size: Anchor<CGPoint>], nextValue: () -> [DotBurst.Size: Anchor<CGPoint>]) {
        value.merge(nextValue()) { a, _ in a }
    }
}

/// A level for a narrow column (You's dark totals panel): the chip and dots, then how far to the next.
struct LevelStack: View {
    let tally: CollectionSummary.Levels.Tally

    var body: some View {
        let filled = Int((tally.progress * 10).rounded(.down))
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("LV \(tally.level)").font(Theme.mono(10)).tracking(1.2).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.sand, in: Capsule())
                HStack(spacing: 2) {
                    ForEach(0..<10, id: \.self) { i in
                        Circle().fill(i < filled ? Theme.sand : Theme.panelLine).frame(width: 5, height: 5)
                    }
                }
            }
            Text(LevelText.toNext(tally)).font(Theme.mono(10)).foregroundStyle(Theme.panelLabel).lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(tally.level). \(LevelText.toNext(tally)).")
    }
}

#if DEBUG
/// Dev only (`-burstDemo`): the three bursts over a still screen, replayed on tap.
struct BurstDemo: View {
    @State private var n = 0

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            VStack(spacing: 24) {
                Text("PR").font(Theme.mono(11)).padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.stripes[3], in: Capsule())
                    .overlay { if n > 0 { DotBurst(.pr, seed: UInt64(n + 3)).id("p\(n)") } }
                Text("4,001.7").font(Theme.hero(50)).foregroundStyle(.white).padding(16)
                    .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 22))
                    .overlay { if n > 0 { DotBurst(.level, seed: UInt64(n + 5)).id("l\(n)") } }
                Text("Badge earned").font(Theme.text(16, .semibold)).padding(14)
                    .background(Theme.sand, in: Capsule())
                    .overlay { if n > 0 { DotBurst(.badge, seed: UInt64(n + 7)).id("b\(n)") } }
            }
        }
        .onTapGesture { n += 1 }
        .task { try? await Task.sleep(for: .seconds(4)); n = 1 }   // after Kova's opening has gone
    }
}
#endif
