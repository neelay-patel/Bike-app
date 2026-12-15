import SwiftUI

/// You (18 Nov 2026): your rider card first (top trumps), then the four headline numbers and the goal's
/// targets, fitness and recovery, badges, personal bests and the home loop. Your rides, their cards and the
/// tallies they add up to live in Efforts (12 Dec 2026).
/// Everything comes from the server's rules (rideengine/analysis/headline.py, records.py), not an AI model.
struct YouView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var router = TabRouter.shared
    /// Changed when you leave the tab, so coming back to You opens its main page, not Settings or whatever
    /// was open (2 Dec 2026). The stack is rebuilt while the tab is hidden, so nothing visibly jumps.
    @State private var stack = 0

    var body: some View {
        NavigationStack {
            ScrollViewReader { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // No big title (20 Nov 2026): the rider card leads.
                    if model.you?.updating == true {
                        MonoLabel("Working in new rides…", color: Theme.cobalt).padding(.horizontal, 4)
                    }
                    // Sources sit behind the gear (27 Nov 2026): once connected you rarely need them. One Settings
                    // page, sources first, pushed rather than a sheet (2 Dec 2026): a back button and the edge swipe,
                    // nothing to drag down near the top of the screen.
                    HStack {
                        StatusLine()
                        Spacer(minLength: 0)
                        NavigationLink { SettingsView() } label: {
                            Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(Theme.cobalt)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Settings")
                    }

                    // Your top-trumps card first: the fun bit about you.
                    if model.collection != nil || model.you != nil {
                        RiderCardSection()
                    }
                    if let headline = model.you?.headline {
                        SectionTitle("Your four numbers")
                        HeadlineCard(headline: headline)
                    }
                    if let recovery = model.recovery, let f = recovery.fitness, !f.rows.isEmpty {
                        FitnessSection(recovery: recovery, fitness: f)
                    } else if let recovery = model.recovery, recovery.hasAnything {
                        RecoverySection(recovery: recovery)
                    }
                    // The collection and the tallies moved to Efforts (12 Dec 2026); badges and bests stay here.
                    if let c = model.collection, !c.badges.isEmpty {
                        SectionTitle("Badges")
                        Text("\(c.rider.badgesEarned) of \(c.rider.badgesTotal) earned: your latest, then the closest.")
                            .font(Theme.text(14)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 4)
                        BadgeGrid(badges: c.badges, rides: model.rides)
                    }
                    if let you = model.you, you.all.rides > 0 {
                        BestsCabinet(bests: you.bests, rides: model.rides)
                        // Prizes are put away (18 Nov 2026) until there's a fun engagement model to bring them
                        // back into; PrizeShelf and the server's milestones are kept for then.
                        if let home = you.routes?.first(where: \.home) {
                            HomeLoopLink(route: home, rides: model.rides)
                        }
                    } else if model.problem == nil && !model.isLoading {
                        Text("Your personal bests show up here once rides arrive.")
                            .font(Theme.text(15)).foregroundStyle(Theme.inkMuted)
                            .padding(.vertical, 24)
                    }
                    GarminDerivedNote().padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.ground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await model.refresh() }
            }
        }
        .id(stack)
        .onChange(of: router.tab) { old, new in
            if old == 2 && new != 2 { stack += 1 }
        }
    }

    /// "2025-03-29" → "March 2025"
    static func month(_ iso: String) -> String? {
        day(iso)?.formatted(.dateTime.month(.wide).year())
    }

    static func day(_ iso: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: iso)
    }
}

/// Your collection on You: folded to one line until opened, then every effort by month, as cards or a
/// list, with false starts behind a switch (as Efforts had it until 27 Nov 2026).
struct YouCollection: View {
    @EnvironmentObject var model: AppModel
    /// Called after folding, to bring the fan back into view.
    var onFold: () -> Void = {}
    /// Not kept between visits (7 Dec 2026): once opened it stayed open, and the fan was never seen again. You
    /// rebuilds its page when you leave the tab, so the collection is folded each time you come back.
    @State private var open = false
    @AppStorage("rides.showHidden") private var showHidden = false
    @State private var deleting: RideSummary?

