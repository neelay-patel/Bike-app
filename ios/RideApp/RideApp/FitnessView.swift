import SwiftUI

/// Is it going the right way? (27 Nov 2026, canvas "Fourth pass".) HRV, resting heart rate, VO2 max and
/// Cardio Recovery as weeks of dots: each column a week's 4-week average, the column 13 weeks back in grey,
/// this week's coloured by better or worse, your best topped in yellow. Arrows follow the number; colour
/// and words say better or worse (resting heart rate going down is better). From GET /v1/recovery's
/// `fitness`; only ever shown to the rider, never on a share image.

enum FitnessColors {
    static let worse = Color(hex: 0xC2304D)
    static let yellow = Color(hex: 0xF2C230)
    static let pink = Color(hex: 0xF2A3B8)
    static let dim = Color(hex: 0xD8CFD1)
    static let then = Color(hex: 0x9A8F93)

    static func status(_ s: String) -> Color {
        switch s {
        case "better": Theme.cobalt
        default: Theme.inkSoft      // a dip is said in ink, not alarm red (polish audit 03, 4 Dec 2026)
        }
    }

    /// The row's word, friendlier than the engine's: "Dipped" rather than "Worse".
    static func word(_ row: RecoverySummary.Fitness.Row) -> String {
        switch row.status {
        case "better": "Getting better"
        case "worse": "Dipped"
        case "steady": "Holding"
        default: row.word
        }
    }

    /// Short and lower case, for the small charts: "holding", "dipped", "better".
    static func shortWord(_ row: RecoverySummary.Fitness.Row) -> String {
        switch row.status {
        case "better": "better"
        case "worse": "dipped"
        case "steady": "holding"
        default: ""
        }
    }
}

/// The fitness headline, leading with what's going well (polish audit 03): "HRV is holding steady. Three dipped a
/// little." rather than "0 of 4 getting better".
enum FitnessWords {
    static func headline(_ f: RecoverySummary.Fitness) -> String {
        let rows = f.rows.filter { $0.status != "unknown" }
        guard !rows.isEmpty else { return f.text ?? "" }
        let better = rows.filter { $0.status == "better" }
        let steady = rows.filter { $0.status == "steady" }
        let dipped = rows.filter { $0.status == "worse" }
        if better.count == rows.count { return "All \(spell(rows.count)) getting better!" }
        if dipped.count == rows.count { return "All \(spell(rows.count)) dipped a little." }
        var out: [String] = []
        if !better.isEmpty { out.append("\(names(better)) \(better.count == 1 ? "is" : "are") getting better.") }
        if !steady.isEmpty { out.append("\(names(steady)) \(steady.count == 1 ? "is" : "are") holding steady.") }
        if !dipped.isEmpty {
            out.append(dipped.count == 1 ? "\(dipped[0].short) dipped a little." : "\(spell(dipped.count).capitalized) dipped a little.")
        }
        return out.joined(separator: " ")
    }

    private static func names(_ rows: [RecoverySummary.Fitness.Row]) -> String {
        let n = rows.map(\.short)
        return n.count <= 1 ? (n.first ?? "") : n.dropLast().joined(separator: ", ") + " and " + n.last!
    }

    private static func spell(_ n: Int) -> String {
        ["no", "one", "two", "three", "four", "five", "six"][min(n, 6)]
    }
}

/// Columns of dots, one per week, rising in a column at a time.
struct DotWeeks: View {
    let row: RecoverySummary.Fitness.Row
    var last: Int? = nil          // only the last n weeks
    var rows = 8
    var dot: CGFloat = 7
    var gap: CGFloat = 2
    var now: Color
    var dim = FitnessColors.dim
    var then = FitnessColors.then
    var best: Color? = FitnessColors.yellow
    var columnGap: CGFloat? = nil
    /// The scale's foot, below the lowest week, so a small change isn't drawn as a big one (zone 2 watts, 14 Dec 2026).
    var floor: Double? = nil
    /// A week with no number shows one dot of this colour, a baseline, instead of nothing.
    var emptyDot: Color? = nil
    @State private var shown = false

    private var start: Int { last.map { max(0, row.weeks.count - $0) } ?? 0 }

