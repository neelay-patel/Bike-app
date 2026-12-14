import SwiftUI

// Rohv (1 Dec 2026; the app was Kova from 19 Nov, and the company is now Kova Labs): the app's name, its mark and the
// opening screen. The mark is "B7" from the design canvas (page v9): a road of four straight legs with round ends,
// narrowing as it climbs, its turns on two lines that meet at a yellow summit, each leg raised by half the difference
// in width so the tops meet at every turn. The app icon is the same drawing (scripts/make_icon.swift); keep the two in
// step. The name is set in lower case, IBM Plex Sans semibold, tight.

private let summit = Theme.stripes[3]   // the ribbon's yellow: the summit dot

/// The mark's geometry, in the icon's 1024 square (top-down).
enum RohvRoad {
    static let widths: [CGFloat] = [112, 90, 72, 56]
    static let dot = CGPoint(x: 512, y: 262)
    static let dotRadius: CGFloat = 66
    /// The part of the 1024 square the mark fills, so it sits snugly wherever it's drawn.
    static let frame = CGRect(x: 110, y: 190, width: 750, height: 750)

    private static func turn(_ i: Int) -> CGPoint {
        let y = 880 - 120 * CGFloat(i)
        let x0: CGFloat = i % 2 == 0 ? 170 : 860
        return CGPoint(x: x0 + (512 - x0) * (880 - y) / 680, y: y)
    }

    /// Each leg: start, end, width.
    static let legs: [(CGPoint, CGPoint, CGFloat)] = (0..<4).map { i in
        var a = turn(i)
        if i > 0 { a.y -= (widths[i - 1] - widths[i]) / 2 }   // raised so the tops meet
        return (a, turn(i + 1), widths[i])
    }
}

private struct RoadLeg: Shape {
    let a: CGPoint, b: CGPoint
    func path(in rect: CGRect) -> Path {
        let s = rect.width / RohvRoad.frame.width
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: (q.x - RohvRoad.frame.minX) * s, y: (q.y - RohvRoad.frame.minY) * s) }
        var path = Path()
        path.move(to: p(a))
        path.addLine(to: p(b))
        return path
    }
}

/// The mark: the road up to the summit. `drawn` says how much of each leg is drawn and `dot` the summit's scale
/// (both for the opening screen); `ring` plays the summit's ring as it lands. All drawn by default.
struct RohvMark: View {
    var size: CGFloat = 112
    var color: Color = .white
    var drawn: [CGFloat] = [1, 1, 1, 1]
    var dot: CGFloat = 1
    var ring = false
    /// The ring's spread, 0 to 1, for a scene driven by its own clock (the Summit moment, 14 Dec 2026); `ring`
    /// otherwise.
    var ringT: CGFloat? = nil

