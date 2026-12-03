import AuthenticationServices
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Onboarding a new rider (30 Nov 2026; canvas "Eighth pass"; docs/onboarding.md)
// Seven steps (2 Dec 2026): Sign in with Apple, all your effort together (why it's worth it), what you ride with,
// bringing rides in (each source its own way, said plainly), importing, making it yours, the coach (opt-in). Then
// straight into the app; the first visit to Coach or You invites a goal (GoalInvite). Every step but the first can
// be skipped. Riders who were already signed in (the developer) never see it.

enum Onboarding {
    static let doneKey = "onboarding.done"
    static let devicesKey = "onboarding.devices"
    /// Garmin's own page for asking for your data (the export file with every ride).
    static let garminExport = URL(string: "https://www.garmin.com/en-US/account/datamanagement/exportdata/")!
    /// "In full colour": the ribbon's colours, summit yellow first.
    static let fullColour = LinearGradient(colors: [Theme.stripes[3], Theme.stripes[1], Theme.stripes[0], Theme.stripes[4]],
                                           startPoint: .leading, endPoint: .trailing)
}

/// Whether the opening screen has gone (RideApp), so the welcome's tagline arrives where it can be seen.
private struct OpeningDoneKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var openingDone: Bool {
        get { self[OpeningDoneKey.self] }
        set { self[OpeningDoneKey.self] = newValue }
    }
}

/// What a rider says they ride with; the connect step fits them.
enum RideDevice: String, CaseIterable, Identifiable {
    case appleWatch = "apple_watch", garmin, zwift, trainer, wahoo, phone
    var id: String { rawValue }

    var name: String {
        switch self {
        case .appleWatch: "Apple Watch"
        case .garmin: "Garmin"
        case .zwift: "Zwift"
        case .trainer: "Smart trainer"
        case .wahoo: "Wahoo"
        case .phone: "Just my phone"
        }
    }

    var detail: String {
        switch self {
        case .appleWatch: "Rides, heart rate, recovery"
        case .garmin: "Watch or bike computer"
        case .zwift: "Indoor rides and power"
        case .trainer: "Its power, via Zwift or Watch"
        case .wahoo: "Coming later"
        case .phone: "What's in Apple Health"
        }
    }

    var symbol: String {
        switch self {
        case .appleWatch: "applewatch"
        case .garmin: "clock"
        case .zwift: "display"
        case .trainer: "bicycle"
        case .wahoo: "circle.dashed"
        case .phone: "iphone"
        }
    }
}

struct OnboardingView: View {
    let finish: () -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var step = Self.firstStep
    @AppStorage(Onboarding.devicesKey) private var devicesRaw = ""

    /// Dev only: `-onboardingStep N` opens at step N (the simulator can't Sign in with Apple).
    private static var firstStep: Int {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-onboardingStep"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        #endif
        return 1
    }

    private var devices: Set<RideDevice> {
        Set(devicesRaw.split(separator: ",").compactMap { RideDevice(rawValue: String($0)) })
    }

    var body: some View {
        Group {
            switch step {
            case 1: WelcomeStep { step = 2 }
            case 2: IntroStep { step = 3 }
            case 3: DevicesStep(selected: Binding(get: { devices }, set: { devicesRaw = $0.map(\.rawValue).sorted().joined(separator: ",") }),
                                next: { step = 4 })
            case 4: ConnectStep(devices: devices, next: { step = 5 })
            case 5: ImportStep(next: { step = 6 })
            case 6: RiderStep(next: { step = 7 })
            default: CoachStep(next: finish)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
    }
}

/// Every step after the welcome: the step's number, six dots, the content, a button at the foot.
private struct StepScreen<Content: View, Foot: View>: View {
    let n: Int
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        MonoLabel("\(n) of 7")
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(1...7, id: \.self) { i in
                                Circle().fill(i == n ? Theme.cobalt : Theme.line).frame(width: 8, height: 8)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    content
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 24)
            }
            VStack(spacing: 10) { foot }
                .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
    }
}

// MARK: 1. Welcome

