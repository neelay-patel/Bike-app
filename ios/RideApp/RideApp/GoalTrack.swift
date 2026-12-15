import SwiftUI

/// A goal marker's track (polish audit 01, 4 Dec 2026): where you started, where you are, the aim. The bar fills
/// from the start value, so labelling the start keeps 151 of 162 W from reading as "a quarter of the way".
struct GoalTrack: View {
    let progress: Double          // 0...1 from the start value to the aim
    let reached: Bool
    let start: Double?
    let current: Double?
    let target: Double?
    var decimals = 0
    var unit = ""
    var dark = false              // on the dark panel (You) or a light card (Coach)
    var on = true                 // drawn (false before it first comes into view)
    var fill: Animation? = nil

    private var summit: Color { Theme.stripes[3] }
    private var track: Color { dark ? Theme.panelLine : Theme.surfaceSelected }
    private var bar: Color { reached ? summit : (dark ? Theme.cobaltSoft : Theme.cobalt) }
    private var label: Color { dark ? Theme.panelLabel : Theme.inkMuted }
    private var strong: Color { dark ? .white : Theme.ink }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let p = on ? min(1, max(0, progress)) : 0
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(track).frame(height: 6)
                    Capsule().fill(bar).frame(width: max(6, w * p), height: 6)
                    if !reached {
                        Rectangle().fill(label).frame(width: 2, height: 16)                      // the start
                        Rectangle().fill(summit).frame(width: 2, height: 16).offset(x: w - 2)    // the aim
                        Circle().fill(bar).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(dark ? Theme.panel : Theme.surface, lineWidth: 3))
                            .offset(x: min(w - 14, max(0, w * p - 7)))
                    }
                }
                .frame(height: 16)
                .animation(fill, value: on)
            }
            .frame(height: 16)
            HStack {
                if reached {
                    if let t = target { Text("AIM \(fmt(t))") }
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                        Text(overText.map { "MET · \($0)" } ?? "MET")
                    }
                    .foregroundStyle(strong)
                } else {
                    if let s = start { Text("START \(fmt(s))") }
                    Spacer()
                    if let g = gainText { Text(g).foregroundStyle(dark ? Theme.cobaltSoft : Theme.cobalt) }
                    Spacer()
                    if let t = target { Text("AIM \(fmt(t))") }
                }
            }
            .font(Theme.mono(10.5)).foregroundStyle(label).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func fmt(_ v: Double) -> String { Format.number(v, decimals: v.rounded() == v ? 0 : decimals) }

    /// "+4 W SO FAR" once you've moved on from the start; "0.13 UNDER START" after a dip, so a knob parked at the
    /// start doesn't look like no change.
    private var gainText: String? {
        guard let s = start, let c = current, c != s else { return nil }
        let g = abs(c - s)
        let shown = decimals > 0 && g < 1 ? Format.number(g, decimals: decimals) : Format.number(g.rounded(), decimals: 0)
        guard shown != "0" else { return nil }
        let u = unit.isEmpty ? "" : " \(unit)"
        return c > s ? "+\(shown)\(u) SO FAR" : "\(shown)\(u) UNDER START"
    }

    private var overText: String? {
        guard let c = current, let t = target, c > t else { return nil }
        let o = c - t
        let shown = decimals > 0 && o < 1 ? Format.number(o, decimals: decimals) : Format.number(o.rounded(), decimals: 0)
        return "\(shown)\(unit.isEmpty ? "" : " \(unit)") OVER"
    }

    private var spoken: String {
        if reached { return "Aim met" + (overText.map { ", \($0.lowercased())" } ?? "") }
        var parts: [String] = []
        if let s = start { parts.append("started at \(fmt(s))") }
        if let c = current { parts.append("now \(fmt(c))") }
        if let t = target { parts.append("aim \(fmt(t))") }
        return parts.joined(separator: ", ")
    }
}


// MARK: - Raising a passed aim (13 Dec 2026)

/// "Raise the aim" on a goal number's row once it's past its aim, in You's goal card and Coach's: until you pick,
/// it stays. Two next aims (a steady step, a big step) or keep the one you have.
struct RaiseAimButton: View {
    let marker: TrainGoal.Marker
    @Binding var raising: TrainGoal.Marker?

    var body: some View {
        Button("Raise the aim") { raising = marker }
            .buttonStyle(SecondaryButton(color: Theme.cobalt))
            .accessibilityHint("Past your \(marker.name.lowercased()) aim: pick the next one, or keep it")
    }
}

extension View {
    /// The choices behind "Raise the aim": the two next aims, keep the one you have, or not now.
    func raiseAimDialog(_ raising: Binding<TrainGoal.Marker?>, model: AppModel) -> some View {
        let d = { (m: TrainGoal.Marker, v: Double) in Format.number(v, decimals: m.unit == "W" || m.unit == "%" ? 0 : m.unit == "km/h" ? 1 : 2) }
        return confirmationDialog(raising.wrappedValue.map { "A new aim for \($0.name.lowercased())" } ?? "",
                                  isPresented: Binding(get: { raising.wrappedValue != nil },
                                                       set: { if !$0 { raising.wrappedValue = nil } }),
                                  titleVisibility: .visible, presenting: raising.wrappedValue) { m in
            ForEach(Array((m.nextAims ?? []).enumerated()), id: \.offset) { i, aim in
                Button("\(d(m, aim)) \(m.unit) · \(i == 0 ? "a steady step" : "a big step")") {
                    Task {
                        try? await APIClient().raiseAim(m.id, to: aim)
                        await model.refresh()
                    }
                }
            }
            if let t = m.target {
                Button("Keep \(d(m, t)) \(m.unit)") {
                    Task {
                        try? await APIClient().keepAim(m.id)
                        await model.refresh()
                    }
                }
            }
            Button("Not now", role: .cancel) {}
        } message: { m in
            Text("You're at \(d(m, m.current ?? 0)) \(m.unit), past your \(d(m, m.target ?? 0)) \(m.unit) aim. Pick the next one, or keep it and put the work elsewhere; your start stays where the goal began.")
        }
    }
}