    var body: some View {
        let weeks = Array(row.weeks[start...])
        let known = weeks.compactMap { $0 }
        let lo = min(floor ?? .infinity, known.min() ?? 0), hi = known.max() ?? 1
        HStack(alignment: .bottom, spacing: columnGap ?? 0) {
            ForEach(weeks.indices, id: \.self) { j in
                let i = start + j
                let n = weeks[j].map { 1 + Int((($0 - lo) / max(hi - lo, 0.0001) * Double(rows - 1)).rounded()) } ?? 0
                let isLast = i == row.weeks.count - 1
                let base = isLast ? now : (i == row.thenIndex ? then : dim)
                VStack(spacing: gap) {
                    ForEach(0..<n, id: \.self) { k in
                        Circle()
                            .fill(k == 0 && i == row.bestIndex && !isLast && best != nil ? best! : base)
                            .frame(width: dot, height: dot)
                    }
                    if n == 0, let emptyDot { Circle().fill(emptyDot).frame(width: dot, height: dot) }
                }
                .frame(maxWidth: columnGap == nil ? .infinity : nil)
                .scaleEffect(x: 1, y: shown ? 1 : 0.01, anchor: .bottom)
                .opacity(shown ? 1 : 0)
                .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.15 + Double(j) * 0.025), value: shown)
            }
        }
        .frame(height: CGFloat(rows) * (dot + gap), alignment: .bottom)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

/// Press or drag across a row of week columns to read that week's value, with a tick for each column passed;
/// the row's best sits at the top left (polish audit 07 and 16, 4 Dec 2026).
struct WeekPicker<Chart: View>: View {
    let row: RecoverySummary.Fitness.Row
    @ViewBuilder var chart: Chart
    @State private var picked: Int?

    var body: some View {
        chart
            .overlay(alignment: .topLeading) {
                if picked == nil {
                    Text("BEST \(FitnessFormat.value(row.best, row.decimals))")
                        .font(Theme.mono(9.5)).tracking(1).foregroundStyle(Theme.label)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Theme.surface.opacity(0.9), in: Capsule())
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                GeometryReader { geo in
                    let n = max(1, row.weeks.count)
                    let w = geo.size.width / CGFloat(n)
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                        if let i = picked, i < row.weeks.count {
                            Rectangle().fill(Theme.ink.opacity(0.08))
                                .frame(width: w, height: geo.size.height)
                                .offset(x: CGFloat(i) * w)
                            Text(label(i)).font(Theme.mono(10.5)).foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .fixedSize()
                                .offset(x: min(max(0, CGFloat(i) * w - 50), geo.size.width - 150), y: -26)
                        }
                    }
                    // A tap shows that week for a moment; press and hold, then drag, to run along the weeks.
                    // (A plain drag would take the page's scroll.)
                    .onTapGesture { p in pick(min(n - 1, max(0, Int(p.x / w))), linger: true) }
                    .gesture(LongPressGesture(minimumDuration: 0.25)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .onChanged { v in
                            if case .second(true, let drag?) = v { pick(min(n - 1, max(0, Int(drag.location.x / w))), linger: false) }
                        }
                        .onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { picked = nil } })
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
    }

    @State private var hide: Task<Void, Never>?

    private func pick(_ i: Int, linger: Bool) {
        picked = i
        hide?.cancel()
        guard linger else { return }
        hide = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }
        }
    }

    private func label(_ i: Int) -> String {
        let back = row.weeks.count - 1 - i
        let day = Calendar.current.date(byAdding: .day, value: -7 * back, to: Date()) ?? Date()
        let when = back == 0 ? "THIS WEEK" : day.formatted(.dateTime.month(.abbreviated).day()).uppercased()
        let v = row.weeks[i].map { FitnessFormat.value($0, row.decimals) + (row.unit.isEmpty ? "" : " " + row.unit) } ?? "no reading"
        return "\(when) · \(v)"
    }
}

/// The arrow in its disc: the number's direction, coloured by better or worse.
struct FitnessArrow: View {
    let direction: String
    let status: String
    var size: CGFloat = 26

    var body: some View {
        let fg = status == "steady" || status == "unknown" ? Theme.label : FitnessColors.status(status)
        let bg: Color = status == "better" ? Color(hex: 0xE3E8F7) : Color(hex: 0xECE6E7)
        Image(systemName: direction == "up" ? "arrow.up" : direction == "down" ? "arrow.down" : "minus")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(bg, in: Circle())
            .accessibilityHidden(true)
    }
}

enum FitnessFormat {
    static func value(_ v: Double, _ decimals: Int) -> String { Format.number(v, decimals: decimals) }
    static func unit(_ u: String) -> String { u }
}

// MARK: - You

