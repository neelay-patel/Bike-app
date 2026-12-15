import SwiftUI
import AVFoundation

// MARK: - Bigger moments (13 Dec 2026)
// One moment per ride, the biggest it earned, played once over the whole app when you first see the ride,
// before the new-ride card rises. As played on the canvas's "Celebrate" board:
//   aim passed (or the goal reached) → the goal card: your own goal card from You rises over a bloom of dots
//   a goal number up                 → Summit: Rohv's road climbs the screen and the number counts up
//   a badge                          → Bloom: dots fill the screen, then fall and fade
//   a climb PR                       → Ribbon: the card's five stripes sweep across carrying the PR
// Everything smaller (jobs, the week, levels) keeps the burst in the new-ride card. Sound only for the top
// two, and never on silent (the ambient audio category follows the switch). Each has its own haptic.
// Reduce Motion: no dots and no sweep, a soft fade, the haptic. No card was redesigned for these.

struct BigMoment: Identifiable, Equatable {
    enum Kind { case card, summit, bloom, ribbon }
    let id = UUID()
    let kind: Kind
    /// The goal win it's for (card, summit).
    var win: CollectionSummary.Win?
    /// Ribbon's words, Bloom's label for VoiceOver.
    var label = ""

    static func == (a: BigMoment, b: BigMoment) -> Bool { a.id == b.id }

    /// The biggest moment these rides earned, or nil: the new-ride card's own burst is enough.
    static func pick(wins: [CollectionSummary.Win], badges: [CollectionSummary.Badge],
                     prs: [CollectionSummary.ClimbPR]) -> BigMoment? {
        if let w = wins.first(where: { $0.kind == "goal" }) ?? wins.first(where: { $0.kind == "marker" }) {
            return BigMoment(kind: .card, win: w, label: w.title)
        }
        if let w = wins.filter({ $0.kind == "step" }).max(by: { gain($0) < gain($1) }) {
            return BigMoment(kind: .summit, win: w, label: w.title)
        }
        if let b = badges.first { return BigMoment(kind: .bloom, label: "Badge earned: \(b.title)") }
        if let pr = prs.max(by: { $0.fasterS < $1.fasterS }) {
            let name = (pr.name ?? "A climb you repeat").uppercased()
            return BigMoment(kind: .ribbon, label: "CLIMB PR · \(name) · \(pr.fasterS) S FASTER")
        }
        return nil
    }

    /// How far a step went, as a share of where it stood (so watts and km/h compare).
    private static func gain(_ w: CollectionSummary.Win) -> Double {
        guard let v = w.value, let b = w.before, b > 0 else { return 0 }
        return (v - b) / b
    }

    /// How long it plays before it goes on its own; nil waits for a tap.
    var duration: Double? {
        switch kind {
        case .ribbon: return 1.9
        case .bloom: return 2.6
        case .summit, .card: return nil
        }
    }
}

/// The moment itself, over everything (tab bar too). `done` puts it away.
struct BigMomentView: View {
    @EnvironmentObject var model: AppModel
    let moment: BigMoment
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Not under Rohv's opening: it waits for it, as the new-ride card does.
    @Environment(\.openingDone) private var openingDone
    @State private var start: Date?
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let start {
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        // Reduce Motion: straight to how it ends, faded in below.
                        let t = reduceMotion ? 10 : tl.date.timeIntervalSince(start)
                        scene(t: t, size: geo.size)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .opacity(reduceMotion ? (shown ? 1 : 0) : 1)
        // The goal card has buttons of its own: there, a tap on the dimmed screen closes it.
        .contentShape(Rectangle())
        .onTapGesture { if moment.kind != .card { close() } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .task(id: openingDone) {
            guard openingDone, start == nil else { return }
            start = Date()
            withAnimation(.easeOut(duration: 0.4)) { shown = true }
            MomentFeel.play(moment.kind)
            if let d = moment.duration {
                try? await Task.sleep(for: .seconds(d + (reduceMotion ? 0.6 : 0)))
                close()
            }
        }
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.25)) { done() }
    }

    @ViewBuilder private func scene(t: Double, size: CGSize) -> some View {
        switch moment.kind {
        case .ribbon: RibbonScene(t: t, size: size, text: moment.label, still: reduceMotion)
        case .bloom: BloomScene(t: t, size: size, still: reduceMotion).accessibilityLabel(moment.label)
        case .summit: SummitScene(t: t, size: size, win: moment.win, kmh: model.today?.goal?.markers.first { $0.name == moment.win?.title }?.id == "sustained" ? model.today?.goal?.kmh : nil, still: reduceMotion,
                                  close: close)
        case .card: GoalCardScene(t: t, size: size, win: moment.win, still: reduceMotion, close: close)
        }
    }
}

