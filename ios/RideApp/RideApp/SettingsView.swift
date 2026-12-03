import AuthenticationServices
import MapKit
import SwiftUI

/// One page from You's gear (2 Dec 2026): where your rides come from, home, the coach, the Watch, your account,
/// About, and the dev login (the backend's address and a token from `python -m backend create-user`). Pushed onto
/// You's navigation stack, so it has no stack of its own.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var server = ServerConfig.serverURL?.absoluteString ?? ""
    @State private var token = ServerConfig.token ?? ""
    @State private var saved = false
    @FocusState private var editing: Bool
    @State private var developer = false
    @State private var confirmDelete = false
    @State private var accountError: String?
    @EnvironmentObject private var health: HealthSync
    @AppStorage(Onboarding.doneKey) private var onboarded = true
    @State private var appleLinked: Bool?

    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings").font(Theme.heading(44)).foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 4)

                    SourcesSection()

                    MonoLabel("You and the coach").padding(.horizontal, 4).padding(.top, 12)
                    HomeSetting()

                    CoachOnOffCard()

                    CoachSettingsCard()

                    if WatchSessions.supported { WatchSettingsCard() }

                    AboutRohvRow()

                    // Your account (30 Nov 2026): the privacy policy, sign out, delete everything.
                    MonoLabel("Your account").padding(.horizontal, 4).padding(.top, 12)
                    VStack(alignment: .leading, spacing: 10) {
                        if appleLinked == false {
                            // Riders who started with a developer token: tie the account to their Apple ID, so
                            // signing in on a new phone finds it.
                            Text("Link this account to your Apple ID, so signing in on another phone finds it.")
                                .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                            SignInWithAppleButton(.continue) { $0.requestedScopes = [] } onCompletion: { result in
                                Task { await link(result) }
                            }
                            .signInWithAppleButtonStyle(.black).frame(height: 44)
                        }
                        Link("Privacy: what Rohv keeps and who sees it", destination: ServerConfig.privacyURL)
                            .font(Theme.text(15, .medium)).tint(Theme.cobalt)
                        Button("Sign out") { signOut() }.font(Theme.text(15, .medium)).tint(Theme.cobalt)
                        Button("Delete my account", role: .destructive) { confirmDelete = true }
                            .font(Theme.text(15, .medium))
                        if let accountError { Text(accountError).font(Theme.text(13)).foregroundStyle(Theme.heart) }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).surfaceCard(radius: 16)
                    .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete everything", role: .destructive) { Task { await deleteAccount() } }
                    } message: {
                        Text("Your rides, their files, recovery data, goals, plans and the coach's notes are deleted from Rohv's server. This can't be undone. Nothing is deleted from Apple Health or Garmin.")
                    }

                    // The developer's own server and token, out of the way (30 Nov 2026).
                    DisclosureGroup("Developer", isExpanded: $developer) {
                    VStack(alignment: .leading, spacing: 12) {
                    MonoLabel("Development server").padding(.horizontal, 4).padding(.top, 12)
                    VStack(alignment: .leading, spacing: 0) {
                        field("Server", text: $server, prompt: ServerConfig.defaultServer.absoluteString, url: true)
                        Rectangle().fill(Theme.line).frame(height: 1)
                        // A plain field, not SecureField: iOS would offer to save the dev token as a password.
                        field("Token", text: $token, prompt: "Paste the token", url: false)
                    }
                    .surfaceCard(radius: 16)

                    Text("For development only: another server's address, and a token from python -m backend new-token.")
                        .font(Theme.text(13)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 4)

                    Button("Save and check") {
                        editing = false
                        ServerConfig.serverURL = URL(string: server.trimmingCharacters(in: .whitespaces))
                        ServerConfig.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task {
                            await model.refresh()
                            saved = true
                        }
                    }
                    .buttonStyle(PrimaryButton())
                    }
                    }
                    .font(Theme.text(15, .medium)).tint(Theme.inkMuted).padding(.horizontal, 4)

                    VStack(alignment: .leading, spacing: 4) {
                        MonoLabel("Credits")
                        Text("Place names: GeoNames (geonames.org), CC BY 4.0. Fonts: Instrument Serif, IBM Plex, Doto, under the SIL Open Font License.")
                            .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                    }
                    .padding(.horizontal, 4).padding(.top, 16)
                    // Which build this is, so a tester can say (2 Dec 2026).
                    MonoLabel(AppVersion.text).padding(.horizontal, 4).padding(.top, 4)
                    if saved {
                        if let error = model.error {
                            Text(error).font(Theme.text(14)).foregroundStyle(Theme.heart)
                        } else {
                            Label("Connected to the server", systemImage: "checkmark.circle.fill")
                                .font(Theme.text(14, .medium)).foregroundStyle(Theme.cobalt)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)  // drag down to put the keyboard away
            .refreshable { await model.refresh() }
            .task { appleLinked = (try? await APIClient().me())?.apple }
            .background(Theme.ground.ignoresSafeArea())
            // No page-wide tap to put the keyboard away: it swallowed the Apple button's taps (2 Dec 2026).
            // Drag down, Return or Done does it instead.
            .toolbar(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editing = false }.font(Theme.text(16, .semibold))
                }
            }
    }

    private func link(_ result: Result<ASAuthorization, Error>) async {
        accountError = nil
        let auth: ASAuthorization
        switch result {
        case .success(let a): auth = a
        case .failure(let error):
            let code = (error as? ASAuthorizationError)?.code
            if code == .canceled { return }   // the rider closed the sheet
            accountError = "Apple couldn't finish that (error \((error as NSError).code)). Check you're signed in to your Apple Account in the iPhone's Settings, then try again."
            return
        }
        guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
              let data = cred.identityToken, let jwt = String(data: data, encoding: .utf8) else {
            accountError = "Apple didn't send back a sign-in. Try again?"
            return
        }
        do {
            let r = try await APIClient().signInWithApple(identityToken: jwt, name: nil)
            ServerConfig.token = r.token          // linking hands out a fresh token
            appleLinked = r.me.apple ?? true
        } catch {
            accountError = "Couldn't link it: \(error.localizedDescription)"
        }
    }

    /// Back to the welcome screen. Nothing is deleted; this phone forgets what it sent for this account.
    private func signOut() {
        ServerConfig.token = nil
        health.forgetLocalState()
        onboarded = false
    }

    private func deleteAccount() async {
        do {
            try await APIClient().deleteAccount()
            signOut()
        } catch {
            accountError = "Couldn't delete it: \(error.localizedDescription)"
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, url: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MonoLabel(label)
            TextField(prompt, text: text)
                .focused($editing)
                .submitLabel(.done)
                .onSubmit { editing = false }
                .font(url ? Theme.text(15) : Theme.mono(14))
                .foregroundStyle(Theme.ink)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(url ? .URL : .default)
                #endif
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}


/// Home: where "from home" routes start, which route is the home loop, and what the ride card hides.
/// Worked out from rides unless the rider sets it (searching Apple Maps for an address).
struct HomeSetting: View {
    @State private var home: HomeInfo?
    @State private var changing = false
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?
    @StateObject private var search = PlaceSearch()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MonoLabel("Home")
            if let h = home {
                if h.source == "set" {
                    Text(h.label?.isEmpty == false ? h.label! : "Set by you").font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Text("Set by you.").font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                } else if h.source == "rides" {
                    Text(h.label.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "From your rides")
                        .font(Theme.text(16, .semibold)).foregroundStyle(Theme.ink)
                    Text("Worked out from your rides: \(h.rides ?? 0) of them started here in the past year.")
                        .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Not known yet. Rohv learns it from where your rides start, or you can set it now.").font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
                }
            } else if error == nil {
                ProgressView().controlSize(.small)
            }
            Text("Used to plan routes from your door, spot your home loop, and hide the map around your home on ride cards.")
                .font(Theme.text(12)).foregroundStyle(Theme.label)
                .fixedSize(horizontal: false, vertical: true)
            if changing {
                TextField("Your address", text: $query)
                    .font(Theme.text(15)).focused($focused).autocorrectionDisabled()
                    .submitLabel(.search)
                    .onChange(of: query) { _, t in search.update(t) }
                    .padding(10)
                    .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                ForEach(search.results, id: \.self) { c in
                    Button { pick(c) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "house").foregroundStyle(Theme.cobalt)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.title).font(Theme.text(15, .medium)).foregroundStyle(Theme.ink)
                                if !c.subtitle.isEmpty { Text(c.subtitle).font(Theme.text(12)).foregroundStyle(Theme.inkMuted) }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
            }
            HStack(spacing: 16) {
                Button(changing ? "Cancel" : (home?.source == "set" ? "Change" : "Set my address")) {
                    changing.toggle()
                    query = ""
                    focused = changing
                }
                if home?.source == "set" && !changing {
                    Button("Use my rides instead") { reset() }
                }
                if busy { ProgressView().controlSize(.small) }
            }
            .font(Theme.text(14, .medium)).foregroundStyle(Theme.cobalt).buttonStyle(.plain)
            if let error { Text(error).font(Theme.text(13)).foregroundStyle(Theme.heart) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: 16)
        .task { await load() }
    }

    private func load() async {
        do { home = try await APIClient().home(); error = nil } catch { self.error = error.localizedDescription }
    }

    private func pick(_ c: MKLocalSearchCompletion) {
        busy = true
        Task {
            defer { busy = false }
            guard let p = await PlaceSearch.place(c), let lat = p["lat"] as? Double, let lon = p["lon"] as? Double else {
                error = "Apple Maps couldn't place that; try another way of writing it."
                return
            }
            do {
                home = try await APIClient().setHome(lat: lat, lon: lon, label: c.title)
                changing = false
                focused = false
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    private func reset() {
        busy = true
        Task {
            defer { busy = false }
            do { home = try await APIClient().clearHome(); error = nil } catch { self.error = error.localizedDescription }
        }
    }
}