    var body: some View {
        let s = size / RohvRoad.frame.width
        ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { i in
                let (a, b, w) = RohvRoad.legs[i]
                RoadLeg(a: a, b: b)
                    .trim(from: 0, to: drawn[i])
                    .stroke(color, style: StrokeStyle(lineWidth: w * s, lineCap: .round))
                    .opacity(drawn[i] > 0 ? 1 : 0)
            }
            let r = RohvRoad.dotRadius * s
            let c = CGPoint(x: (RohvRoad.dot.x - RohvRoad.frame.minX) * s, y: (RohvRoad.dot.y - RohvRoad.frame.minY) * s)
            Circle()
                .stroke(summit, lineWidth: 3)
                .frame(width: 2 * r, height: 2 * r)
                .scaleEffect(ringT.map { 0.6 + 2.6 * $0 } ?? (ring ? 3.2 : 0.6))
                .opacity(ringT.map { $0 > 0 ? 0.7 * (1 - $0) : 0 } ?? (ring ? 0 : (dot > 0 ? 0.7 : 0)))
                .offset(x: c.x - r, y: c.y - r)
            Circle()
                .fill(summit)
                .frame(width: 2 * r, height: 2 * r)
                .scaleEffect(dot)
                .offset(x: c.x - r, y: c.y - r)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// The name as it's set: lower case, Plex Sans semibold, tight.
struct RohvName: View {
    var size: CGFloat = 56
    var color: Color = .white
    var body: some View {
        Text("rohv").font(Theme.text(size, .semibold)).tracking(-0.035 * size).foregroundStyle(color)
            .accessibilityLabel("Rohv. Your riding, in full colour.")
    }
}

/// Rohv's tagline (2 Dec 2026): "Your riding," then "in full colour." in the ribbon's colours, each rising as it
/// fades in. `shown` is how many of the two lines are in. On the opening every launch, and on the welcome.
struct RohvTagline: View {
    var shown = 2
    var size: CGFloat = 34

    /// The ribbon's colours in its own order, left to right: blue, red, yellow, green (black can't show on graphite).
    /// Soft bands: each colour holds for most of its stretch, with short blends where two meet.
    static let fullColour: LinearGradient = {
        let (blue, red, yellow, green) = (Theme.stripes[0], Theme.stripes[1], Theme.stripes[3], Theme.stripes[4])
        return LinearGradient(stops: [
            .init(color: blue, location: 0), .init(color: blue, location: 0.16),
            .init(color: red, location: 0.30), .init(color: red, location: 0.44),
            .init(color: yellow, location: 0.58), .init(color: yellow, location: 0.72),
            .init(color: green, location: 0.86), .init(color: green, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }()

    var body: some View {
        VStack(spacing: 2) {
            Text("Your riding,").foregroundStyle(Color(hex: 0xE2DADC))
                .opacity(shown >= 1 ? 1 : 0).offset(y: shown >= 1 ? 0 : 8)
            Text("in full colour.").foregroundStyle(Self.fullColour)
                .opacity(shown >= 2 ? 1 : 0).offset(y: shown >= 2 ? 0 : 8)
        }
        .font(Theme.heading(size)).multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Your riding, in full colour.")
    }
}

/// The opening screen: the road draws leg by leg, a little quicker as it narrows, the summit lands with a ring, then
/// the name arrives letter by letter, each one rising and sharpening out of a soft blur, then the tagline, held long
/// enough to take in, then it fades into the app. A tap skips it. On graphite, like the launch screen underneath, so there's no flash.
struct RohvOpening: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: [CGFloat] = [0, 0, 0, 0]
    @State private var dot: CGFloat = 0
    @State private var ring = false
    @State private var letters = 0          // how many of r, o, h, v are in
    @State private var tagline = 0          // how many of the tagline's two lines are in
    @State private var finished = false
    @State private var leaving = false
    @State private var gone = false

    private static let name = Array("rohv")
    private static let nameSize: CGFloat = 76

    /// Leaving in two steps so it doesn't feel sudden: the mark and name lift and fade first, then the graphite
    /// fades slowly to show the app, with the status bar coming back as it goes. `done` removes the screen once
    /// it's invisible.
    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeIn(duration: 0.35)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.easeInOut(duration: 0.8)) { gone = true }
            try? await Task.sleep(for: .milliseconds(850))
            done()
        }
    }

    var body: some View {
        ZStack {
            Theme.panel.ignoresSafeArea().opacity(gone ? 0 : 1)
            VStack(spacing: 34) {
                RohvMark(size: 150, drawn: drawn, dot: dot, ring: ring)
                HStack(spacing: 0) {
                    ForEach(Array(Self.name.enumerated()), id: \.offset) { i, ch in
                        let on = i < letters
                        Text(String(ch))
                            .font(Theme.text(Self.nameSize, .semibold)).foregroundStyle(.white)
                            .opacity(on ? 1 : 0)
                            .blur(radius: on ? 0 : 10)
                            .offset(y: on ? 0 : 14)
                            .scaleEffect(on ? 1 : 0.92, anchor: .bottom)
                    }
                }
                .tracking(-0.035 * Self.nameSize)
                RohvTagline(shown: tagline)
            }
            .scaleEffect(leaving ? 1.06 : 1)
            .opacity(leaving ? 0 : 1)
        }
        .statusBarHidden(!leaving)   // the app's status bar is dark-on-light; on graphite it would vanish
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .allowsHitTesting(!leaving)   // once it's going, taps reach the app underneath
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rohv. Your riding, in full colour.")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the app")
        .task {
            if reduceMotion {
                drawn = [1, 1, 1, 1]
                dot = 1
                letters = Self.name.count
                tagline = 2
                try? await Task.sleep(for: .milliseconds(2800))
            } else {
                try? await Task.sleep(for: .milliseconds(350))   // let iOS's own launch zoom finish first
                for (i, ms) in [500, 420, 340, 280].enumerated() {   // each leg a little quicker as the road narrows
                    withAnimation(.timingCurve(0.45, 0, 0.55, 1, duration: Double(ms) / 1000)) { drawn[i] = 1 }
                    try? await Task.sleep(for: .milliseconds(ms - 40))
                }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.55)) { dot = 1 }
                try? await Task.sleep(for: .milliseconds(150))
                withAnimation(.easeOut(duration: 0.9)) { ring = true }
                try? await Task.sleep(for: .milliseconds(250))
                for i in 1...Self.name.count {
                    withAnimation(.easeOut(duration: 0.6)) { letters = i }
                    try? await Task.sleep(for: .milliseconds(140))
                }
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(.easeOut(duration: 0.8)) { tagline = 1 }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeOut(duration: 1.0)) { tagline = 2 }
                try? await Task.sleep(for: .milliseconds(2000))
            }
            finish()
        }
    }
}

/// Settings › About Rohv: the name and what it's for.
struct AboutRohvView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel)
                        RohvMark(size: 34)
                    }
                    .frame(width: 52, height: 52)
                    Text("About ").font(Theme.heading(42)).foregroundStyle(Theme.ink)
                        + Text("rohv").font(Theme.text(40, .semibold)).foregroundStyle(Theme.ink)
                }
                .padding(.top, 8)
                Text("Say it like rove: to ride far, wherever the road goes. Every ride from every device, merged into one, and read for what makes you better:")
                    .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    row("Further", "Ride longer, and enjoy it.")
                    row("Faster", "Keep up, then lead.")
                    row("Stronger", "More power when it counts.")
                    climb
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Made by Kova Labs in Toronto.")
                        .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    MonoLabel(AppVersion.text)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .background(Theme.ground.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ word: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(word).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
            Text(line).font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .surfaceCard(radius: 16)
        .accessibilityElement(children: .combine)
    }

    /// The last: on graphite, in the summit's yellow.
    private var climb: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Climbs").font(Theme.text(16, .semibold)).foregroundStyle(summit)
                Text("Rise to the climb.").font(Theme.text(14)).foregroundStyle(Theme.panelLabel)
            }
            Spacer(minLength: 0)
            RohvMark(size: 34)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Version 0.1 (2)": the version and the build number (CURRENT_PROJECT_VERSION, raised for every TestFlight upload),
/// so a tester can say which build they have. Shown in Settings and About Rohv.
enum AppVersion {
    static var text: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        #if DEBUG
        return "Version \(version) (\(build)) · debug"
        #else
        return "Version \(version) (\(build))"
        #endif
    }
}

/// The About Rohv row in Settings.
struct AboutRohvRow: View {
    var body: some View {
        NavigationLink {
            AboutRohvView()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.panel)
                    RohvMark(size: 22)
                }
                .frame(width: 34, height: 34)
                Text("About Rohv").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Theme.label)
            }
            .padding(14)
            .surfaceCard(radius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