/// Ease out, cubic, clamped: how the canvas eased everything.
private func ease(_ x: Double) -> Double { 1 - pow(1 - min(max(x, 0), 1), 3) }

// MARK: Ribbon (a climb PR)

private struct RibbonScene: View {
    let t: Double, size: CGSize, text: String, still: Bool

    var body: some View {
        let ms = t * 1000
        let y = size.height * 250 / 844
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { i in
                    let inP = ease((ms - Double(i) * 70) / 600)
                    let outP = ease((ms - 1250 - Double(i) * 50) / 500)
                    Theme.stripes[i].frame(width: size.width + 120, height: 14)
                        .offset(x: still ? 0 : -520 + 520 * inP + 560 * outP)
                }
            }
            .rotationEffect(.degrees(-7))
            .opacity(still ? 0.9 : 1)
            .position(x: size.width / 2, y: y + 35)

            let s = still ? 1 : ease((ms - 350) / 350) * (1 - ease((ms - 1300) / 300))
            Text(text).font(Theme.mono(12)).tracking(1.7).foregroundStyle(Theme.surface)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Theme.panel, in: Capsule())
                .frame(maxWidth: size.width - 40)
                .scaleEffect(s)
                .position(x: size.width / 2, y: y + 32)
                .accessibilityLabel(text.capitalized)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

// MARK: Bloom (a badge), and the dots under the goal card

/// Dots thrown from one point, falling under gravity, fading after `fadeStart` (the canvas's makeDots).
private struct ThrownDots: View {
    let t: Double, origin: CGPoint, count: Int, speed: ClosedRange<Double>, up: Double, seed: UInt64
    var fadeStart = 1.3

    private struct Dot { let vx: Double, vy: Double, r: Double, delay: Double, color: Color }

