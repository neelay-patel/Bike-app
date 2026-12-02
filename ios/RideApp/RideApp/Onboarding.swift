import AuthenticationServices
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Onboarding a new rider (30 Nov 2026; canvas "Eighth pass"; docs/onboarding.md)
// Seven steps from download to the first ride card: Sign in with Apple, what you ride with, bringing rides in
// (each source its own way, said plainly), importing, making it yours, the coach (opt-in, 2 Dec 2026), the first card. Every step but the
// first can be skipped. Riders who were already signed in (the developer) never see it.

enum Onboarding {
    static let doneKey = "onboarding.done"
    static let devicesKey = "onboarding.devices"
    /// Garmin's own page for asking for your data (the export file with every ride).
    static let garminExport = URL(string: "https://www.garmin.com/en-US/account/datamanagement/exportdata/")!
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
        case .garmin: "Watch or Edge"
        case .zwift: "Indoor rides, power"
        case .trainer: "Through Zwift or the Watch"
        case .wahoo: "Coming later"
        case .phone: "Apple Health only"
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
            case 2: DevicesStep(selected: Binding(get: { devices }, set: { devicesRaw = $0.map(\.rawValue).sorted().joined(separator: ",") }),
                                next: { step = 3 })
            case 3: ConnectStep(devices: devices, next: { step = 4 })
            case 4: ImportStep(next: { step = 5 })
            case 5: RiderStep(next: { step = 6 })
            case 6: CoachStep(next: { step = 7 })
            default: FirstCardStep(finish: finish)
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