private struct WelcomeStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var error: String?
    @State private var working = false
    @State private var shown = 0
    @Environment(\.openingDone) private var openingDone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Theme.panel.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                RohvMark(size: 110)
                RohvName(size: 56)
                // The tagline arrives after the opening screen has gone: "in full colour" in the ribbon's colours.
                VStack(spacing: 2) {
                    Text("Your riding,").foregroundStyle(Color(hex: 0xE2DADC)).opacity(shown >= 1 ? 1 : 0)
                        .offset(y: shown >= 1 ? 0 : 8)
                    Text("in full colour.").foregroundStyle(Onboarding.fullColour).opacity(shown >= 2 ? 1 : 0)
                        .offset(y: shown >= 2 ? 0 : 8)
                }
                .font(Theme.heading(34)).multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                Spacer()
                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = [.fullName]   // never the email: Kova doesn't need it
                } onCompletion: { result in
                    Task { await signedIn(result) }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 52)
                .disabled(working)
                if let error {
                    Text(error).font(Theme.text(13)).foregroundStyle(Color(hex: 0xF2A3B8)).multilineTextAlignment(.center)
                }
                (Text("Your rides are yours. We never sell them, and no one sees them unless you choose. ")
                    + Text("[Privacy](\(ServerConfig.privacyURL.absoluteString))").underline())
                    .font(Theme.text(13)).foregroundStyle(Theme.panelLabel).multilineTextAlignment(.center)
                    .tint(.white)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .onAppear { if openingDone { reveal() } }
        .onChange(of: openingDone) { _, done in if done { reveal() } }
    }

    private func reveal() {
        guard shown == 0 else { return }
        if reduceMotion { shown = 2; return }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeOut(duration: 0.8)) { shown = 1 }
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.easeOut(duration: 1.0)) { shown = 2 }
        }
    }

    private func signedIn(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = e.localizedDescription }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let data = cred.identityToken, let jwt = String(data: data, encoding: .utf8) else {
                error = "Apple didn't finish signing you in. Give it another go."
                return
            }
            working = true
            defer { working = false }
            do {
                let previous = ServerConfig.token
                let r = try await APIClient().signInWithApple(identityToken: jwt, name: cred.fullName?.givenName)
                if previous == nil || r.new {
                    health.forgetLocalState()   // this phone's Apple Health state belongs to the account signed in
                }
                ServerConfig.token = r.token
                await model.refresh()
                next()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: 2. All your effort, together

/// Why it's worth it, before any setup (2 Dec 2026): each device caught a piece of the ride; Rohv joins them up.
/// On graphite like the welcome; the lines arrive one by one.
private struct IntroStep: View {
    let next: () -> Void
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pieces: [(symbol: String, colour: Color, text: String)] = [
        ("heart.fill", Theme.stripes[1], "Your watch felt every heartbeat."),
        ("mountain.2.fill", Theme.stripes[3], "Your Garmin saw every climb."),
        ("bolt.fill", Theme.stripes[0], "Your trainer counted every watt."),
    ]

    var body: some View {
        ZStack {
            Theme.panel.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                Spacer()
                VStack(alignment: .leading, spacing: 0) {
                    Text("All your effort,").foregroundStyle(.white)
                    Text("together.").foregroundStyle(Onboarding.fullColour)
                }
                .font(Theme.heading(46)).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
                        HStack(spacing: 14) {
                            Image(systemName: p.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.panel)
                                .frame(width: 38, height: 38).background(p.colour, in: Circle())
                                .accessibilityHidden(true)
                            Text(p.text).font(Theme.text(18, .medium)).foregroundStyle(.white)
                        }
                        .opacity(shown > i ? 1 : 0).offset(x: shown > i ? 0 : -16)
                    }
                }
                Text("Rohv joins them up, so you finally see the whole of what you did, and what you could do next.")
                    .font(Theme.text(17)).foregroundStyle(Color(hex: 0xE2DADC)).fixedSize(horizontal: false, vertical: true)
                    .opacity(shown > 3 ? 1 : 0)
                Spacer()
                Button("Bring it all together", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
                    .opacity(shown > 3 ? 1 : 0)
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .task {
            if reduceMotion { shown = 4; return }
            try? await Task.sleep(for: .milliseconds(400))
            for i in 1...4 {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { shown = i }
                try? await Task.sleep(for: .milliseconds(i < 3 ? 550 : 700))
            }
        }
    }
}

// MARK: 3. What you ride with

private struct DevicesStep: View {
    @Binding var selected: Set<RideDevice>
    let next: () -> Void

    var body: some View {
        StepScreen(n: 3) {
            Text("What do you ride with?").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            Text("Tap everything you use. Rohv stitches them into one ride: the map from one, heart rate from another, power from the trainer.")
                .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(RideDevice.allCases) { d in
                    let on = selected.contains(d)
                    Button {
                        if on { selected.remove(d) } else { selected.insert(d) }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: d.symbol).font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(on ? Theme.sand : Theme.inkMuted)
                                .frame(width: 36, height: 36).background(on ? Theme.cobalt : Theme.surfaceSelected, in: Circle())
                            Text(d.name).font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                            Text(d.detail).font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .padding(14)
                        .background(on ? Color.white : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(on ? Theme.cobalt : Theme.line, lineWidth: on ? 3 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
        } foot: {
            Button("Next", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
        }
    }
}

// MARK: 4. Bring rides in

private struct ConnectStep: View {
    let devices: Set<RideDevice>
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var picking = false
    @State private var fileState: String?
    @State private var uploading = false

    private var watch: Bool { devices.contains(.appleWatch) }
    private var garmin: Bool { devices.contains(.garmin) }
    private var zwift: Bool { devices.contains(.zwift) || devices.contains(.trainer) }

    var body: some View {
        StepScreen(n: 4) {
            Text("Let's bring your rides in").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            Text("A tap or two for each. You can add more any time from the gear on You.")
                .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            if garmin { garminCard }
            if zwift {
                card("Zwift", tag: garmin ? "VIA GARMIN" : "VIA APPLE HEALTH", tagColor: Theme.cobaltSoft,
                     text: garmin ? "One switch in Zwift: Settings › Connections › Garmin. Your indoor rides then travel to Garmin, power and all, and on to Rohv."
                                  : "One switch in Zwift: Settings › Connections › Apple Health. Your indoor rides arrive with distance and time. For power too, connect Garmin or ride with an Apple Watch.") { EmptyView() }
            }
            card("Apple Health", tag: health.isConnected ? "CONNECTED" : "ON THIS PHONE",
                 tagColor: health.isConnected ? Theme.sand : Theme.surfaceSelected, text: healthText) {
                if health.isConnected {
                    Label("Connected", systemImage: "checkmark.circle.fill").font(Theme.text(15, .medium)).foregroundStyle(Theme.cobalt)
                } else {
                    Button("Allow Apple Health") {
                        let since = Calendar.current.date(byAdding: .year, value: -2, to: Date())!
                        Task { await health.connect(importSince: since) }
                    }
                    .buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
                }
            }
            if garmin {
                card("Your older Garmin rides", tag: "ONE-OFF", tagColor: Theme.surfaceSelected,
                     text: "Signing in brings new rides only. For the ones before, ask Garmin for your data: they email you a file, usually within a day or two. Add it here and your whole history joins in, Zwift rides too.") {
                    VStack(spacing: 8) {
                        Link("Ask Garmin for my file", destination: Onboarding.garminExport)
                            .font(Theme.text(15, .medium)).foregroundStyle(Theme.cobalt).frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(Capsule().stroke(Theme.line))
                        Button(uploading ? "Sending…" : "Add my Garmin file") { picking = true }
                            .buttonStyle(SecondaryButton()).frame(maxWidth: .infinity).disabled(uploading)
                        if let fileState { Text(fileState).font(Theme.text(13)).foregroundStyle(Theme.inkSoft) }
                    }
                }
            }
        } foot: {
            Button("Next", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
            Button("I'll do this later", action: next).font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
        }
        .task { if model.connections.isEmpty { await model.refresh() } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, UTType(filenameExtension: "fit") ?? .data]) { result in
            if case .success(let url) = result { Task { await send(url) } }
        }
    }

    /// Garmin Connect (2 Dec 2026): the rider signs in on Garmin's own page, and new rides are pushed from then on.
    /// Named "Garmin Connect" with its tile (Garmin's brand rules), as in Settings.
    @ViewBuilder private var garminCard: some View {
        let c = model.connections.first { $0.provider == "garmin" }
        let on = c?.state == "connected"
        card("Garmin Connect", icon: "GarminConnect", tag: on ? "CONNECTED" : "NEW RIDES", tagColor: Theme.sand,
             text: on ? "You're in. Every ride you save on your Garmin from now on finds its own way here."
                      : "Sign in with Garmin and every ride you finish lands in Rohv by itself: the map, the climbing, heart rate and power.") {
            if on {
                Label("Connected", systemImage: "checkmark.circle.fill").font(Theme.text(15, .medium)).foregroundStyle(Theme.cobalt)
            } else if let c, c.availability == "available" {
                SignInConnectButton(connection: c, title: "Sign in with Garmin").frame(maxWidth: .infinity)
                if let e = model.error { Text(e).font(Theme.text(13)).foregroundStyle(Theme.heart) }
            } else {
                Text("Garmin sign-in isn't open yet. Meanwhile, your rides can come through Apple Health below.")
                    .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    private var healthText: String {
        if watch { return "Two years of rides, with their route, heart rate and any power, plus the numbers that show how you're recovering. New rides arrive by themselves. Rohv reads only those: never your sleep or other workouts." }
        if garmin || zwift { return "No Apple Watch? Garmin and Zwift can copy rides into Apple Health, so some arrive today, without the map or power. In Garmin Connect: More › Settings › Connected Apps › Apple Health." }
        return "Any rides your phone or other apps have saved to Apple Health, two years back."
    }

    private func send(_ url: URL) async {
        uploading = true
        defer { uploading = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try await APIClient().uploadGarminFile(url)
            fileState = "Got it! Your older rides are on their way in; each one shows up as it lands."
        } catch {
            fileState = "Couldn't send it: \(error.localizedDescription)"
        }
    }

    private func card<C: View>(_ title: String, icon: String? = nil, tag: String, tagColor: Color, text: String,
                               @ViewBuilder action: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let icon {
                    Image(icon).resizable().frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)).accessibilityHidden(true)
                }
                Text(title).font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Text(tag).font(Theme.mono(10)).tracking(1.2).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(tagColor, in: Capsule())
            }
            Text(text).font(Theme.text(15)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(16).surfaceCard()
    }
}

// MARK: 5. Importing

private struct ImportStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var garmin: APIClient.GarminImport?

    private var added: Int { model.rides.filter { $0.hidden == nil }.count }

    var body: some View {
        StepScreen(n: 5) {
            Text("Your rides are rolling in").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 10) {
                MonoLabel("Rides so far", color: Theme.cobaltSoft)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    CountingText(value: Double(added)).font(Theme.hero(64))
                    if let p = health.progress, p.total > 0 {
                        Text("Apple Health \(p.done) of \(p.total)").font(Theme.text(15)).foregroundStyle(Theme.cobaltSoft)
                    }
                }
                if let g = garmin, g.state == "adding" || g.state == "done" {
                    Text(g.state == "adding" ? "Garmin file: \(g.added ?? 0) rides added so far"
                                             : "Garmin file: \(g.added ?? 0) rides added")
                        .font(Theme.text(14)).foregroundStyle(Color(hex: 0xE3E8F7))
                }
            }
            .foregroundStyle(.white)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cobalt, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(added == 0 && health.progress == nil
                 ? "Nothing here yet, and that's fine. Rides appear as each source sends them, and a Garmin file can take a little while."
                 : "No need to wait here. Close Rohv whenever you like; it carries on where it stopped next time you open it.")
                .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
        } foot: {
            Button("While that runs, make it yours", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
        }
        .task {
            while !Task.isCancelled {
                garmin = try? await APIClient().garminImport()
                await model.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}

// MARK: 6. Make it yours

private struct RiderStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var building = false
    @State private var error: String?

    var body: some View {
        StepScreen(n: 6) {
            Text("Make it yours").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel("What should we call you?")
                TextField("Your first name", text: $name).textFieldStyle(.roundedBorder).font(Theme.text(17))
                    .textContentType(.givenName).submitLabel(.done)
            }
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 30)).foregroundStyle(Theme.cobalt)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your rider").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Text("The little you that rides on your rider card and every ride card.").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    Button("Dress my rider ›") { building = true }.font(Theme.text(14, .semibold)).tint(Theme.cobalt)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
            HomeSetting()
            if let error { Text(error).font(Theme.text(13)).foregroundStyle(Theme.heart) }
        } foot: {
            Button("Next") { Task { await saveName(); next() } }.buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $building) { AvatarBuilder(quick: true).environmentObject(model) }
        .task {
            if let me = try? await APIClient().me(), me.name != "Rider" { name = me.name }
        }
    }

    private func saveName() async {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        do { _ = try await APIClient().updateMe(name: n, avatar: nil) } catch { self.error = error.localizedDescription }
    }
}

// MARK: 7. Your coach (opt-in, 2 Dec 2026)

/// The coach is off until the rider agrees to what it reads (backend coach.CONSENT). Skipped when the server can't run
/// it; "Maybe later" leaves it off (Settings and the Coach tab can turn it on later).
private struct CoachStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @State private var consent: CoachConsent?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        StepScreen(n: 7) {
            if let c = consent { CoachConsentText(ask: c.ask) } else { ProgressView().padding(40) }
            if let error { Text(error).font(Theme.text(13)).foregroundStyle(Theme.heart) }
        } foot: {
            if let c = consent {
                Button(c.ask.yes) { Task { await agree(c) } }
                    .buttonStyle(PrimaryButton()).frame(maxWidth: .infinity).disabled(working)
                Button(c.ask.no, action: next).font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
            }
        }
        .task {
            guard let c = try? await APIClient().coachConsent(), c.available, !c.on else { next(); return }
            consent = c
        }
    }

    private func agree(_ c: CoachConsent) async {
        working = true
        defer { working = false }
        do {
            _ = try await APIClient().setCoachConsent(on: true, wording: c.ask.wording)
            next()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