/// The fitness and recovery card in You.
struct FitnessSection: View {
    let recovery: RecoverySummary
    let fitness: RecoverySummary.Fitness
    @State private var open: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Fitness and recovery").font(Theme.heading(28)).foregroundStyle(Theme.ink)
            if fitness.text != nil {
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(fitness.rows) { FitnessArrow(direction: $0.direction, status: $0.status) }
                    }
                    Text(FitnessWords.headline(fitness) + (fitness.since.map { " Since \($0)." } ?? ""))
                        .font(Theme.text(16, .medium)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4).padding(.bottom, 6)
                .accessibilityElement(children: .combine)
            }
            ForEach(fitness.rows) { row in
                Divider().overlay(Theme.line)
                rowView(row)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy) { open = open == row.kind ? nil : row.kind } }
            }
            legend.padding(.top, 8)
            Text(recovery.disclaimer).font(Theme.mono(11)).foregroundStyle(Theme.label).padding(.top, 2)
        }
        .padding(16)
        .surfaceCard()
    }

    private func rowView(_ row: RecoverySummary.Fitness.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.name).font(Theme.text(15, .semibold)).foregroundStyle(Theme.ink)
                    MonoLabel(row.sub).font(Theme.mono(10))
                }
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(FitnessFormat.value(row.now, row.decimals))
                        .font(Theme.text(30, .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                    Text(row.unit).font(Theme.text(12)).foregroundStyle(Theme.label)
                }
            }
            WeekPicker(row: row) {
                DotWeeks(row: row, now: FitnessColors.status(row.status))
            }
            months(row)
            (Text(FitnessColors.word(row)).font(Theme.text(14, .semibold)) + Text(" · " + row.text).font(Theme.text(14)))
                .foregroundStyle(FitnessColors.status(row.status))
                .fixedSize(horizontal: false, vertical: true)
            if open == row.kind, let detail = detail(row) {
                Text(detail).font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.name), \(FitnessFormat.value(row.now, row.decimals)) \(row.unit). \(FitnessColors.word(row)), \(row.text).")
    }

    /// Month names under the columns, where a month starts.
    private func months(_ row: RecoverySummary.Fitness.Row) -> some View {
        let n = row.weeks.count
        let cal = Calendar.current
        let today = Date()
        let names: [String] = (0..<n).map { i in
            guard i > 0, i < n - 1,
                  let d = cal.date(byAdding: .day, value: -7 * (n - 1 - i), to: today),
                  let p = cal.date(byAdding: .day, value: -7, to: d),
                  cal.component(.month, from: d) != cal.component(.month, from: p) else { return "" }
            return d.formatted(.dateTime.month(.abbreviated)).uppercased()
        }
        return HStack(spacing: 0) {
            ForEach(names.indices, id: \.self) { i in
                Text(names[i]).font(Theme.mono(9)).foregroundStyle(Theme.label)
                    .fixedSize().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }

    /// Today's reading and its usual range, when you tap a row.
    private func detail(_ row: RecoverySummary.Fitness.Row) -> String? {
        let t: RecoverySummary.Trend? = switch row.kind {
        case "hrv_sdnn": recovery.hrvSdnn
        case "resting_hr": recovery.restingHr
        case "vo2max": recovery.vo2max
        case "hr_recovery_1min": recovery.hrRecovery1Min
        default: nil
        }
        var parts: [String] = []
        if let t, let latest = t.latest {
            parts.append("Latest reading \(FitnessFormat.value(latest, row.decimals)) \(row.unit)")
            if let lo = t.low, let hi = t.high {
                parts.append("usual lately \(FitnessFormat.value(lo, row.decimals))–\(FitnessFormat.value(hi, row.decimals))")
            }
        }
        if let then = row.then {
            parts.append("\(row.thenMonth): \(FitnessFormat.value(then, row.decimals))")
        }
        parts.append("best \(FitnessFormat.value(row.best, row.decimals))")
        var s = parts.joined(separator: " · ") + "."
        if row.kind == "vo2max", let note = recovery.vo2max.note { s += " " + note }
        return s
    }

    private var legend: some View {
        HStack(spacing: 14) {
            key(FitnessColors.then, fitness.since?.uppercased() ?? "THEN")
            key(Theme.cobalt, "THIS WEEK")
            key(FitnessColors.yellow, "YOUR BEST")
        }
        .accessibilityHidden(true)
    }

    private func key(_ c: Color, _ s: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(s).font(Theme.mono(10)).tracking(1).foregroundStyle(Theme.label)
        }
    }
}

// MARK: - Efforts

/// The fitness card at the foot of Efforts: cobalt, dot grid, a big count and four tiny week charts.
struct FitnessCard: View {
    let fitness: RecoverySummary.Fitness