    var body: some View {
        ZStack {
            Theme.panel.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                RohvMark(size: 110)
                RohvName(size: 56)
                Text("Every device you ride with, in one ride. What it says about you, and what to do next.")
                    .font(Theme.text(17)).foregroundStyle(Color(hex: 0xE2DADC)).multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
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
                (Text("Your rides are yours: never sold, never shown to anyone you don't choose. ")
                    + Text("[Privacy](\(ServerConfig.privacyURL.absoluteString))").underline())
                    .font(Theme.text(13)).foregroundStyle(Theme.panelLabel).multilineTextAlignment(.center)
                    .tint(.white)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
    }

    private func signedIn(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = e.localizedDescription }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let data = cred.identityToken, let jwt = String(data: data, encoding: .utf8) else {
                error = "Apple didn't send a sign-in. Try again."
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

// MARK: 2. What you ride with

private struct DevicesStep: View {
    @Binding var selected: Set<RideDevice>
    let next: () -> Void

    var body: some View {
        StepScreen(n: 2) {
            Text("What do you ride with?").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            Text("Pick everything. Rohv joins them into one ride: the route from one, heart rate from another, power from the trainer.")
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

// MARK: 3. Bring rides in

private struct ConnectStep: View {
    let devices: Set<RideDevice>
    let next: () -> Void
    @EnvironmentObject var health: HealthSync
    @State private var picking = false
    @State private var fileState: String?
    @State private var uploading = false

    private var watch: Bool { devices.contains(.appleWatch) }
    private var garmin: Bool { devices.contains(.garmin) }
    private var zwift: Bool { devices.contains(.zwift) || devices.contains(.trainer) }

    var body: some View {
        StepScreen(n: 3) {
            Text("Bring your rides in").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            if garmin {
                card("Garmin", tag: "NEW RIDES", tagColor: Theme.sand,
                     text: "Sign in with Garmin and every ride from your watch arrives on its own, with the map, heart rate and climbing. It's waiting on Garmin's approval; until then, your rides come through Apple Health below.") {
                    Text("Sign in with Garmin · coming soon").font(Theme.text(15, .medium)).foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 44).overlay(Capsule().stroke(Theme.line))
                }
            }
            if zwift {
                card("Zwift", tag: garmin ? "THROUGH GARMIN" : "THROUGH APPLE HEALTH", tagColor: Theme.cobaltSoft,
                     text: garmin ? "In Zwift: Settings › Connections › Garmin. Your trainer rides then reach Garmin with their power, and Rohv with them."
                                  : "In Zwift: Settings › Connections › Apple Health. Rides arrive with their distance and time; power needs Garmin or an Apple Watch.") { EmptyView() }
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
                card("Your Garmin history", tag: "ONCE", tagColor: Theme.surfaceSelected,
                     text: "Garmin's sign-in sends new rides only. For the ones before, ask Garmin for your data (it emails a file, usually within a day or two), then add it here. Zwift's rides are in it too.") {
                    VStack(spacing: 8) {
                        Link("How to get your Garmin file", destination: Onboarding.garminExport)
                            .font(Theme.text(15, .medium)).frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(Capsule().stroke(Theme.line))
                        Button(uploading ? "Sending…" : "Add the file") { picking = true }
                            .buttonStyle(SecondaryButton()).frame(maxWidth: .infinity).disabled(uploading)
                        if let fileState { Text(fileState).font(Theme.text(13)).foregroundStyle(Theme.inkSoft) }
                    }
                }
            }
        } foot: {
            Button("Next", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
            Button("Skip for now", action: next).font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, UTType(filenameExtension: "fit") ?? .data]) { result in
            if case .success(let url) = result { Task { await send(url) } }
        }
    }

    private var healthText: String {
        if watch { return "Your rides with their route, heart rate and power, and your recovery numbers, two years back. New rides arrive on their own." }
        if garmin || zwift { return "Garmin and Zwift can share rides with Apple Health (in Garmin Connect: More › Settings › Connected Apps › Apple Health). They arrive without a map or power, but on day one." }
        return "Rides your phone or other apps saved to Apple Health."
    }

    private func send(_ url: URL) async {
        uploading = true
        defer { uploading = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try await APIClient().uploadGarminFile(url)
            fileState = "Got it. Your Garmin rides are being added; they'll show as they arrive."
        } catch {
            fileState = "Couldn't send it: \(error.localizedDescription)"
        }
    }

    private func card<C: View>(_ title: String, tag: String, tagColor: Color, text: String,
                               @ViewBuilder action: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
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

// MARK: 4. Importing

private struct ImportStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var garmin: APIClient.GarminImport?

    private var added: Int { model.rides.filter { $0.hidden == nil }.count }

    var body: some View {
        StepScreen(n: 4) {
            Text("Bringing in your rides").font(Theme.heading(34)).foregroundStyle(Theme.ink)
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
                 ? "Nothing yet. Rides show up here as each source sends them; Garmin's file can take a while."
                 : "You can close Rohv. It picks up where it left off next time it opens.")
                .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
        } foot: {
            Button("Meanwhile, make it yours", action: next).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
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

// MARK: 5. Make it yours

private struct RiderStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var building = false
    @State private var error: String?

    var body: some View {
        StepScreen(n: 5) {
            Text("Make it yours").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel("Your name on your rider card")
                TextField("Your name", text: $name).textFieldStyle(.roundedBorder).font(Theme.text(17))
                    .textContentType(.givenName).submitLabel(.done)
            }
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 30)).foregroundStyle(Theme.cobalt)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your avatar").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Text("On your rider card and behind every ride card.").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    Button("Make your avatar ›") { building = true }.font(Theme.text(14, .semibold)).tint(Theme.cobalt)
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

// MARK: 6. Your coach (opt-in, 2 Dec 2026)

/// The coach is off until the rider agrees to what it reads (backend coach.CONSENT). Skipped when the server can't run
/// it; "Not now" leaves it off (Settings and the Coach tab can turn it on later).
private struct CoachStep: View {
    let next: () -> Void
    @EnvironmentObject var model: AppModel
    @State private var consent: CoachConsent?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        StepScreen(n: 6) {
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

// MARK: 7. Your first card

private struct FirstCardStep: View {
    let finish: () -> Void
    @EnvironmentObject var model: AppModel
    @StateObject private var card = CardRenderer()
    @State private var goal = false

    private var latest: RideSummary? { model.rides.first { $0.hidden == nil && ($0.effort == nil || $0.effort == $0.rideId) } }

    var body: some View {
        StepScreen(n: 7) {
            Text(latest == nil ? "Your first card is on its way" : "Your first card").font(Theme.heading(34)).foregroundStyle(Theme.ink)
            if let ride = latest {
                RideCard(renderer: card, rideId: ride.rideId, entrance: true)
            } else {
                Text("It appears in Efforts as soon as a ride arrives: from Apple Health, Garmin's file, or your next ride.")
                    .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Want a plan?").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                Text("Say what you're after in your own words. The coach builds your week around the riding you already do.")
                    .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                Button("Set a goal ›") { goal = true }.font(Theme.text(14, .semibold)).tint(Theme.cobalt)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
        } foot: {
            Button("Start riding with Rohv", action: finish).buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $goal) { GoalFlow().environmentObject(model) }
    }
}