    private var dots: [Dot] {
        var s = seed &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double((s >> 33) % 10_000) / 10_000
        }
        return (0..<count).map { i in
            let a = rnd() * 2 * .pi
            let v = speed.lowerBound + rnd() * (speed.upperBound - speed.lowerBound)
            return Dot(vx: cos(a) * v, vy: sin(a) * v - up, r: (5 + rnd() * 5) / 2, delay: rnd() * 0.12,
                       color: Theme.stripes[i % Theme.stripes.count])
        }
    }

    var body: some View {
        let all = dots
        Canvas { g, _ in
            let alpha = max(0, 1 - max(0, t - fadeStart) / 0.9)
            guard alpha > 0 else { return }
            for d in all {
                let T = max(0, t - d.delay)
                let x = origin.x + d.vx * T * (1 - 0.25 * T)
                let y = origin.y + d.vy * T + 0.5 * 820 * T * T
                g.fill(Path(ellipseIn: CGRect(x: x - d.r, y: y - d.r, width: d.r * 2, height: d.r * 2)),
                       with: .color(d.color.opacity(alpha)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BloomScene: View {
    let t: Double, size: CGSize, still: Bool

    var body: some View {
        if still {
            Color.clear
        } else {
            ThrownDots(t: t, origin: CGPoint(x: size.width * 0.5, y: size.height * 0.36), count: 110,
                       speed: 300...900, up: 280, seed: 21)
        }
    }
}

// MARK: Summit (a goal number up)

private struct SummitScene: View {
    let t: Double, size: CGSize
    let win: CollectionSummary.Win?
    let kmh: TrainGoal.Kmh?
    let still: Bool
    let close: () -> Void

    /// Rohv's own mark (14 Dec 2026: the first Summit was a hand-drawn zigzag that read as cheap next to the logo):
    /// on graphite, as the opening screen draws it, each leg a little quicker as the road narrows, then the summit
    /// lands with its ring. The number counts up under it.
    private static let legs: [(start: Double, ms: Double)] = [(150, 500), (610, 420), (990, 340), (1290, 280)]
    private static let landing = 1560.0

    var body: some View {
        let ms = still ? 10_000 : t * 1000
        let drawn = Self.legs.map { CGFloat(ease((ms - $0.start) / $0.ms)) }
        let dot = CGFloat(still ? 1 : spring((ms - Self.landing) / 420))
        let ringT = CGFloat(min(max((ms - Self.landing - 150) / 900, 0), 1))
        let mark = min(size.width * 0.5, size.height * 0.26)
        ZStack {
            Theme.panel.opacity(ease(ms / 300))
            RohvMark(size: mark, drawn: drawn, dot: dot, ringT: still ? 0 : ringT)
                .position(x: size.width / 2, y: size.height * 0.3)
            words(ms).frame(width: size.width - 48)
                .position(x: size.width / 2, y: size.height * 0.3 + mark / 2 + 150)
                .opacity(ease((ms - 1700) / 500))
            Text("Tap to close").font(Theme.text(13)).foregroundStyle(Theme.panelLabel)
                .position(x: size.width / 2, y: size.height - 60)
                .opacity(ease((ms - 2300) / 400))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { close() }
    }

    /// The summit's landing: a little past full size, then settling (the opening's spring, on this clock).
    private func spring(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        return x >= 1.6 ? 1 : 1 - exp(-5 * x) * cos(7.5 * x)
    }

    private var unit: String { win?.unit ?? "" }
    private var decimals: Int { unit == "W" ? 0 : 1 }
    private func n(_ v: Double) -> String { Format.number(v, decimals: decimals) }

    @ViewBuilder private func words(_ ms: Double) -> some View {
        VStack(spacing: 6) {
            MonoLabel("\(win?.title ?? "Your goal") · your goal", color: Theme.panelLabel)
            if let v = win?.value {
                let from = win?.before ?? v
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(n(from + (v - from) * ease((ms - 1750) / 1100)))
                    Text(unit)
                }
                .font(Theme.hero(64)).foregroundStyle(.white).monospacedDigit()
            }
            if let line = upLine {
                Text(line).font(Theme.heading(26)).foregroundStyle(Theme.stripes[3]).multilineTextAlignment(.center)
            }
            if let k = kmh, k.gainKmh > 0.05 {
                Text("About \(Format.number(k.gainKmh, decimals: 1)) km/h faster on your own since your goal began: \(Format.number(k.fromKmh, decimals: 1)) → \(Format.number(k.nowKmh, decimals: 1)).")
                    .font(Theme.text(14)).foregroundStyle(Theme.panelLabel).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "Up 3 W. 8 W to your 162 aim."
    private var upLine: String? {
        guard let v = win?.value, let b = win?.before else { return nil }
        var s = "Up \(n(v - b)) \(unit)."
        if let aim = win?.target, aim > v { s += " \(n(aim - v)) \(unit) to your \(n(aim)) aim." }
        return s
    }

    private var spoken: String {
        let what = win.flatMap { w in w.value.map { "\(w.title) up to \(n($0)) \(unit)." } } ?? "Your goal number is up."
        return what + " " + (upLine ?? "") + " Double tap to close."
    }
}

// MARK: Goal card (an aim passed, or the goal reached)

/// Your own goal card from You rises over a bloom of dots, with a sheen; under it, what you did and, for a
/// passed aim, raising it. Nothing new to design: the card is the one you know.
private struct GoalCardScene: View {
    @EnvironmentObject var model: AppModel
    let t: Double, size: CGSize
    let win: CollectionSummary.Win?
    let still: Bool
    let close: () -> Void
    @State private var cardH: CGFloat = 0

    private var marker: TrainGoal.Marker? {
        guard let w = win, w.kind == "marker" else { return nil }
        return model.today?.goal?.markers.first { $0.name == w.title }
    }

    var body: some View {
        let ms = still ? 10_000 : t * 1000
        let p = ease((ms - 250) / 700)
        ZStack {
            Theme.panel.opacity(0.84 * ease(ms / 350)).onTapGesture(perform: close)
            if !still {
                ThrownDots(t: t, origin: CGPoint(x: size.width / 2, y: size.height * 0.43), count: 120,
                           speed: 350...950, up: 260, seed: 33)
            }
            VStack(spacing: 14) {
                MonoLabel(win?.kind == "goal" ? "Goal reached!" : "Aim passed", color: Theme.sand)
                if let h = model.you?.headline {
                    // The card as it is in You, made smaller if it must be so all of it, and the buttons, fit.
                    let fit = cardH > 0 ? min(1, max(0.6, (size.height - 330) / cardH)) : 1
                    HeadlineCard(headline: h)
                        .overlay { Sheen(run: true, delay: 0.9).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)) }
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }
                        .scaleEffect(fit, anchor: .top)
                        .frame(height: cardH > 0 ? cardH * fit : nil, alignment: .top)
                        .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
                }
                if let line {
                    Text(line).font(Theme.heading(24)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    if let m = marker, let aims = m.nextAims, !aims.isEmpty {
                        Menu {
                            ForEach(Array(aims.enumerated()), id: \.offset) { i, aim in
                                Button("\(Format.number(aim, decimals: m.unit == "W" ? 0 : m.unit == "km/h" ? 1 : 2)) \(m.unit) · \(i == 0 ? "a steady step" : "a big step")") {
                                    Task {
                                        try? await APIClient().raiseAim(m.id, to: aim)
                                        await model.refresh()
                                    }
                                    close()
                                }
                            }
                        } label: {
                            Text("Raise my aim").font(Theme.text(15, .semibold)).foregroundStyle(Theme.surface)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(Theme.cobalt, in: Capsule())
                        }
                    }
                    Button(action: close) {
                        Text(marker?.nextAims?.isEmpty == false ? "Not now" : "Lovely")
                            .font(Theme.text(15, .semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(Theme.surface, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 64).padding(.bottom, 40)
            .frame(width: size.width, height: size.height)
            .offset(y: 80 * (1 - p))
            .scaleEffect(0.9 + 0.1 * p)
            .opacity(p)
        }
    }

    /// "Punch: 273 W, past your 223 W aim."
    private var line: String? {
        guard let w = win else { return nil }
        if w.kind == "goal" { return "\(w.title). You did it." }
        guard let v = w.value else { return w.title }
        let u = w.unit ?? ""
        let d = u == "W" ? 0 : 1
        var s = "\(w.title): \(Format.number(v, decimals: d)) \(u)"
        if let aim = w.target { s += ", past your \(Format.number(aim, decimals: d)) \(u) aim" }
        return s + "."
    }
}

// MARK: Sound and haptics

/// Each moment's feel: a haptic always, and for the top two a short chime made on the phone (as on the canvas).
@MainActor enum MomentFeel {
    static func play(_ kind: BigMoment.Kind) {
        switch kind {
        case .ribbon:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            after(0.4) { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
        case .bloom:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            after(0.12) { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        case .summit:
            MomentSound.shared.chime(at: 1.25, sparkle: false)     // the high note as the summit lands (1.56 s)
            after(1.6) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        case .card:
            MomentSound.shared.chime(at: 0.1, sparkle: true)
            after(0.25) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            after(0.9) { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        }
    }

    private static func after(_ s: Double, _ f: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(s))
            f()
        }
    }
}

/// A rising four-note chime (C, E, G, high C), soft and short, rendered into a buffer here: no sound files.
/// It plays in the ambient category, so the silent switch silences it and music keeps playing under it.
@MainActor final class MomentSound {
    static let shared = MomentSound()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var wired = false

    func chime(at offset: Double, sparkle: Bool) {
        let session = AVAudioSession.sharedInstance()
        // A session followed with spoken cues owns the audio: leave it be.
        guard session.category != .playback else { return }
        var notes: [(at: Double, f: Double, len: Double, vol: Double)] =
            zip([1046.5, 1318.5, 1568, 2093], [0, 0.11, 0.22, 0.4]).map { (offset + $1, $0, 1.4, 0.09) }
        if sparkle { notes += [(0.75, 2637, 1.2, 0.035), (0.85, 3136, 1.2, 0.026)] }
        do {
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true)
            if !wired {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                wired = true
            }
            if !engine.isRunning { try engine.start() }
            guard let buffer = render(notes) else { return }
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            player.play()
        } catch {}
    }

    /// Triangle waves, a 12 ms rise and an exponential fall, as the canvas's Web Audio made them.
    private func render(_ notes: [(at: Double, f: Double, len: Double, vol: Double)]) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let total = (notes.map { $0.at + $0.len }.max() ?? 0) + 0.1
        let frames = AVAudioFrameCount(total * rate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let out = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = frames
        for i in 0..<Int(frames) { out[i] = 0 }
        for n in notes {
            let first = Int(n.at * rate), count = Int(n.len * rate)
            for j in 0..<count where first + j < Int(frames) {
                let t = Double(j) / rate
                let phase = (t * n.f).truncatingRemainder(dividingBy: 1)
                let tri = 4 * abs(phase - 0.5) - 1
                let rise = min(1, t / 0.012)
                let fall = pow(0.0001 / n.vol, max(0, t - 0.012) / (n.len - 0.012))
                out[first + j] += Float(tri * n.vol * rise * fall)
            }
        }
        return buf
    }
}

#if DEBUG
/// Dev only: `-momentDemo card|summit|bloom|ribbon` plays one over the app once it has loaded.
struct MomentDemo: View {
    @EnvironmentObject var model: AppModel
    let kind: String
    var body: some View {
        Color.clear.allowsHitTesting(false).task {
            try? await Task.sleep(for: .seconds(4))
            let wins = model.collection?.wins ?? []
            switch kind {
            case "card": model.bigMoment = BigMoment(kind: .card, win: wins.last { $0.kind == "marker" })
            case "summit": model.bigMoment = BigMoment(kind: .summit, win: wins.last { $0.kind == "step" })
            case "bloom": model.bigMoment = BigMoment(kind: .bloom, label: "Badge earned")
            default: model.bigMoment = BigMoment(kind: .ribbon, label: "CLIMB PR · DAGMAR WALL · 12 S FASTER")
            }
        }
    }
}
#endif
