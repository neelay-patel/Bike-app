import SwiftUI

// The Train tab (docs/train-tab.md, step 3): the plan and the coach in one. Today leads with one hero for the
// day (the session, rest, or the ride you've just done), its key numbers in the dot-matrix hero type, then what's
// next, the week as a strip, and the goal. The words follow docs/train-words.md: every card says whether it's a
// fact, how a ride was filed, what it means for the goal, the next step, or coaching. Rule-based words for now;
// the AI coach writes in the same format later (step 5). Design pass 21 Nov 2026: fewer words, more impact.

private let summit = Theme.stripes[3]

/// The Coach tab (27 Nov 2026, canvas "Third pass"): Train's today, week and goal, and the coach you can ask,
/// in one place. Today first (session, rest, the ride that's in, or Sunday's review), then the light running
/// down to what's next, the week, zone 2 and the goal; ideas to ask about; and an ask bar that floats above
/// the tab bar and folds into the coach's disc while you scroll.
struct TrainView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var coach = CoachNotifier.shared
    @State private var settingGoal = false
    @State private var home: CoachHome?
    @State private var asking: CoachQuestion?
    @State private var folded = false
    @State private var turningOn = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    StatusLine()
                    // The coach is opt-in (2 Dec 2026): offered here until the rider turns it on.
                    if let h = home, !h.on, h.available == true {
                        Button { turningOn = true } label: {
                            HStack(alignment: .top, spacing: 12) {
                                CoachMark(size: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Turn on your coach").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                                    Text("Your riding in words, and a coach you can ask anything. See what it reads first.")
                                        .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.label)
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                    if let t = model.today, t.state != "no_plan" {
                        // The morning brief in the coach's words when there is one; else the engine's greeting.
                        if let b = t.brief { CoachLine(text: b.body, title: b.title).arrive(0) }
                        else if let g = t.greeting { CoachLine(text: g).arrive(0) }
                        // Today, then a thread with a light running down it to what's next (21 Nov 2026).
                        VStack(alignment: .leading, spacing: 0) {
                            TodayHero(today: t, plan: model.plan).arrive(1)
                            if let then = t.then, !then.isEmpty {
                                FlowThread()
                                    .padding(.leading, 24).padding(.vertical, 5)
                                    .arrive(2)
                                NextCard(today: t, text: then, plan: model.plan).arrive(2)
                            }
                        }
                        if let r = model.recovery?.readiness, r.status != "unknown" {
                            ReadinessLine(readiness: r).arrive(2)
                        }
                        if let r = t.review {
                            NavigationLink { ReviewView(week: r.weekStart) } label: { ReviewCardView(card: r) }
                                .buttonStyle(.plain).arrive(3)
                        }
                        if let days = t.days, !days.isEmpty {
                            NavigationLink { TrainWeekView() } label: {
                                WeekStrip(days: days, done: t.done, total: t.total, phase: t.phase,
                                          weekDone: model.weekDone(days.map(\.date)))
                            }
                            .buttonStyle(CardPress())
                            .arrive(3)
                        }
                        if let c = t.changes?.first { PlanChangeLine(change: c).arrive(3) }
                        Zone2WeekCard().arrive(4)
                        if let goal = t.goal { GoalCard(goal: goal).arrive(4) }
                    } else if !model.isLoading {
                        Button { settingGoal = true } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Set a goal and your training appears here").font(Theme.text(16, .semibold))
                                    .foregroundStyle(Theme.ink)
                                Text("Tell Rohv what you want from your riding. Each day it shows the session that gets you there, or rest, and why.")
                                    .font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                    if let ideas = home?.ideas, !ideas.isEmpty, home?.on == true {
                        VStack(alignment: .leading, spacing: 8) {
                            MonoLabel("Ask, or look into something").padding(.horizontal, 4)
                            IdeaChips(ideas: ideas) { asking = CoachQuestion(text: $0) }
                        }
                        .padding(.top, 4)
                    }
                    Text("Training guidance from your own data, not medical advice.")
                        .font(Theme.mono(11)).foregroundStyle(Theme.label).padding(.horizontal, 4)
                    GarminDerivedNote()
                    Color.clear.frame(height: 76)       // room for the ask bar
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .foldsWhileScrolling($folded)
            .background(Theme.ground.ignoresSafeArea())
            .overlay(alignment: .bottomTrailing) {
                if home?.on == true {
                    AskBar(folded: $folded) { asking = CoachQuestion(text: $0) }
                        .padding(.horizontal, 16).padding(.bottom, 10)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await model.refresh(); home = try? await APIClient().coachHome() }
            .sheet(isPresented: $settingGoal) { GoalFlow() }
            .sheet(isPresented: $turningOn) {
                CoachConsentSheet { _ in Task { home = try? await APIClient().coachHome() } }.environmentObject(model)
            }
            .navigationDestination(item: $asking) { q in CoachView(initial: q.text) }
            .task {
                await coach.askPermissionOnce()
                home = try? await APIClient().coachHome()
            }
            // A tapped coach notification: the ride's note, or the week; "today" is the Coach tab itself.
            .navigationDestination(item: Binding(get: { coach.route == .today ? nil : coach.route },
                                                 set: { coach.route = $0 })) { route in
                switch route {
                case .ride(let id): RideNoteView(rideId: id)
                case .week(let start): TrainWeekView(start: start)
                case .review(let start): ReviewView(week: start)
                case .today: EmptyView()
                }
            }
            .onChange(of: coach.route) { _, r in if r == .today { coach.route = nil } }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel(headline)
                Text("Coach").font(Theme.heading(44)).foregroundStyle(Theme.ink)
            }
            Spacer()
            if model.plan != nil {
                NavigationLink { PlanView(embedded: true) } label: {
                    Image(systemName: "calendar").font(.system(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("The plan ahead")
            }
            NavigationLink { CoachKnowsView() } label: {
                Image(systemName: "info.circle").font(.system(size: 20)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("What your coach knows")
        }
        .padding(.horizontal, 4).padding(.top, 8)
    }

    private var headline: String {
        let day = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        guard let t = model.today, let w = t.week, let n = t.weeks else { return day }
        return w == 0 ? "\(day) · plan starts soon" : "\(day) · week \(w) of \(n)"
    }
}

/// A question for the coach, opened as a conversation.
struct CoachQuestion: Identifiable, Hashable {
    let id = UUID()
    let text: String
}

/// Things to ask, as chips that wrap.
struct IdeaChips: View {
    let ideas: [String]
    let ask: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(ideas, id: \.self) { q in
                Button { ask(q) } label: {
                    Text(q).font(Theme.text(14, .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().stroke(Theme.line))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// "Ask your coach anything", floating above the tab bar. While you scroll it folds into the coach's disc in
/// the corner, so it covers less of what you're reading; it opens again when you stop, scroll up or reach
/// the end, or when you tap the disc (27 Nov 2026, option 2).
struct AskBar: View {
    @Binding var folded: Bool
    let ask: (String) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        ZStack(alignment: .trailing) {
            if folded {
                Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { folded = false } } label: {
                    CoachDisc(size: 44)
                        .frame(width: 56, height: 56)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().stroke(Theme.line))
                        .shadow(color: Theme.ink.opacity(0.14), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ask your coach")
                .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            } else {
                HStack(spacing: 8) {
                    TextField("Ask your coach anything", text: $draft)
                        .font(Theme.text(15)).focused($typing).submitLabel(.send)
                        .onSubmit(send)
                    Button(action: send) {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 40, height: 40)
                            .background(Theme.cobalt, in: Circle())
                    }
                    .accessibilityLabel("Send")
                }
                .padding(.leading, 18).padding(.trailing, 7).frame(height: 56)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(Theme.line))
                .shadow(color: Theme.ink.opacity(0.10), radius: 12, y: 4)
                .transition(.scale(scale: 0.2, anchor: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: folded)
    }

    private func send() {
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { typing = true; return }
        draft = ""
        typing = false
        ask(q)
    }
}

extension View {
    /// Folds the ask bar while the scroll view is moving down, and opens it again when scrolling stops
    /// (after a moment), goes up, or reaches the end. iOS 18's scroll phases; on iOS 17 it stays open.
    @ViewBuilder func foldsWhileScrolling(_ folded: Binding<Bool>) -> some View {
        if #available(iOS 18.0, *) {
            modifier(FoldOnScroll(folded: folded))
        } else {
            self
        }
    }
}

@available(iOS 18.0, *)
private struct FoldOnScroll: ViewModifier {
    @Binding var folded: Bool
    @State private var reopen: Task<Void, Never>?

    struct Spot: Equatable { var y: CGFloat; var atEnd: Bool }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Spot.self) { g in
                Spot(y: g.contentOffset.y,
                     atEnd: g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 60)
            } action: { old, new in
                if new.atEnd || new.y < 40 { set(false) }
                else if new.y > old.y + 2 { set(true) }
                else if new.y < old.y - 6 { set(false) }
            }
            .onScrollPhaseChange { _, phase in
                reopen?.cancel()
                if phase == .idle {
                    reopen = Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        if !Task.isCancelled { set(false) }
                    }
                }
            }
    }

    private func set(_ v: Bool) {
        guard folded != v else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { folded = v }
    }
}

struct CoachLine: View {
    let text: String
    /// The morning brief's title, when the line is the brief.
    var title: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoachMark()
            VStack(alignment: .leading, spacing: 3) {
                if let title {
                    Text(title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                Text(text).font(Theme.text(16)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct CoachMark: View {
    var size: CGFloat = 32

    var body: some View {
        CoachDisc(size: size)     // the fresh effort on the cobalt disc, as on the Coach tab (27 Nov 2026)
    }
}

/// A small label over a line of words, in the words guide's order.
private struct Labelled: View {
    let label: String
    let text: String
    var labelColor: Color = Theme.label
    var textColor: Color = Theme.inkSoft

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel(label, color: labelColor)
            Text(text).font(Theme.text(15)).foregroundStyle(textColor).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A key number in the dot-matrix hero type, with its label under it.
struct HeroNumber: View {
    let value: String
    let label: String
    var color: Color = .white
    var labelColor: Color = Theme.panelLabel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(Theme.hero(30)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
            MonoLabel(label, color: labelColor).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Today

struct TodayHero: View {
    let today: TrainToday
    let plan: TrainingPlan?
    @State private var showWhere = false

    var body: some View {
        switch today.state {
        case "session": if let s = today.session { session(s) }
        case "done":
            if let note = today.latest { DoneHero(note: note, why: today.why) } else { rest(done: true) }
        default: rest(done: false)
        }
    }

    private func session(_ s: PlanSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                MonoLabel("Today", color: Theme.panelLabel)
                Spacer()
                if today.where_ != nil {
                    Button { withAnimation { showWhere.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text("Indoors or out").font(Theme.mono(11)).tracking(11 * 0.12)
                            Image(systemName: showWhere ? "chevron.up" : "info.circle").font(.system(size: 11))
                        }
                        .foregroundStyle(Theme.panelLabel).padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(Capsule().stroke(Theme.panelLine))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(s.title).font(Theme.heading(56)).foregroundStyle(.white).padding(.top, -6)
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(TrainText.numbers(s).enumerated()), id: \.offset) { i, n in
                    HeroNumber(value: n.value, label: n.label, color: n.accent ? summit : .white).arrive(2 + i)
                }
            }
            if !s.steps.isEmpty { SessionShapeChart(steps: s.steps).frame(height: 56) }
            if showWhere, let w = today.where_ {
                Text(w).font(Theme.text(13)).foregroundStyle(Theme.panelLabel).fixedSize(horizontal: false, vertical: true)
            }
            Rectangle().fill(Theme.panelLine).frame(height: 1)
            if let feel = today.feel { line("Feel", TrainText.feelWords(feel)) }
            if let why = today.why, !why.isEmpty { line("Why", why) }
            if let shape = s.shape { line("Or", String(shape.dropFirst(3)).capitalizedFirst) }
            if let l = today.learn { line("How", l.text) }
            NavigationLink { SessionDetail(session: s, plan: plan, when: "Today") } label: {
                HStack(spacing: 6) {
                    Text("The session, step by step").font(Theme.text(14, .medium))
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Theme.panelLabel).frame(minHeight: 32)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// One compact line: a yellow label, then the words.
    private func line(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            MonoLabel(label, color: summit).frame(width: 40, alignment: .leading)
            Text(text).font(Theme.text(15)).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rest(done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel(done ? "Today · done" : "Today · rest day", color: Theme.cobalt)
            Text(done ? "Ride's in" : "Rest").font(Theme.heading(56)).foregroundStyle(Theme.ink)
            if !done {
                Text("No riding today. Rest is a session too.").font(Theme.text(15, .medium)).foregroundStyle(Theme.ink)
            }
            if let why = today.why, !why.isEmpty {
                Text(why).font(Theme.text(15)).foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            if !done, let l = today.learn {
                Text(l.text).font(Theme.text(14, .medium)).foregroundStyle(Theme.cobalt).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        // A rest day breathes: two soft circles swell and settle, slowly (four seconds in, four out).
        .background(alignment: .topTrailing) {
            ZStack {
                Circle().fill(Theme.cobalt.opacity(0.10)).frame(width: 190, height: 190)
                Circle().fill(Theme.cobalt.opacity(0.14)).frame(width: 120, height: 120)
                Circle().fill(Theme.cobalt.opacity(0.18)).frame(width: 60, height: 60)
            }
            .breathing(!done, scale: 1.25, period: 8)
            .offset(x: 56, y: -56)
            .accessibilityHidden(true)
        }
        .background(Theme.cobaltSoft)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// When you've ridden today, the ride itself is the hero: what it was, its numbers, what it counted as, and the
/// one thing to try. Opens the full note.
private struct DoneHero: View {
    let note: TrainNote
    let why: String?

    var body: some View {
        NavigationLink { RideNoteView(rideId: note.rideId, initial: note) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    MonoLabel("Today · ride's in", color: Theme.panelLabel)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.panelLabel)
                }
                let title = TrainText.noteTitle(note)
                Text(title).font(Theme.heading(title.count > 26 ? 34 : 44)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(TrainText.numbers(note).enumerated()), id: \.offset) { i, n in
                        HeroNumber(value: n.value, label: n.label, color: n.accent ? summit : .white).arrive(2 + i)
                    }
                }
                Rectangle().fill(Theme.panelLine).frame(height: 1)
                if let c = note.counted {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        MonoLabel("Counted as", color: summit)
                        Text(c.title)
                            .font(Theme.text(15, .medium)).foregroundStyle(.white)
                    }
                } else if let t = note.toward {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        MonoLabel("Part of", color: summit)
                        Text(t.title).font(Theme.text(15, .medium)).foregroundStyle(.white)
                    }
                }
                if let did = note.jobs?.summary {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        MonoLabel("Did", color: summit)
                        Text(did).font(Theme.text(15, .medium)).foregroundStyle(.white)
                    }
                }
                if let tip = note.tips.first {
                    HStack(spacing: 8) {
                        MonoLabel("Try", color: Theme.inkSoft)
                        Text(tip.title).font(Theme.text(14, .semibold)).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Theme.sand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel)
            .overlay(Sheen(run: true, delay: 0.9))   // the ride's in: a light passes once the card has landed
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The session's shape in the brand's colours: the work in the summit's yellow, easy riding in soft greys, as
/// wide as each step is long and as tall as it is hard.
struct SessionShapeChart: View {
    let steps: [PlanStep]
    @State private var grown = false

    var body: some View {
        let flat = steps.flatMap(\.flat)
        let total = max(1, flat.reduce(0) { $0 + ($1.seconds ?? 0) })
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(Array(flat.enumerated()), id: \.offset) { i, s in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color(s.zone))
                        .frame(width: max(1, geo.size.width * CGFloat((s.seconds ?? 0) / total) - 1),
                               height: max(6, geo.size.height * CGFloat(min(1, PlanText.intensity(s) / 1.3))))
                        .modifier(GrowIn(index: i, count: flat.count, grown: grown))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
        }
        .onAppear { grown = true }
        .onTabVisit { replay({ grown = false }, then: { grown = true }) }
        .accessibilityHidden(true)
    }

    private func color(_ z: String?) -> Color {
        switch z {
        case "SS", "Z4", "Z5", "Z6", "Z7": summit
        case "Z3": Color.white.opacity(0.45)
        default: Theme.panelLine
        }
    }
}

struct NextCard: View {
    let today: TrainToday
    let text: String
    let plan: TrainingPlan?

    private var items: [TrainToday.NextSession] { today.next ?? [] }

    /// Tomorrow is rest when What's Next names a later session first (and tomorrow is still this week).
    private var restTomorrow: Bool { text.hasPrefix("Tomorrow: rest") && items.first?.when != "Tomorrow" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                Labelled(label: "What's next", text: text, textColor: Theme.ink)
            } else {
                MonoLabel("What's next")
                if restTomorrow { restRow }
                ForEach(items) { n in
                    NavigationLink { SessionDetail(session: n.session, plan: plan, when: n.when) } label: { row(n) }
                        .buttonStyle(.plain)
                }
                if let note = today.nextNote {
                    Text(note).font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
    }

    private var restRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                MonoLabel("Tomorrow", color: Theme.cobalt)
                Text("Rest").font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
            }
            Spacer()
        }
        .padding(12)
        .background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// One session ahead: when, its name and main set, its shape; opens its own page.
    private func row(_ n: TrainToday.NextSession) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                MonoLabel(n.when, color: Theme.cobalt)
                Text(n.session.title).font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                Text(TrainText.brief(n.session)).font(Theme.text(13)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !n.session.steps.isEmpty {
                IntervalChart(steps: n.session.steps).frame(width: 92, height: 30)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.label)
        }
        .padding(12)
        .background(Theme.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the session, step by step")
    }
}

/// A recent ride's note in brief (a day or two ago), opening the full note.
struct LatestRideCard: View {
    let note: TrainNote

    var body: some View {
        NavigationLink { RideNoteView(rideId: note.rideId, initial: note) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    MonoLabel("Your last ride · \(note.day?.formatted(.dateTime.weekday(.abbreviated)) ?? note.date)")
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.label)
                }
                Text(note.counted.map { "Counted as \($0.title)" } ?? note.kindTitle ?? "Your ride")
                    .font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                if let did = note.jobs?.summary {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        MonoLabel("Did", color: Theme.cobalt)
                        Text(did).font(Theme.text(15, .medium)).foregroundStyle(Theme.ink)
                    }
                }
                if let tip = note.tips.first {
                    HStack(spacing: 8) {
                        MonoLabel("Try", color: Theme.inkSoft)
                        Text(tip.title).font(Theme.text(14, .semibold)).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Theme.sand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The week laid out differently since you last saw it: the week as it is now and why, in a line, until seen
/// (docs/train-method.md "When the plan changes"). Seen once it has been on screen for a few seconds, or tapped
/// (which opens the week).
struct PlanChangeLine: View {
    let change: TrainToday.Change
    @State private var seen = false

    var body: some View {
        NavigationLink { TrainWeekView() } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "calendar").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.cobalt).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(change.line).font(Theme.text(14, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    if let r = change.reason {
                        Text(r).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.label)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.cobaltSoft.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { markSeen() })
        .accessibilityHint("Opens the week")
        .task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)    // read: don't show it again next time
            markSeen()
        }
    }

    private func markSeen() {
        guard !seen else { return }
        seen = true
        Task { try? await APIClient().seenChanges([change.id]) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// The week as seven days: ridden (filled), a session expected (ring), rest (a dash), today outlined. The first
/// time you see it, a line runs from Monday to today and the days fill in behind it; the next session ripples.
struct WeekStrip: View {
    let days: [TrainToday.Day]
    let done: Int?
    let total: Int?
    let phase: String?
    /// Every riding job of the week done (4 Dec 2026): the week lights up, with a burst the first time you see it.
    var weekDone = false
    /// "Next week" in the Sunday review (14 Dec 2026), with how many rides it has in place of done-of-total.
    var title = "This week"
    var note: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var bursting = false
    @AppStorage("coach.weekCelebrated") private var celebrated = ""

    private var weekKey: String { days.first?.date ?? "" }
    private var todayIndex: Int? { days.firstIndex(where: \.today) }
    /// The next session to ride: today's, if it's still to do, else the first one after today.
    private var nextIndex: Int? {
        guard let t = todayIndex else { return nil }
        return days.indices.first { $0 >= t && days[$0].state == "session" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                MonoLabel(title + (phase.map { " · \(PlanText.phase($0))" } ?? ""))
                Spacer()
                if weekDone {
                    Label("All riding done", systemImage: "checkmark.circle.fill")
                        .font(Theme.text(14, .semibold)).foregroundStyle(Theme.cobalt)
                        .symbolEffect(.bounce, value: bursting)
                        .overlay { if bursting { DotBurst(.week, seed: 11) } }
                } else if let done, let total {
                    Text("\(done) of \(total) done").font(Theme.text(14, .semibold)).foregroundStyle(Theme.ink)
                } else if let note {
                    Text(note).font(Theme.text(14, .semibold)).foregroundStyle(Theme.ink)
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.label)
            }
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(days) { d in
                        Text(d.letter).font(Theme.mono(11)).foregroundStyle(d.today ? Theme.ink : Theme.label)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                        mark(d, i).frame(maxWidth: .infinity).frame(height: 40)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(d.letter): \(d.state == "rode" ? "ridden" + (d.job.map { ", " + JobGlyph.word($0) } ?? "") : d.state == "session" ? (d.title ?? "session") : "rest")")
                    }
                }
                .background { progressLine }
                // Under each ridden day, the job its riding did (polish audit 06).
                if days.contains(where: { $0.job != nil }) {
                    HStack(spacing: 0) {
                        ForEach(days) { d in
                            Text(d.job.map { JobGlyph.word($0).uppercased() } ?? " ")
                                .font(Theme.mono(9)).tracking(0.6).foregroundStyle(Theme.cobalt)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                    .opacity(shown || reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(1.6), value: shown)
                }
            }
        }
        .padding(16).surfaceCard(radius: 22).contentShape(Rectangle())
        .overlay {
            if weekDone {
                RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cobalt, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onFirstSeen(play)
        .onTabVisit { if !reduceMotion { replay({ shown = false }, then: play) } }
        .modifier(OnFullyShown(action: celebrate))
    }

    private func play() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.3).delay(0.6)) { shown = true }
    }

    /// The week's riding all done: celebrated once, the first time the whole strip is on screen (not half under the
    /// tab bar, where the burst would go unseen), after its line has landed.
    private func celebrate() {
        guard weekDone, celebrated != weekKey else { return }
        celebrated = weekKey
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0 : 1.2))
            bursting = true
        }
    }

    /// Monday to today: how far into the week you are.
    private var progressLine: some View {
        GeometryReader { g in
            let col = g.size.width / CGFloat(max(days.count, 1))
            let reach = col * CGFloat(todayIndex ?? 0)
            Capsule().fill(Theme.cobalt.opacity(0.55))
                .frame(width: max(0, reach), height: 3)
                .scaleEffect(x: shown || reduceMotion ? 1 : 0.001, anchor: .leading)
                .position(x: col / 2 + reach / 2, y: g.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private func mark(_ d: TrainToday.Day, _ i: Int) -> some View {
        let on = shown || reduceMotion
        // Each day fills in as the line passes it.
        let delay = 0.6 + 1.3 * Double(i) / Double(max((todayIndex ?? days.count - 1), 1) + 1)
        return ZStack {
            if d.today {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface)
                    .frame(width: 38, height: 38)
                RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.ink, lineWidth: 1.5)
                    .frame(width: 38, height: 38)
            }
            if i == nextIndex && on { Ripple(size: 16) }
            switch d.state {
            case "rode":
                if let job = d.job {
                    Circle().fill(Theme.cobalt).frame(width: 26, height: 26)
                        .overlay(JobGlyph(job: job).stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                            .frame(width: 13, height: 11))
                } else {
                    Circle().fill(Theme.cobalt).frame(width: 18, height: 18)
                }
            case "session": Circle().fill(Theme.surface).frame(width: 16, height: 16)
                .overlay(Circle().stroke(Theme.cobalt, lineWidth: 2))
            default: Capsule().fill(Theme.label.opacity(0.5)).frame(width: 12, height: 3)
            }
        }
        .scaleEffect(on ? 1 : 0.4)
        .opacity(on ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.62).delay(delay), value: shown)
    }
}

/// A job's little mark, drawn in a ridden day's dot (polish audit 06): punch a spike, top end a double peak,
/// hold a flat line, long a long wave, easy a small dot.
struct JobGlyph: Shape {
    let job: String

    static func word(_ job: String) -> String {
        switch job {
        case "punch": "Punch"
        case "top_end": "Top end"
        case "hold": "Hold"
        case "long": "Long"
        case "easy": "Easy"
        default: job.capitalized
        }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        switch job {
        case "punch":
            p.move(to: CGPoint(x: x, y: y + h * 0.85))
            p.addLine(to: CGPoint(x: x + w * 0.3, y: y + h * 0.6))
            p.addLine(to: CGPoint(x: x + w * 0.5, y: y))
            p.addLine(to: CGPoint(x: x + w * 0.7, y: y + h * 0.6))
            p.addLine(to: CGPoint(x: x + w, y: y + h * 0.85))
        case "top_end":
            p.move(to: CGPoint(x: x, y: y + h))
            p.addLine(to: CGPoint(x: x + w * 0.25, y: y + h * 0.1))
            p.addLine(to: CGPoint(x: x + w * 0.5, y: y + h))
            p.addLine(to: CGPoint(x: x + w * 0.75, y: y + h * 0.1))
            p.addLine(to: CGPoint(x: x + w, y: y + h))
        case "hold":
            p.move(to: CGPoint(x: x, y: y + h * 0.5))
            p.addLine(to: CGPoint(x: x + w, y: y + h * 0.5))
        case "long":
            p.move(to: CGPoint(x: x, y: y + h * 0.5))
            p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h * 0.5),
                       control1: CGPoint(x: x + w * 0.15, y: y), control2: CGPoint(x: x + w * 0.35, y: y))
            p.addCurve(to: CGPoint(x: x + w, y: y + h * 0.5),
                       control1: CGPoint(x: x + w * 0.65, y: y + h), control2: CGPoint(x: x + w * 0.85, y: y + h))
        default:   // easy
            p.addEllipse(in: CGRect(x: x + w * 0.5 - 1.5, y: y + h * 0.5 - 1.5, width: 3, height: 3))
        }
        return p
    }
}

/// Runs when the view is (nearly) all on screen; on iOS 17, when it appears.
private struct OnFullyShown: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollVisibilityChange(threshold: 0.9) { if $0 { action() } }
        } else {
            content.onAppear(perform: action)
        }
    }
}

struct GoalCard: View {
    let goal: TrainGoal
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    /// The number whose next aim is being picked (10 Dec 2026: a passed aim raises the bar, the rider's pick).
    @State private var raising: TrainGoal.Marker?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                MonoLabel("Your goal")
                Spacer()
                if let w = goal.weeksLeft, let r = goal.readyBy.flatMap(GoalText.date) {
                    MonoLabel("\(w) weeks · \(r.formatted(.dateTime.day().month(.abbreviated)))")
                }
            }
            if let t = goal.title { Text(t).font(Theme.heading(30)).foregroundStyle(Theme.ink).padding(.top, -4) }
            // The goal is in km/h, so its progress is too (10 Dec 2026), worked out by the engine.
            if let k = goal.kmh {
                Text("About \(Format.number(k.gainKmh, decimals: 1)) km/h faster on your own so far: \(Format.number(k.fromKmh, decimals: 1)) → \(Format.number(k.nowKmh, decimals: 1)) km/h.")
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft).padding(.top, -6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(goal.markers.enumerated()), id: \.element.id) { i, m in marker(m, order: i) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
        .onFirstSeen { shown = true }
        .raiseAimDialog($raising, model: model)
    }

    private func marker(_ m: TrainGoal.Marker, order: Int) -> some View {
        let on = shown || reduceMotion
        let fill: Animation? = reduceMotion ? nil : .easeOut(duration: 1.2).delay(0.15 + Double(order) * 0.2)
        return markerBody(m, on: on, fill: fill, order: order)
    }

    private func markerBody(_ m: TrainGoal.Marker, on: Bool, fill: Animation?, order: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(Theme.text(15, .semibold)).foregroundStyle(Theme.ink)
                    Text(m.meaning.components(separatedBy: ":").first ?? m.meaning)
                        .font(Theme.text(12)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    if let cur = m.current {
                        CountingText(value: on ? cur : 0, format: { "\(Int($0))" })
                            .font(Theme.hero(28)).foregroundStyle(Theme.ink).animation(fill, value: on)
                    } else {
                        Text("—").font(Theme.hero(28)).foregroundStyle(Theme.ink)
                    }
                    Text(m.unit).font(Theme.text(13, .medium)).foregroundStyle(Theme.inkSoft)
                }
            }
            if !m.reached {
                // Start, now and aim on one track: the bar fills from where the goal began.
                GoalTrack(progress: m.progress, reached: false, start: m.baseline, current: m.current,
                          target: m.target, unit: m.unit, on: on, fill: fill)
            } else {
            HStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.surfaceSelected)
                        Capsule().fill(m.reached ? summit : Theme.cobalt).frame(width: max(8, geo.size.width * (on ? m.progress : 0)))
                            .animation(fill, value: on)
                    }
                }
                .frame(height: 8)
                if m.reached {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                        Text("Aim \(m.target.map { "\(Int($0))" } ?? "") met").font(Theme.mono(11))
                    }
                    .foregroundStyle(Theme.ink).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(summit, in: Capsule())
                    .scaleEffect(on ? 1 : 0.5).opacity(on ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.55)
                        .delay(1.2 + Double(order) * 0.2), value: on)
                }
            }
            if !(m.nextAims ?? []).isEmpty { RaiseAimButton(marker: m, raising: $raising).padding(.top, 2) }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

enum TrainText {
    struct Number { let value: String; let label: String; var accent = false }

    /// A session's key numbers: how long, the main set, and how hard (watts, else heart rate, else feel).
    static func numbers(_ s: PlanSession) -> [Number] {
        var out = [Number(value: "\(Int((s.seconds / 60).rounded()))", label: "min")]
        if let set = s.steps.first(where: { $0.set != nil }), let n = set.repeat,
           let work = set.steps?.first, let secs = work.seconds {
            let each = secs < 60 ? "\(Int(secs))" : "\(Int(secs / 60))"
            let unit = secs < 60 ? "sec" : "min"
            out.append(Number(value: "\(n)×\(each)", label: "\(unit) \(work.zone == "SS" || work.zone == "Z4" ? "steady" : "hard")"))
            if let w = work.target?.watts {
                let mid = Int((Double(w[0] + w[1]) / 2 / 5).rounded()) * 5
                out.append(Number(value: "\(mid)", label: "watts", accent: true))
            } else if let hr = work.target?.hr {
                out.append(Number(value: "\(hr[0])", label: "bpm +", accent: true))
            }
        } else if let main = s.steps.flatMap(\.flat).max(by: { ($0.seconds ?? 0) < ($1.seconds ?? 0) }) {
            if let w = main.target?.watts { out.append(Number(value: "\(w[1])", label: "watts max", accent: true)) }
            if let rpe = main.target?.rpe { out.append(Number(value: "\(rpe)/10", label: "effort")) }
        }
        return out
    }

    /// A ride's key numbers: distance, climbing (or time), and its best minute (or average power or heart rate).
    static func numbers(_ n: TrainNote) -> [Number] {
        var out = [Number(value: Format.number(n.did.km, decimals: 1), label: "km")]
        if let a = n.did.ascentM, a >= 1 { out.append(Number(value: "\(Int(a))", label: "m up")) }
        else { out.append(Number(value: "\(n.did.minutes)", label: "min")) }
        if let b = n.did.bestMinute {
            out.append(Number(value: "\(Int(b))", label: "W best min", accent: n.means.first?.hasPrefix("Best minute") == true))
        } else if let p = n.did.avgPower { out.append(Number(value: "\(Int(p))", label: "W avg")) }
        else if let h = n.did.avgHr { out.append(Number(value: "\(Int(h))", label: "bpm avg")) }
        return out
    }

    static func noteTitle(_ n: TrainNote) -> String {
        if let s = n.story { return s.headline }
        if let best = n.means.first, best.hasPrefix("Best minute") { return "Your best minute yet" }
        if let best = n.means.first, best.contains("your best yet") {
            return best.components(separatedBy: ":").first.map { "\($0) yet" } ?? best
        }
        if let c = n.counted { return c.title }
        return n.kindTitle ?? "Your ride"
    }

    /// How it should feel, without the watts (those are in the numbers above it).
    static func feelWords(_ feel: String) -> String {
        feel.replacingOccurrences(of: #" \(about [^)]*\)"#, with: "", options: .regularExpression)
    }

    /// A session in a few words: how long, then its main set ("60 min · 5 × 1 min hard").
    static func brief(_ s: PlanSession) -> String {
        let time = PlanText.duration(s.seconds)
        guard let set = s.steps.first(where: { $0.set != nil })?.set else { return s.offBike ? s.purpose : time }
        return "\(time) · \(set.components(separatedBy: " / ").first ?? set)"
    }

    /// A session in one plain line, from its main set.
    static func line(_ s: PlanSession) -> String? {
        if let set = s.steps.first(where: { $0.set != nil })?.set {
            return "\(set), inside \(PlanText.duration(s.seconds))."
        }
        return s.offBike ? s.purpose : nil
    }

    static func day(_ iso: String) -> String {
        GoalText.date(iso)?.formatted(.dateTime.weekday(.abbreviated).day()) ?? iso
    }
}

// MARK: - After a ride

struct RideNoteView: View {
    @EnvironmentObject var model: AppModel
    let rideId: String
    var initial: TrainNote?
    @State private var note: TrainNote?
    @State private var moreTips = false
    @State private var changing = false
    @State private var error: String?
    @State private var coachOn = false
    /// The tap shown at once while it saves (4 Dec 2026: the button took ~3 s to light up).
    @State private var pendingFeel: (feel: String, hurts: Bool)?

    var body: some View {
        ScrollView {
            if let n = note ?? initial {
                VStack(alignment: .leading, spacing: 12) {
                    MonoLabel(n.day?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? n.date)
                        .padding(.horizontal, 4)
                    Text(title(n)).font(Theme.heading(40)).foregroundStyle(Theme.ink).padding(.horizontal, 4)
                        .fixedSize(horizontal: false, vertical: true)
                    did(n)
                    if let z = n.zone2 { Zone2RideCard(split: z) }
                    counted(n)
                    if let s = n.story {
                        // The AI's words already carry the praise (it's told to praise only what done_well names).
                        card { Labelled(label: "What it means", text: s.story) }
                    } else if !n.means.isEmpty || n.doneWell != nil {
                        card { Labelled(label: "What it means",
                                        text: ([n.doneWell?.text].compactMap { $0 } + n.means).joined(separator: " ")) }
                    }
                    if let next = n.next, !next.isEmpty { card { Labelled(label: "What's next", text: next) } }
                    if let l = n.learn {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "lightbulb").font(.system(size: 14)).foregroundStyle(Theme.cobalt)
                            VStack(alignment: .leading, spacing: 4) {
                                MonoLabel("Why it works")
                                Text(l.text).font(Theme.text(15)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let tip = n.tips.first { tips(n, first: tip) }
                    feel(n)
                    if coachOn {
                        NavigationLink {
                            CoachView(rideId: rideId,
                                      rideLabel: n.day.map { "Your ride on " + $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) })
                        } label: {
                            HStack(spacing: 10) {
                                CoachMark(size: 28)
                                Text("Ask your coach about this ride").font(Theme.text(15, .medium)).foregroundStyle(Theme.cobalt)
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.label)
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                    if let error { Text(error).font(Theme.text(13)).foregroundStyle(Theme.heart) }
                }
                .padding(16)
            } else if let error {
                // A ride that couldn't be read (3 Dec 2026: a notification's ride had merged with another copy
                // and spun here for good): say so, and let the rider try again.
                VStack(spacing: 12) {
                    Text("We couldn't open this ride.").font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                    Text(error).font(Theme.text(13)).foregroundStyle(Theme.label).multilineTextAlignment(.center)
                    Button("Try again") { self.error = nil; Task { await load() } }
                        .font(Theme.text(15, .semibold)).foregroundStyle(Theme.cobalt).frame(minHeight: 44)
                }
                .padding(40).frame(maxWidth: .infinity)
            } else {
                ProgressView().padding(40).frame(maxWidth: .infinity)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .task { coachOn = (try? await APIClient().me())?.ai ?? false }
        .sheet(isPresented: $changing) {
            if let n = note ?? initial { CountAsSheet(note: n) { await load(); await model.refresh() } }
        }
    }

    private func load() async {
        do { note = try await APIClient().rideNote(rideId) } catch { if note == nil && initial == nil { self.error = error.localizedDescription } }
    }

    /// "How did it feel?": the one thing the data can't tell. It shapes the next days and what the coach says.
    private func feel(_ n: TrainNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How did it feel?").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                ForEach(["easy", "good", "hard", "wrecked"], id: \.self) { f in
                    let on = (pendingFeel?.feel ?? n.feel?.feel) == f
                    Button { Task { await setFeel(f, hurts: pendingFeel?.hurts ?? n.feel?.hurts ?? false) } } label: {
                        Text(f.capitalized).font(Theme.text(14, on ? .semibold : .medium))
                            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 46)
                            .background(on ? Theme.cobaltSoft : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? Theme.cobalt : Theme.line, lineWidth: on ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            let hurts = pendingFeel?.hurts ?? n.feel?.hurts ?? false
            Button {
                Task { await setFeel(pendingFeel?.feel ?? n.feel?.feel ?? "good", hurts: !hurts) }
            } label: {
                Label(hurts ? "Something hurts (tap to clear)" : "Something hurts",
                      systemImage: hurts ? "checkmark.circle.fill" : "bandage")
                    .font(Theme.text(13, .medium)).foregroundStyle(Theme.heart).frame(minHeight: 36)
            }
            .buttonStyle(.plain)
            if let changed = n.feelNote {
                Label(changed, systemImage: "arrow.up.right")
                    .font(Theme.text(14)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(n.feel == nil ? "Your answer shapes the next few days, and the watts of your hard sessions."
                                   : "Thanks: the next days take it into account.")
                    .font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
    }

    private func setFeel(_ f: String, hurts: Bool) async {
        withAnimation(.snappy(duration: 0.2)) { pendingFeel = (f, hurts) }
        defer { pendingFeel = nil }
        do {
            note = try await APIClient().setFeel(rideId, feel: f, hurts: hurts)
            await model.refresh()
        } catch { self.error = error.localizedDescription }
    }

    private func title(_ n: TrainNote) -> String {
        if let s = n.story { return s.headline }
        if let best = n.means.first, best.hasPrefix("Best minute") { return "Your best minute yet" }
        if let best = n.means.first, best.contains("your best yet") { return best.components(separatedBy: ":").first.map { "\($0) yet" } ?? best }
        if let c = n.counted { return c.title }
        return n.kindTitle ?? "Your ride"
    }

    private func did(_ n: TrainNote) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel("What you did", color: Theme.panelLabel)
            HStack(alignment: .top, spacing: 8) {
                stat(Format.number(n.did.km, decimals: 1), n.indoor == true ? "km indoors" : "km")
                if let a = n.did.ascentM, a >= 1 { stat("\(Int(a))", "m climbed") } else { stat("\(n.did.minutes)", "minutes") }
                if let b = n.did.bestMinute { stat("\(Int(b))", "W best minute", highlight: n.means.contains { $0.hasPrefix("Best minute") }) }
                else if let p = n.did.avgPower { stat("\(Int(p))", "W average") }
                else if let h = n.did.avgHr { stat("\(Int(h))", "bpm average") }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func stat(_ value: String, _ label: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.hero(28)).foregroundStyle(highlight ? summit : .white).lineLimit(1).minimumScaleFactor(0.6)
            MonoLabel(label, color: Theme.panelLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func counted(_ n: TrainNote) -> some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    MonoLabel("Counted as")
                    Spacer()
                    Button("Change") { changing = true }.font(Theme.text(13, .medium)).foregroundStyle(Theme.cobalt)
                }
                if let c = n.counted {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(c.title).font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                        if c.byHand { Text("· by you").font(Theme.text(14)).foregroundStyle(Theme.inkMuted) }
                        else if c.started == true {
                            Text("· started on your Watch").font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
                        }
                    }
                } else if let t = n.toward {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Part of \(t.title)").font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                    }
                    Text(t.line).font(Theme.text(14, .medium)).foregroundStyle(Theme.cobalt)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Extra riding").font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                }
                if let r = n.counted?.reason ?? n.reason {
                    Text(r).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
                if let a = n.against {
                    PlannedVsRidden(summary: a.summary, lines: a.lines, sets: a.sets).padding(.top, 6)
                }
                if let j = n.jobs, !(j.jobs.isEmpty && j.also.isEmpty) {
                    JobsDone(jobs: j).padding(.top, 8)
                }
                if let left = n.left {
                    Text(left).font(Theme.text(14, .medium)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                if n.counted == nil, n.toward == nil, let k = n.kindTitle {
                    Text("It was \(k.lowercased()) riding, but no open session this week needed it.")
                        .font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func tips(_ n: TrainNote, first: TrainNote.Tip) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("One thing to try", color: Theme.inkSoft)
            ForEach(moreTips ? n.tips : [first]) { t in
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Text(t.text).font(Theme.text(14)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            if n.tips.count > 1 && !moreTips {
                Button("One more: \(n.tips[1].title.lowercased())") { withAnimation { moreTips = true } }
                    .font(Theme.text(13, .medium)).foregroundStyle(Theme.inkSoft).underline()
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sand, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
    }
}

/// Count a ride as a different session of its week, as none, or back to automatic.
private struct CountAsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let note: TrainNote
    let changed: () async -> Void
    @State private var week: TrainWeek?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let week {
                    Section {
                        ForEach(week.sessions.filter { !$0.offBike }) { s in
                            Button { Task { await set(s.id) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                                        Text("Planned \(TrainText.day(s.onDate))").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                                    }
                                    Spacer()
                                    if note.counted?.sessionId == s.id { Image(systemName: "checkmark").foregroundStyle(Theme.cobalt) }
                                }
                            }
                        }
                    } footer: {
                        Text("Rohv counts each ride as the session it fits best, by what it contained. Change it if it got it wrong.")
                    }
                    Section {
                        Button("Doesn't count as a session") { Task { await set(nil) } }
                        Button("Let Rohv decide") { Task { await automatic() } }
                    }
                } else {
                    ProgressView()
                }
                if let error { Text(error).foregroundStyle(Theme.heart) }
            }
            .navigationTitle("Counts as")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await load() }
        }
        .tint(Theme.cobalt)
        .presentationDetents([.medium, .large])
    }

    private func load() async {
        guard let day = note.day else { return }
        let monday = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: day)?.start ?? day
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        do { week = try await APIClient().trainWeek(start: f.string(from: monday)) } catch { self.error = error.localizedDescription }
    }

    private func set(_ id: String?) async {
        do { try await APIClient().countRide(note.rideId, as: id); await changed(); dismiss() } catch { self.error = error.localizedDescription }
    }

    private func automatic() async {
        do { try await APIClient().countRide(note.rideId, as: nil, automatic: true); await changed(); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}

/// Which of the week's jobs the ride did (docs/train-method.md): one line each, done in full or how much is
/// left; work a short ride did on top is said, muted.
struct JobsDone: View {
    let jobs: TrainNote.Jobs

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Jobs it did")
            ForEach(jobs.jobs) { j in row(j, icon: icon(j.status), color: j.status == "part" ? Theme.inkSoft : Theme.cobalt) }
            ForEach(jobs.also) { j in row(j, icon: "plus.circle", color: Theme.inkMuted) }
        }
    }

    private func icon(_ status: String) -> String {
        switch status {
        case "more": return "arrow.up.circle.fill"
        case "part": return "circle.lefthalf.filled"
        default: return "checkmark.circle.fill"
        }
    }

    private func row(_ j: TrainNote.Job, icon: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            Text(j.line).font(Theme.text(14)).foregroundStyle(j.status == "also" ? Theme.inkMuted : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - The Sunday review

/// On Today, Sunday evening to Tuesday: the week in a line, and how many changes wait for the rider.
struct ReviewCardView: View {
    let card: TrainToday.ReviewCard

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                MonoLabel("Week \(card.index) in review", color: Theme.panelLabel)
                if let l = card.line { Text(l).font(Theme.text(16, .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true) }
                if card.open > 0 {
                    Text("\(card.open) change\(card.open > 1 ? "s" : "") for next week to look at")
                        .font(Theme.text(14, .medium)).foregroundStyle(Theme.stripes[3])
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.panelLabel)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// The gains ledger at the top of the Sunday review (13 Dec 2026): each goal number that rose since the goal began,
/// biggest first, with how far it is from its aim; that power in km/h on your own; and the riding since. The panel
/// of "Every ride adds up" (TotalsPanel), counting up the first time it's seen.
struct GainsPanel: View {
    let gains: TrainReview.Gains
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel("Since you set your goal", color: Theme.panelLabel)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                      alignment: .leading, spacing: 14) {
                ForEach(gains.items) { i in
                    stat(i.name, i.gain, i.unit, decimals: i.unit == "W" || i.gain >= 10 ? 0 : i.unit == "km/h" ? 1 : 2, plus: true, note: i.note)
                }
                if let k = gains.kmh {
                    stat("On your own", k.gainKmh, "km/h", decimals: 1, plus: true,
                         note: "\(Format.number(k.fromKmh, decimals: 1)) → \(Format.number(k.nowKmh, decimals: 1)), from that power.")
                }
                stat("Ridden", gains.km, "km", decimals: 0, plus: false,
                     note: "\(gains.rides) ride\(gains.rides == 1 ? "" : "s") since \(since).")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onFirstSeen { withAnimation(.easeOut(duration: 1.4)) { shown = true } }
    }

    private var since: String {
        GoalText.date(gains.since)?.formatted(.dateTime.day().month(.abbreviated)) ?? gains.since
    }

    private func stat(_ label: String, _ value: Double, _ unit: String, decimals: Int, plus: Bool, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(label, color: Theme.panelLabel)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                CountingText(value: shown ? value : 0, decimals: decimals,
                             format: plus ? { "+" + Format.hero($0, decimals: decimals) } : nil)
                    .font(Theme.hero(34))
                Text(unit).font(Theme.text(14, .medium))
            }
            if let note {
                Text(note).font(Theme.text(13)).foregroundStyle(Theme.panelLabel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The Sunday review (docs/train-method.md "Week to week"): how the week went, and what next week changes. Small
/// changes are already made and said; bigger ones (the week's hours, the mix of jobs, an easier week) wait here for
/// a yes or a not now. Every change says why, and the rule it keeps to.
struct ReviewView: View {
    @EnvironmentObject var model: AppModel
    var week: String?
    @State private var review: TrainReview?
    @State private var error: String?
    @State private var busy: String?

    var body: some View {
        ScrollView {
            if let r = review {
                VStack(alignment: .leading, spacing: 14) {
                    MonoLabel("Week \(r.index) in review").padding(.horizontal, 4)
                    Text(r.done >= r.total ? "All done" : "\(r.done) of \(r.total) done")
                        .font(Theme.heading(42)).foregroundStyle(Theme.ink).padding(.horizontal, 4)
                    if let g = r.gains { GainsPanel(gains: g) }
                    VStack(alignment: .leading, spacing: 8) {
                        if let s = r.story {
                            Text(s.summary).font(Theme.text(16)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(r.lines.filter { $0 != r.gains?.line }, id: \.self) { l in
                            Text(l).font(Theme.text(r.story == nil ? 16 : 14)).foregroundStyle(r.story == nil ? Theme.ink : Theme.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
                    // Next week, laid out (14 Dec 2026): the coach plans it with the review, so it's set by bed.
                    if let n = r.nextWeek {
                        NavigationLink { PlanView(embedded: true) } label: {
                            WeekStrip(days: n.days, done: nil, total: nil, phase: n.phase, title: "Next week",
                                      note: "\(n.sessions) ride\(n.sessions == 1 ? "" : "s")")
                        }
                        .buttonStyle(CardPress())
                        if let note = n.note {
                            Text(note).font(Theme.text(15)).foregroundStyle(Theme.inkSoft).padding(.horizontal, 4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !r.proposals.isEmpty {
                        MonoLabel(r.nextWeek == nil ? "Next week" : "What changes").padding(.horizontal, 4).padding(.top, 4)
                        ForEach(r.proposals) { p in proposal(p, why: r.story?.proposals[p.id]) }
                    } else if r.nextWeek == nil {
                        Text("Next week stays as planned.").font(Theme.text(15)).foregroundStyle(Theme.inkSoft).padding(.horizontal, 4)
                    }
                    if let error { Text(error).font(Theme.text(13)).foregroundStyle(Theme.heart).padding(.horizontal, 4) }
                }
                .padding(16)
            } else if let error {
                Text(error).font(Theme.text(14)).foregroundStyle(Theme.heart).padding(16)
            } else {
                ProgressView().padding(40)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Your week")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task {
            do { review = try await APIClient().trainReview(week: week) } catch { self.error = error.localizedDescription }
        }
    }

    private func proposal(_ p: TrainReview.Proposal, why: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon(p)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.cobalt)
                Text(p.change).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            Text(why ?? p.reason).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            if why != nil { Text(p.reason).font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
            Text("Keeps to: " + p.rules.joined(separator: "; ") + ".").font(Theme.mono(11)).foregroundStyle(Theme.label)
                .fixedSize(horizontal: false, vertical: true)
            switch p.status {
            case "open":
                HStack(spacing: 10) {
                    Button(busy == p.id ? "…" : "Yes, do it") { decide(p, true) }.buttonStyle(PrimaryButton())
                    Button("Not now") { decide(p, false) }.buttonStyle(SecondaryButton())
                }
                .disabled(busy != nil).padding(.top, 2)
            case "applied": tag("Done: a small change, made for you")
            case "accepted": tag("Done")
            default: tag("Not now: next week stays as it was")
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
    }

    private func tag(_ s: String) -> some View {
        Label(s, systemImage: "checkmark").font(Theme.text(13, .medium)).foregroundStyle(Theme.cobalt)
    }

    private func icon(_ p: TrainReview.Proposal) -> String {
        switch p.type {
        case "ease": "leaf"
        case "hours": "clock.arrow.circlepath"
        case "swap": "arrow.triangle.swap"
        default: "lightbulb"
        }
    }

    private func decide(_ p: TrainReview.Proposal, _ yes: Bool) {
        busy = p.id
        Task {
            do {
                review = try await APIClient().decideProposal(p.id, accept: yes)
                await model.refresh()
            } catch {
                self.error = "Couldn't make that change: \(error.localizedDescription)"
            }
            busy = nil
        }
    }
}

// MARK: - The week, as counted

struct TrainWeekView: View {
    @EnvironmentObject var model: AppModel
    var start: String?
    @State private var week: TrainWeek?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let w = week {
                VStack(alignment: .leading, spacing: 12) {
                    MonoLabel("Week \(w.index) · \(PlanText.phase(w.phase)) · \(range(w))").padding(.horizontal, 4)
                    Text(w.done >= w.total ? "All done" : "\(w.done) of \(w.total) done")
                        .font(Theme.heading(42)).foregroundStyle(Theme.ink).padding(.horizontal, 4)
                    Text("A week is a set of jobs. Each ride counts for the jobs it did, whatever the workout and whatever the day; partly done leaves the rest open.")
                        .font(Theme.text(15)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        // In the order the week happens: done ones on the day they were ridden, the rest on the
                        // day they're on now.
                        let ordered = w.sessions.enumerated().sorted { a, b in
                            (a.element.counted?.date ?? a.element.onDate, a.offset) < (b.element.counted?.date ?? b.element.onDate, b.offset)
                        }.map(\.element)
                        ForEach(Array(ordered.enumerated()), id: \.element.id) { i, s in
                            row(s, w)
                            if i < ordered.count - 1 { Rectangle().fill(Theme.line).frame(height: 1) }
                        }
                    }
                    .padding(.horizontal, 16).surfaceCard(radius: 22)
                    if let z = w.zone2 {
                        NavigationLink { Zone2View() } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    MonoLabel("Zone 2")
                                    Spacer()
                                    Text("\(z.bpm.first ?? 0)–\(z.bpm.last ?? 0) bpm").font(Theme.mono(11)).foregroundStyle(Theme.label)
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.label)
                                }
                                Zone2Numbers(split: z, big: 28, showRange: false)
                                if let l = z.line {
                                    Text(l).font(Theme.text(14)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
                        }
                        .buttonStyle(.plain)
                    }
                    if !w.extra.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            MonoLabel("Extra riding")
                            ForEach(w.extra) { x in
                                NavigationLink { RideNoteView(rideId: x.rideId) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(x.kindTitle ?? "A ride").font(Theme.text(15, .semibold)).foregroundStyle(Theme.ink)
                                        if let r = x.reason { Text(r).font(Theme.text(13)).foregroundStyle(Theme.inkMuted) }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 22)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        MonoLabel("If a week goes sideways", color: Theme.panelLabel)
                        Text("What's left moves to the days left, with rest between hard days. A little left of a job joins a ride already planned; a session that doesn't fit is let go, and next week starts fresh.")
                            .font(Theme.text(14)).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .padding(16)
            } else if let error {
                Text(error).font(Theme.text(14)).foregroundStyle(Theme.heart).padding(16)
            } else {
                ProgressView().padding(40)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("The week")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task {
            do { week = try await APIClient().trainWeek(start: start) } catch { self.error = error.localizedDescription }
        }
    }

    private func range(_ w: TrainWeek) -> String {
        guard let s = GoalText.date(w.weekStart), let e = Calendar.current.date(byAdding: .day, value: 6, to: s) else { return "" }
        return "\(s.formatted(.dateTime.day().month(.abbreviated)))–\(e.formatted(.dateTime.day().month(.abbreviated)))"
    }

    @ViewBuilder private func row(_ s: PlanSession, _ w: TrainWeek) -> some View {
        let done = s.status == "done"
        let content = HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(done ? Theme.cobalt : .clear)
                Circle().stroke(done || s.progress != nil ? Theme.cobalt : s.status == "missed" ? Theme.heart : Theme.label, lineWidth: 1.5)
                if done { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                else if let p = s.progress {
                    // Partly done: the circle fills as far as the job has.
                    Circle().trim(from: 0, to: min(1, p.haveMin / max(1, p.wantMin)))
                        .stroke(Theme.cobalt, style: StrokeStyle(lineWidth: 5)).rotationEffect(.degrees(-90))
                        .padding(4)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                if let j = s.jobTitle, !s.offBike { MonoLabel(j, color: Theme.cobalt) }
                HStack(alignment: .firstTextBaseline) {
                    Text(s.title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    MonoLabel(dayLine(s, w))
                }
                if let d = s.dropped, !done {
                    Text(d).font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                } else if let f = s.foldedInto, !done {
                    Text(f.line).font(Theme.text(13, .medium)).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let p = s.progress, !done {
                    Text(p.line).font(Theme.text(13, .medium)).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let c = s.counted, let r = c.reason {
                    Text(r).font(Theme.text(13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                } else if s.status == "missed" {
                    Text("No ride fitted it this week.").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                } else if !done {
                    Text(s.offBike ? s.purpose : TrainText.line(s) ?? "").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 14).contentShape(Rectangle())
        if let c = s.counted {
            NavigationLink { RideNoteView(rideId: c.rideId) } label: { content }.buttonStyle(.plain)
        } else {
            NavigationLink { SessionDetail(session: s, plan: model.plan) } label: { content }.buttonStyle(.plain)
        }
    }

    private func dayLine(_ s: PlanSession, _ w: TrainWeek) -> String {
        // A ride on the day the plan had it then is just its day; "planned" only when it was ridden another day.
        TrainText.day(s.onDate)
    }
}