    var body: some View {
        Button { TabRouter.shared.tab = 2 } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    MonoLabel("Your fitness" + (fitness.since.map { " · since \($0)" } ?? ""), color: Theme.cobaltSoft)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.cobaltSoft)
                }
                Text(FitnessWords.headline(fitness)).font(Theme.heading(26)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                // The four week charts: a little bigger since 1 Dec 2026 (dots 5 not 4, 5 rows not 4, the number 24 not
                // 21), so they're easier to read; the card had room.
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                    ForEach(fitness.rows) { row in
                        HStack(alignment: .bottom, spacing: 9) {
                            DotWeeks(row: row, last: 14, rows: 5, dot: 5, gap: 2,
                                     now: row.status == "better" ? FitnessColors.yellow
                                        : row.status == "worse" ? Color(hex: 0xB9C6EC) : .white,
                                     dim: Color(hex: 0x5B74BD), then: Color(hex: 0xB9C6EC), best: nil, columnGap: 1.2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(FitnessFormat.value(row.now, row.decimals)).font(Theme.hero(24)).foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Text(row.short.uppercased()).font(Theme.mono(10.5)).tracking(1).foregroundStyle(Theme.cobaltSoft)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Text(FitnessColors.shortWord(row)).font(Theme.text(12, .medium))
                                    .foregroundStyle(row.status == "better" ? FitnessColors.yellow : .white)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DotGround().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your fitness: \(FitnessWords.headline(fitness)) Opens You.")
    }
}

/// Cobalt with a grid of soft dots, like the card's map.
private struct DotGround: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.cobalt))
            let step: CGFloat = 16
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = step / 2
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1.4, y: y - 1.4, width: 2.8, height: 2.8)),
                             with: .color(Color(hex: 0x3352A6)))
                    x += step
                }
                y += step
            }
        }
    }
}

/// "How was your ride?" at the end of Efforts: the one thing the data can't tell, for the newest ride, until
/// it's answered. The same answers as the ride's full read; they shape the next days and the hard sessions'
/// watts. Once answered, it says what changed, and folds away the next day.
struct RideFeelCard: View {
    let ride: RideSummary
    @EnvironmentObject var model: AppModel
    @AppStorage("efforts.feelAnswered") private var answered = ""   // "rideId|yyyy-MM-dd"
    @State private var note: TrainNote?
    @State private var saving = false
    /// A tap that didn't save: said, not swallowed (3 Dec 2026: the taps did nothing, silently).
    @State private var failed = false
    /// The tap shown at once while it saves (4 Dec 2026: the button took ~3 s to light up).
    @State private var pending: (feel: String, hurts: Bool)?

    private var today: String { Date().formatted(.iso8601.year().month().day()) }
    private var answeredHereToday: Bool {
        answered == "\(ride.rideId)|\(today)" || (note.map { answered == "\($0.rideId)|\(today)" } ?? false)
    }
    private var show: Bool {
        guard let n = note else { return false }
        return n.feel == nil || answeredHereToday
    }

    var body: some View {
        Group {
            if show, let n = note { card(n) }
        }
        .task(id: ride.rideId) { note = try? await APIClient().rideNote(ride.rideId) }
    }