    private var visible: [RideSummary] { model.rides.filter { $0.hidden == nil } }
    private var efforts: [RideSummary] { visible.filter { $0.effort == nil || $0.effort == $0.rideId } }
    private var hiddenCount: Int { model.rides.count - visible.count }

    private func folded(_ ride: RideSummary) -> (falseStarts: Int, parts: Int) {
        let mine = model.rides.filter { $0.effort == ride.rideId && $0.rideId != ride.rideId }
        return (mine.filter { $0.hidden != nil }.count, mine.filter { $0.hidden == nil }.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if open {
                EffortCollection(efforts: showHidden ? model.rides : efforts, showingHidden: showHidden,
                                 folded: folded, delete: { deleting = $0 }, fold: fold)
                if hiddenCount > 0 {
                    Toggle(isOn: $showHidden) {
                        Text("Show \(hiddenCount) false starts and empty recordings")
                            .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    }
                    .tint(Theme.cobalt).padding(14).surfaceCard(radius: 16)
                }
                Button { fold() } label: {
                    Label("Fold the collection", systemImage: "chevron.up").font(Theme.text(14, .medium))
                        .foregroundStyle(Theme.cobalt).frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                // Folded: the latest three cards fanned out, so the collection shows itself (polish audit 09).
                Button { withAnimation(.snappy) { open = true } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Your collection").font(Theme.heading(28)).foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            Text("Open").font(Theme.text(14, .medium)).foregroundStyle(Theme.cobalt)
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.cobalt)
                        }
                        MonoLabel(line)
                        CardFan(rides: Array(efforts.prefix(3)), cards: cardsById)
                            .padding(.top, 10)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Your collection, \(line). Opens every card.")
            }
        }
        .confirmationDialog("Delete this ride?", isPresented: Binding(get: { deleting != nil },
                                                                      set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { ride in
            Button("Delete ride", role: .destructive) {
                Task { await model.run("Couldn't delete the ride") { try await APIClient().deleteRide(ride.rideId) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ride in
            Text(DeleteRide.message(ride))
        }
    }

    private func fold() {
        withAnimation(.snappy) { open = false }
        onFold()
    }

    private var cardsById: [String: CollectionSummary.BinderCard] {
        Dictionary((model.collection?.binder ?? []).flatMap(\.cards).map { ($0.rideId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var line: String {
        let cal = Calendar.current
        let month = efforts.filter { cal.isDate($0.date, equalTo: .now, toGranularity: .month) }.count
        let n = efforts.count
        return "\(n) card\(n == 1 ? "" : "s")" + (month > 0 ? " · \(month) this month" : "")
    }
}

/// Three ride cards fanned like a hand of cards, the newest in front; they deal out from a stack the first time
/// they're seen.
private struct CardFan: View {
    let rides: [RideSummary]
    let cards: [String: CollectionSummary.BinderCard]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dealt = false

    var body: some View {
        // Back to front: the oldest of the three on the left, then the right, the newest in the middle on top.
        let order: [(Int, CGFloat, CGFloat)] = [(2, -1, -8), (1, 1, 8), (0, 0, 0)]
        GeometryReader { geo in
            let w = min(118, geo.size.width / 3)
            ZStack {
                ForEach(order, id: \.0) { i, side, angle in
                    if rides.indices.contains(i) {
                        let r = rides[i]
                        MiniCard(card: cards[r.rideId] ?? EffortCollection.placeholder(r), hours: r.summary.movingH)
                            .frame(width: w)
                            .shadow(color: Theme.ink.opacity(0.16), radius: 6, y: 3)
                            .rotationEffect(.degrees(dealt ? angle : 0), anchor: .bottom)
                            .offset(x: dealt ? side * w * 0.82 : 0, y: dealt && side != 0 ? 6 : 0)
                            .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.72)
                                .delay(0.2 + Double(2 - i) * 0.08), value: dealt)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 196)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onFirstSeen { dealt = true }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Theme.heading(26)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 4).padding(.top, 14)
    }
}

// MARK: - The four

/// The one card to keep checking: four numbers, each with where it started, where it is and the
/// goal's target, and the one thing to work on next. Tap a number for its history and what it means.
struct HeadlineCard: View {
    @EnvironmentObject var model: AppModel
    let headline: YouSummary.Headline
    @State private var open: String?
    @State private var settingGoal = false
    @State private var confirmEnd = false
    @State private var shown = false
    /// A passed aim being raised (13 Dec 2026): the button on its row.
    @State private var raising: TrainGoal.Marker?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    MonoLabel(headline.goal == nil ? "Your four numbers" : "Your goal", color: Theme.cobaltSoft)
                    Text(headline.goal?.title ?? "Get these four up and you're riding faster and further.")
                        .font(Theme.heading(headline.goal == nil ? 22 : 28)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    if let by = headline.goal?.readyBy.flatMap(YouView.day) {
                        Text("Ready by \(by.formatted(.dateTime.day().month(.wide).year()))")
                            .font(Theme.mono(12)).foregroundStyle(Theme.panelLabel)
                    }
                    // The goal is in km/h, so its progress is too (12 Dec 2026), worked out by the engine.
                    if headline.goal != nil, let k = model.today?.goal?.kmh {
                        Text("About \(Format.number(k.gainKmh, decimals: 1)) km/h faster on your own so far: \(Format.number(k.fromKmh, decimals: 1)) → \(Format.number(k.nowKmh, decimals: 1)) km/h.")
                            .font(Theme.text(14)).foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    }
                }
                Spacer(minLength: 8)
                Menu {
                    Button(headline.goal == nil ? "Set a goal" : "Change goal") { settingGoal = true }
                    // A passed aim raises the bar, the rider's pick (12 Dec 2026); the start stays where the goal began.
                    ForEach((model.today?.goal?.markers ?? []).filter { !($0.nextAims ?? []).isEmpty }, id: \.id) { m in
                        Menu("Raise the \(m.name.lowercased()) aim") {
                            ForEach(Array((m.nextAims ?? []).enumerated()), id: \.offset) { i, aim in
                                Button("\(Format.number(aim, decimals: m.unit == "W" ? 0 : m.unit == "km/h" ? 1 : 2)) \(m.unit) · \(i == 0 ? "a steady step" : "a big step")") {
                                    Task {
                                        try? await APIClient().raiseAim(m.id, to: aim)
                                        await model.refresh()
                                    }
                                }
                            }
                        }
                    }
                    if headline.goal != nil {
                        Button("End goal", role: .destructive) { confirmEnd = true }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundStyle(Theme.panelLabel)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Goal options")
            }

            VStack(spacing: 0) {
                ForEach(Array(headline.metrics.enumerated()), id: \.element.id) { i, m in
                    MetricRow(metric: m, shown: shown, open: open == m.id, order: i,
                              raise: model.today?.goal?.markers.first { $0.id == m.id && !($0.nextAims ?? []).isEmpty },
                              raising: $raising)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy) { open = open == m.id ? nil : m.id } }
                    if i < headline.metrics.count - 1 { Rectangle().fill(Theme.panelLine).frame(height: 1) }
                }
            }

            if let next = headline.next {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "arrow.right.circle.fill").foregroundStyle(Theme.cobaltSoft)
                    Text(next.text).font(Theme.text(14)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if headline.goal == nil {
                Button("Set a goal for targets") { settingGoal = true }.buttonStyle(SecondaryButton())
            }
            Text("Read from your normal riding. No tests needed.").font(Theme.text(12)).foregroundStyle(Theme.panelLabel)
        }
        .padding(18)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onFirstSeen { shown = true }   // each row counts up in turn (MetricRow)
        .sheet(isPresented: $settingGoal) { GoalFlow() }
        .raiseAimDialog($raising, model: model)
        .confirmationDialog("End this goal?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End goal", role: .destructive) {
                Task { await model.run("Couldn't end the goal") { try await APIClient().endGoal() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's kept in your history. The four numbers stay; their targets go with the goal.")
        }
    }
}

private struct MetricRow: View {
    let metric: YouSummary.Headline.Metric
    let shown: Bool
    let open: Bool
    var order = 0
    /// Past its aim and not yet raised or kept: "Raise the aim" sits under its track until you pick.
    var raise: TrainGoal.Marker? = nil
    @Binding var raising: TrainGoal.Marker?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Counts up from zero when the card comes into view, one row after another, like the tallies.
    private var count: Animation? {
        reduceMotion ? nil : .easeOut(duration: 1.3).delay(0.1 + Double(order) * 0.15)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(metric.label).font(Theme.text(16, .semibold)).foregroundStyle(.white)
                        if metric.focus {
                            Text("FOCUS").font(Theme.mono(9)).foregroundStyle(Theme.panel)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Theme.cobaltSoft, in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 8)
                if let cur = metric.current {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        CountingText(value: shown ? cur : 0, decimals: metric.decimals)
                            .font(Theme.hero(30)).foregroundStyle(.white)
                            .animation(count, value: shown)
                        Text(metric.unit).font(Theme.text(12, .medium)).foregroundStyle(Theme.panelLabel)
                    }
                } else {
                    Text("–").font(Theme.hero(30)).foregroundStyle(Theme.panelLabel)
                }
            }
            if let p = metric.progress {
                // Start, now and aim on one track (polish audit 01).
                GoalTrack(progress: p, reached: p >= 1, start: metric.baseline, current: metric.current,
                          target: metric.target, decimals: metric.decimals, unit: metric.unit,
                          dark: true, on: shown, fill: count)
            }
            if let m = raise { RaiseAimButton(marker: m, raising: $raising).padding(.top, 2) }
            if let pending = metric.pending {
                Text(pending).font(Theme.text(12)).foregroundStyle(Theme.panelLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if open {
                VStack(alignment: .leading, spacing: 8) {
                    Text(metric.plain).font(Theme.text(14)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    let values = metric.history.map(\.value)
                    if values.count > 1 {
                        Sparkline(values: values, higherIsBetter: true).frame(height: 36).revealOnFirstSeen(duration: 0.9)
                    }
                    if let detail = metric.detail {
                        Text(detail).font(Theme.text(12)).foregroundStyle(Theme.panelLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(metric.action).font(Theme.text(13)).foregroundStyle(Theme.cobaltSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func value(_ v: Double) -> String { Format.number(v, decimals: v.rounded() == v ? 0 : metric.decimals) }
}

/// A number that counts up when it changes (animate the value with withAnimation).
struct CountingText: View, Animatable {
    var value: Double
    var decimals: Int = 0
    /// How to write the number (a duration, say); the dot-matrix hero format otherwise.
    var format: ((Double) -> String)? = nil
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    /// The hero font's size, to write thousands with a small dotted comma (4,066 rather than 4066). Doto's own
    /// comma is a full cell wide, so it's drawn smaller (polish audit 04, 4 Dec 2026).
    var grouped: CGFloat? = nil

    var body: some View {
        if let size = grouped, format == nil {
            Format.heroGrouped(value, decimals: decimals, size: size).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        } else {
            Text(format?(value) ?? Format.hero(value, decimals: decimals)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

// MARK: - Tallies that only go up

/// Cobalt hero: every kilometre on record, counting up, and what that distance would get you.
struct AllTimeHero: View {
    let tally: YouSummary.Tally
    /// The distance level, its dots to the next and how far (30 Nov 2026).
    var level: CollectionSummary.Levels.Tally?
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("All time", color: Theme.cobaltSoft)
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                CountingText(value: shown ? tally.km : 0, grouped: 64).font(Theme.hero(64)).lineLimit(1).minimumScaleFactor(0.6)
                Text("km").font(Theme.text(16)).foregroundStyle(Theme.cobaltSoft)
                if let indoor = tally.indoor, indoor.km >= 0.5 {
                    Spacer(minLength: 8)
                    // Road and trainer km side by side: both count (19 Nov 2026).
                    VStack(alignment: .trailing, spacing: 6) {
                        split("Outdoors", tally.km - indoor.km)
                        split("Indoors", indoor.km)
                    }
                }
            }
            if let level { LevelLine(tally: level) }
            if let crow = tally.crowFlies {
                Text("About \(crow), as the crow flies.")
                    .font(Theme.text(14)).foregroundStyle(Color(hex: 0xE3E8F7))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onFirstSeen { withAnimation(.easeOut(duration: 1.4)) { shown = true } }
        .accessibilityElement(children: .combine)
    }

    private func split(_ label: String, _ km: Double) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            MonoLabel(label, color: Theme.cobaltSoft)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                CountingText(value: shown ? km : 0, format: { Format.number($0, decimals: 0) }).font(Theme.text(17, .semibold))
                Text("km").font(Theme.text(12)).foregroundStyle(Theme.cobaltSoft)
            }
        }
    }
}

/// Dark panel: hours (first: time on the bike is what everything grows from), rides, climbing, streak.
struct TotalsPanel: View {
    let you: YouSummary
    var levels: [CollectionSummary.Levels.Tally] = []
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 14) {
                stat("In the saddle", you.all.hours, "h", level: "hours")
                stat("Rides", Double(you.all.rides), nil, level: "rides")
                stat("Climbed", you.all.ascentM, "m", level: "ascent")
                stat("Longest streak", Double(you.streak.longestWeeks), "weeks")
            }
            Rectangle().fill(Theme.panelLine).frame(height: 1)
            Text(everestLine).font(Theme.text(14)).foregroundStyle(Theme.panelLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onFirstSeen { withAnimation(.easeOut(duration: 1.4)) { shown = true } }
    }

    private func stat(_ label: String, _ value: Double, _ unit: String?, level: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(label, color: Theme.panelLabel)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                CountingText(value: shown ? value : 0, grouped: 34).font(Theme.hero(34))
                if let unit { Text(unit).font(Theme.text(14, .medium)) }
            }
            // The level, and the dots and distance to the next (30 Nov 2026): stacked, the panel is narrow.
            if let t = levels.first(where: { $0.id == level }) {
                LevelStack(tally: t)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var everestLine: String {
        var line = "\(Format.number(you.all.everests, decimals: 2)) Everests of climbing."
        let now = you.streak.currentWeeks
        line += now > 0 ? " \(now) week\(now == 1 ? "" : "s") in a row right now." : " Your next ride starts a new streak."
        return line
    }
}

/// Prizes for the tallies: the latest one won in each, and how close the next is. A prize won since
/// you last looked gets a moment of its own.
private struct PrizeShelf: View {
    let milestones: [YouSummary.Milestone]
    let rides: [RideSummary]
    @AppStorage("prizes.seen") private var seen = ""
    @State private var celebrate: (YouSummary.Milestone, YouSummary.Milestone.Prize)?
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                MonoLabel("Prizes")
                Spacer()
                MonoLabel("\(milestones.reduce(0) { $0 + $1.earned.count }) won")
            }
            if let c = celebrate {
                Celebration(title: "New prize", line: "\(c.1.text) \(c.0.kind == "hours" ? "in the saddle" : c.0.kind == "everests" ? "climbed" : "on record")")
                    .transition(.scale.combined(with: .opacity))
            }
            ForEach(milestones) { m in row(m) }
        }
        .padding(16)
        .surfaceCard()
        .onAppear {
            withAnimation(.easeOut(duration: 1.0).delay(0.2)) { shown = true }
            findNew()
        }
    }

    private func row(_ m: YouSummary.Milestone) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Medal(icon: icon(m.kind), won: !m.earned.isEmpty, big: m.kind == "hours")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(m.earned.last?.text ?? m.label).font(Theme.text(m.kind == "hours" ? 17 : 15, .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    if let last = m.earned.last, let d = YouView.day(last.date) {
                        Text(d.formatted(.dateTime.day().month(.abbreviated).year())).font(Theme.mono(11)).foregroundStyle(Theme.label)
                    }
                }
                if let next = m.next {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.surfaceSelected)
                            Capsule().fill(Theme.cobalt).frame(width: max(6, geo.size.width * (shown ? next.progress : 0)))
                        }
                    }
                    .frame(height: 6)
                    Text("\(toGo(m, next)) to \(next.text)").font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func toGo(_ m: YouSummary.Milestone, _ next: YouSummary.Milestone.Next) -> String {
        switch m.kind {
        case "hours": return "\(Format.number(max(1, next.toGo), decimals: 0)) h"
        case "km": return "\(Format.number(max(1, next.toGo), decimals: 0)) km"
        case "rides": return "\(Int(next.toGo)) ride\(next.toGo == 1 ? "" : "s")"
        default: return "\(Format.number(next.toGo * 8849, decimals: 0)) m"
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "hours": "clock.fill"
        case "km": "road.lanes"
        case "rides": "bicycle"
        default: "mountain.2.fill"
        }
    }

    /// The newest prize won in the last 30 days that hasn't been celebrated yet.
    private func findNew() {
        let keys = Set(seen.split(separator: ",").map(String.init))
        let month = Date().addingTimeInterval(-30 * 86400)
        let fresh = milestones.flatMap { m in m.earned.map { (m, $0) } }
            .filter { !keys.contains("\($0.0.kind):\(Int($0.1.value))") && (YouView.day($0.1.date) ?? .distantPast) > month }
            .max { $0.1.date < $1.1.date }
        seen = milestones.flatMap { m in m.earned.map { "\(m.kind):\(Int($0.value))" } }.joined(separator: ",")
        if let fresh {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.4)) { celebrate = fresh }
        }
    }
}

private struct Medal: View {
    let icon: String
    let won: Bool
    var big = false

    var body: some View {
        ZStack {
            Circle().fill(won ? Theme.cobalt : Theme.surfaceSelected)
            Circle().strokeBorder(won ? Theme.sand : Theme.line, lineWidth: 2.5).padding(3)
            Image(systemName: icon).font(.system(size: big ? 20 : 16, weight: .semibold))
                .foregroundStyle(won ? Theme.sand : Theme.label)
        }
        .frame(width: big ? 50 : 42, height: big ? 50 : 42)
    }
}

/// A pat on the back: a sand banner with sparkles that burst out once.
struct Celebration: View {
    let title: String
    let line: String
    @State private var burst = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                ForEach(0..<8) { i in
                    Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(Theme.cobalt)
                        .offset(x: burst ? cos(Double(i) * .pi / 4) * 22 : 0, y: burst ? sin(Double(i) * .pi / 4) * 22 : 0)
                        .opacity(burst ? 0 : 1)
                }
                Image(systemName: "trophy.fill").font(.system(size: 22)).foregroundStyle(Theme.cobalt)
                    .scaleEffect(burst ? 1 : 0.4)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel(title, color: Theme.cobalt)
                Text(line).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.sand, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.5).delay(0.2)) { burst = true } }
        .accessibilityElement(children: .combine)
    }
}

/// This year against last year to the same day, as two bars.
struct YearCompare: View {
    let you: YouSummary
    @State private var shown = false

    var body: some View {
        let now = you.year, then = you.lastYearToDate
        let top = max(now.km, then.km, 1)
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel("This year so far")
            bar(label: now.label ?? "", km: now.km, share: now.km / top, color: Theme.cobalt)
            bar(label: then.label ?? "", km: then.km, share: then.km / top, color: Theme.inkMuted.opacity(0.45))
            Text(summary(now: now.km, then: then.km))
                .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            if let big = you.biggestMonth {
                Text("Biggest month: \(big.label ?? ""), \(Format.number(big.km, decimals: 0)) km over \(big.rides) rides.")
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).surfaceCard()
        .onAppear { withAnimation(.easeOut(duration: 1.0).delay(0.1)) { shown = true } }
    }

    private func bar(label: String, km: Double, share: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                Spacer()
                Text("\(Format.number(km, decimals: 0)) km").font(Theme.text(15, .semibold)).monospacedDigit()
            }
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(6, geo.size.width * (shown ? share : 0)))
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(now: Double, then: Double) -> String {
        let diff = now - then
        if then == 0 { return "\(Format.number(now, decimals: 0)) km so far this year." }
        if abs(diff) < 1 { return "Level with last year." }
        return "\(Format.number(abs(diff), decimals: 0)) km \(diff > 0 ? "ahead of" : "behind") last year at this point."
    }
}

// MARK: - Personal bests

/// The trophy cabinet: every personal best, the newest first, with the ones from the last 30 days
/// marked new. A best set since you last looked gets a celebration.
private struct BestsCabinet: View {
    let bests: [YouSummary.Best]
    let rides: [RideSummary]
    @AppStorage("bests.seen") private var seen = ""
    @State private var celebrate: YouSummary.Best?

    private static let newDays = 30.0

    var body: some View {
        let sorted = bests.sorted { $0.start > $1.start }
        let thisYear = bests.filter { Calendar.current.isDate(Date(timeIntervalSince1970: $0.start), equalTo: .now, toGranularity: .year) }.count
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Personal bests")
            Text(thisYear > 0 ? "\(thisYear) of your \(bests.count) bests were set this year." : "Your best rides, all time.")
                .font(Theme.text(14)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 4)
            if let best = celebrate {
                Celebration(title: "New personal best", line: "\(best.label): \(best.text)")
                    .transition(.scale.combined(with: .opacity))
            }
            ForEach(sorted) { best in
                if let ride = rides.first(where: { $0.rideId == best.rideId }) {
                    NavigationLink { RideDetailView(ride: ride) } label: { row(best) }.buttonStyle(.plain)
                } else {
                    row(best)
                }
            }
        }
        .onAppear(perform: findNew)
    }

    private func isNew(_ best: YouSummary.Best) -> Bool {
        Date().timeIntervalSince1970 - best.start < Self.newDays * 86400
    }

    private func row(_ best: YouSummary.Best) -> some View {
        let fresh = isNew(best)
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle().fill(fresh ? Theme.cobalt : Theme.sand)
                Image(systemName: "trophy.fill").font(.system(size: 16))
                    .foregroundStyle(fresh ? Theme.sand : Theme.cobalt)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    MonoLabel(best.label)
                    if fresh {
                        Text("NEW").font(Theme.mono(9)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Theme.cobalt, in: Capsule())
                    }
                }
                Text(Date(timeIntervalSince1970: best.start).formatted(.dateTime.day().month(.wide).year()))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 8)
            Text(best.text).font(Theme.text(22, .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .surfaceCard(radius: 16)
        .overlay {
            if fresh {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.cobalt, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The newest best (from the last 30 days) whose ride hasn't been seen for its kind yet.
    private func findNew() {
        let keys = Set(seen.split(separator: ",").map(String.init))
        let fresh = bests.filter { isNew($0) && !keys.contains("\($0.kind):\($0.rideId)") }.max { $0.start < $1.start }
        seen = bests.map { "\($0.kind):\($0.rideId)" }.joined(separator: ",")
        if let fresh {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.4)) { celebrate = fresh }
        }
    }
}

/// A ride's notes: personal bests marked with a cobalt star, the rest as plain lines.
struct NoteList: View {
    let notes: [RideNote]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: note.pb ? "star.fill" : "circle.fill")
                        .font(.system(size: note.pb ? 11 : 5))
                        .foregroundStyle(note.pb ? Theme.cobalt : Theme.inkMuted)
                        .frame(width: 12)
                    (Text(note.text).font(Theme.text(15, note.pb ? .semibold : .regular)).foregroundColor(Theme.ink)
                     + Text(note.detail.map { "  \($0)" } ?? "").font(Theme.mono(12)).foregroundColor(Theme.inkMuted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