    private func card(_ n: TrainNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CoachDisc(size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("How was your ride?").font(Theme.heading(26)).foregroundStyle(Theme.ink)
                    MonoLabel(day + " · the one thing your data can't tell").font(Theme.mono(10))
                }
            }
            HStack(spacing: 8) {
                ForEach(["easy", "good", "hard", "wrecked"], id: \.self) { f in
                    let on = (pending?.feel ?? n.feel?.feel) == f
                    Button { Task { await set(f, hurts: pending?.hurts ?? n.feel?.hurts ?? false) } } label: {
                        Text(f.capitalized).font(Theme.text(14, on ? .semibold : .medium))
                            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 46)
                            .background(on ? Color(hex: 0xE3E8F7) : Theme.surface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(on ? Theme.cobalt : Theme.line, lineWidth: on ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            let hurts = pending?.hurts ?? n.feel?.hurts ?? false
            if n.feel == nil || hurts {
                Button { Task { await set(pending?.feel ?? n.feel?.feel ?? "good", hurts: !hurts) } } label: {
                    Label(hurts ? "Something hurts (tap to clear)" : "Something hurts",
                          systemImage: hurts ? "checkmark.circle.fill" : "bandage")
                        .font(Theme.text(13, .medium)).foregroundStyle(FitnessColors.worse).frame(minHeight: 36)
                }
                .buttonStyle(.plain)
            }
            if failed {
                Label("That didn't save. Tap again?", systemImage: "exclamationmark.circle")
                    .font(Theme.text(13, .medium)).foregroundStyle(FitnessColors.worse)
            }
            if n.feel == nil {
                Text("Your answer shapes the next few days, and the watts of your hard sessions.")
                    .font(Theme.text(12)).foregroundStyle(Theme.label)
            } else {
                Label(n.feelNote ?? "Thanks: the next days take it into account.", systemImage: "checkmark")
                    .font(Theme.text(14)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: 22)
        .transition(.opacity)
        // A soft tap as the answer lights up, before it's saved (polish audit 12).
        .sensoryFeedback(.impact(weight: .light), trigger: pending?.feel) { _, new in new != nil }
        .sensoryFeedback(.error, trigger: failed) { _, new in new }
    }

    private var day: String {
        let d = Date(timeIntervalSince1970: ride.summary.start)
        if Calendar.current.isDateInToday(d) { return "Today's ride" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday's ride" }
        return d.formatted(.dateTime.weekday(.wide)) + "'s ride"
    }

    private func set(_ f: String, hurts: Bool) async {
        withAnimation(.snappy(duration: 0.2)) { pending = (f, hurts); failed = false }
        saving = true
        defer { saving = false; pending = nil }
        if let n = try? await APIClient().setFeel(ride.rideId, feel: f, hurts: hurts) {
            failed = false
            withAnimation(.snappy) { note = n }
            // The note's own id: the ride's id moves when another device's copy merges in.
            answered = "\(n.rideId)|\(today)"
            await model.refresh()
        } else {
            withAnimation(.snappy) { failed = true }
        }
    }
}

// MARK: - Coach

/// How recovered you look today (HRV and resting heart rate against your usual range), in Coach under
/// today's session: it's about today, not the trend (moved from You, 27 Nov 2026).
struct ReadinessLine: View {
    let readiness: RecoverySummary.Readiness

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 3) {
                MonoLabel("Recovery today")
                Text(readiness.text).font(Theme.text(14)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch readiness.status {
        case "good": Theme.cobalt
        case "watch": Color(hex: 0xB07A1E)
        case "strained": FitnessColors.worse
        default: Theme.line
        }
    }
}

#if DEBUG
/// Dev only (`-fitnessDemo`): the Efforts fitness card with made-up numbers, to look at its layout.
struct FitnessCardDemo: View {
    private static let json = """
    {"rows":[
     {"kind":"hrv","name":"Heart rate variability","short":"HRV","sub":"","weeks":[38,39,41,40,42,41,43,42,44,43,42,44,45,44.8],"now":44.8,"then":38,"then_month":"Sep","then_index":0,"best":45,"best_index":12,"unit":"ms","decimals":1,"higher_is_better":true,"status":"better","direction":"up","word":"","text":""},
     {"kind":"rhr","name":"Resting heart rate","short":"Resting HR","sub":"","weeks":[56,56,55,55,54,55,54,53,53,54,53,52,52,52],"now":52,"then":56,"then_month":"Sep","then_index":0,"best":52,"best_index":13,"unit":"bpm","decimals":0,"higher_is_better":false,"status":"better","direction":"down","word":"","text":""},
     {"kind":"vo2","name":"VO2 max","short":"VO2 max","sub":"","weeks":[42.1,42.3,42.2,42.6,42.8,42.7,43,43.1,42.9,43,42.8,42.9,42.9,42.9],"now":42.9,"then":42.1,"then_month":"Sep","then_index":0,"best":43.1,"best_index":7,"unit":"","decimals":1,"higher_is_better":true,"status":"steady","direction":"flat","word":"","text":""},
     {"kind":"cardio","name":"Cardio Recovery","short":"Cardio rec.","sub":"","weeks":[31,30,32,31,30,29,30,29,28,29,28,27,28,27],"now":27,"then":31,"then_month":"Sep","then_index":0,"best":32,"best_index":2,"unit":"bpm","decimals":0,"higher_is_better":true,"status":"worse","direction":"down","word":"","text":""}
    ],"better":2,"counted":4,"since":"Sep","text":"2 of 4 getting better"}
    """

    var body: some View {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let f = try! d.decode(RecoverySummary.Fitness.self, from: Data(Self.json.utf8))
        return ZStack {
            Theme.ground.ignoresSafeArea()
            FitnessCard(fitness: f).padding(.horizontal, 16)
        }
    }
}
#endif
