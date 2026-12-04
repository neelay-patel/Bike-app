import AuthenticationServices
import SwiftUI

/// One card per source: connect once, then rides arrive on their own. The top of Settings (2 Dec 2026: one
/// settings page from You's gear, was a Sources sheet with its own gear for a second Settings sheet).
struct SourcesSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel("Where your rides come from").padding(.horizontal, 4)
            StatusLine()
            AppleHealthCard().arrive(0)
            MonoLabel("Accounts").padding(.horizontal, 4).padding(.top, 8)
            ForEach(Array(model.connections.filter { $0.auth != "device" }.enumerated()), id: \.element.id) { i, c in
                ProviderCard(connection: c).arrive(1 + i)
            }
        }
    }
}

struct AppleHealthCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var health: HealthSync
    @State private var since = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 1))!
    @State private var confirmDisconnect = false
    @State private var older = false

    private var watchRides: Int? { model.connections.first { $0.provider == "apple_health" }?.recordings }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Apple Health", systemImage: "heart.text.square.fill")
                    .font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                StateBadge(state: health.isConnected ? "connected" : "not_connected")
            }
            if health.isConnected, let n = watchRides {
                MonoLabel(n == 0 ? "No rides yet" : "\(n) rides")
            }
            // Settings that breathe (polish audit 19, 4 Dec 2026): one sentence, the full list folded away.
            Text("Your Watch rides, and how you're recovering.")
                .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            WhatWeRead("Cycling workouts, their routes, and the heart rate, calories, distance, power, cadence and speed recorded during them. For recovery: heart rate for 3 minutes after each ride, VO2 max, HRV, resting heart rate and Cardio Recovery. Recovery data is only ever shown to you.")
            if health.isConnected && health.needsPermission {
                Button("Allow new data") { Task { await health.allowNewData(); await model.refresh() } }
                    .buttonStyle(PrimaryButton())
            }
            if !health.isConnected {
                Text("On the Health screen, turn on every item and choose \"All Recorded Data\" so older rides can be imported. For new rides to arrive in the background, keep Background App Refresh on for Rohv.")
                    .font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
            }
            if !health.isConnected {
                DatePicker("Import rides since", selection: $since, displayedComponents: .date)
                    .font(Theme.text(15)).tint(Theme.cobalt)
            } else {
                // Older rides, folded away once connected: it's done once, rarely again.
                DisclosureGroup("Import older rides", isExpanded: $older) {
                    DatePicker("Since", selection: $since, displayedComponents: .date)
                        .font(Theme.text(15)).tint(Theme.cobalt).padding(.top, 6)
                }
                .font(Theme.text(14, .medium)).tint(Theme.inkMuted)
            }
            if let p = health.progress {
                ProgressView(value: Double(p.done), total: Double(max(p.total, 1))) {
                    Text("Sending \(p.done) of \(p.total)").font(Theme.mono(12))
                }
                .tint(Theme.cobalt)
            }
            if let message = health.lastMessage {
                Text(message).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
            }
            HStack {
                if health.isConnected {
                    if older {
                        Button("Import") { Task { await health.importHistory(since: since); await model.refresh() } }
                            .buttonStyle(SecondaryButton())
                    }
                    Spacer()
                    Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                        .buttonStyle(SecondaryButton(color: Theme.heart))
                } else {
                    Button("Connect Apple Health") { Task { await health.connect(importSince: since); await model.refresh() } }
                        .buttonStyle(PrimaryButton())
                }
            }
            .disabled(health.isWorking)
        }
        .padding(16).surfaceCard()
        .confirmationDialog("Disconnect Apple Health?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect and delete its rides", role: .destructive) {
                Task { await health.disconnect(); await model.refresh() }
            }
        } message: {
            Text("Rides sent from Apple Health are deleted from the server. To stop access fully, also turn it off in the Health app.")
        }
    }
}

struct ProviderCard: View {
    @EnvironmentObject var model: AppModel
    let connection: Connection
    @State private var showKeySheet = false
    @State private var confirmDisconnect = false

    private var connected: Bool { connection.state != "not_connected" }

    /// "412 rides · checked 5 min ago"
    private var status: String {
        var parts = [connection.recordings == 0 ? "No rides yet" : "\(connection.recordings) rides"]
        if let at = connection.lastSyncAt {
            parts.append("checked " + Date(timeIntervalSince1970: at)
                .formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: connection.provider == "garmin" ? .center : .firstTextBaseline) {
                if connection.provider == "garmin" {   // Garmin's brand rules: the full app name and its tile
                    Image("GarminConnect").resizable().frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .accessibilityHidden(true)
                }
                Text(connection.name).font(Theme.text(17, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                StateBadge(state: connection.availability == "available" ? connection.state : connection.availability)
            }
            if connected, connection.availability == "available" { MonoLabel(status) }
            if !connection.notes.isEmpty {
                Text(connection.notes).font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            WhatWeRead(connection.gives)
            if let detail = connection.detail {
                Text(detail).font(Theme.text(13)).foregroundStyle(Theme.heart)
            }
            if connection.availability == "available" {
                HStack {
                    if connected {
                        Spacer()
                        // A key that stopped working (they expire): a new one, keeping every ride (4 Dec 2026).
                        if connection.auth == "api_key" && connection.state == "error" {
                            Button("New key") { showKeySheet = true }.buttonStyle(PrimaryButton())
                        }
                        if connection.auth != "oauth2" {   // Garmin sign-in: rides are pushed, there's nothing to pull
                            Button("Sync now") { Task { await model.run("Couldn't sync \(connection.name)") { _ = try await APIClient().sync(connection.provider) } } }
                                .buttonStyle(SecondaryButton())
                        }
                        Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                            .buttonStyle(SecondaryButton(color: Theme.heart))
                    } else if connection.auth == "api_key" {
                        Button("Connect") { showKeySheet = true }.buttonStyle(PrimaryButton())
                    } else if connection.auth == "oauth2" {
                        SignInConnectButton(connection: connection)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16).surfaceCard()
        .sheet(isPresented: $showKeySheet) { APIKeySheet(connection: connection, replacing: connected) }
        .confirmationDialog("Disconnect \(connection.name)?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect and delete its rides", role: .destructive) {
                Task { await model.run("Couldn't disconnect \(connection.name)") { try await APIClient().disconnect(connection.provider) } }
            }
        }
    }
}

/// Sign in with a provider (Garmin Connect, 2 Dec 2026): the server makes the sign-in address, the rider approves on
/// the provider's own site in a sign-in sheet, and the server sends them back to rohv://, which closes the sheet.
struct SignInConnectButton: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    let connection: Connection
    var title: String? = nil   // setup says "Sign in with Garmin"; Settings, "Connect Garmin Connect"
    @State private var working = false

    struct Refused: LocalizedError { let errorDescription: String? }

    var body: some View {
        Button(working ? "Connecting…" : (title ?? "Connect \(connection.name)")) {
            Task {
                working = true
                await model.run("Couldn't connect \(connection.name)") {
                    let url = try await APIClient().authorizeURL(connection.provider)
                    let back: URL
                    do {
                        back = try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "rohv")
                    } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
                        return   // closed the sheet: nothing to say
                    }
                    let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    if items.first(where: { $0.name == "ok" })?.value != "1" {
                        throw Refused(errorDescription: items.first(where: { $0.name == "message" })?.value)
                    }
                }
                working = false
            }
        }
        .buttonStyle(PrimaryButton())
        .disabled(working)
    }
}

/// For providers that use a personal API key (Garmin's Personal tier).
struct APIKeySheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let connection: Connection
    /// A new key for a connected source: its rides stay, and it carries on from the last sync.
    var replacing = false
    @State private var key = ""
    @State private var since = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 1))!
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Personal API key", text: $key)
                        .autocorrectionDisabled()
                    if !replacing {
                        DatePicker("Import rides since", selection: $since, displayedComponents: .date)
                    }
                } footer: {
                    Text(replacing
                         ? "Make a new key in Garmin Connect on the web: Settings → Personal API (choose a year, so it lasts). Your rides stay, and any you missed join in. It's stored encrypted on the server."
                         : "Create the key in Garmin Connect on the web: Settings → Personal API. It's stored encrypted on the server.")
                }
                if let error { Text(error).foregroundStyle(Theme.heart) }
            }
            .font(Theme.text(15))
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(connection.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(replacing ? "Save" : "Connect") {
                        working = true
                        Task {
                            do {
                                try await APIClient().connect(connection.provider, credentials: ["api_key": key], since: replacing ? nil : since)
                                await model.refresh()
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                            working = false
                        }
                    }
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
        }
        .tint(Theme.cobalt)
    }
}

struct StateBadge: View {
    let state: String

    var body: some View {
        let (text, color): (String, Color) = switch state {
        case "connected": ("Connected", Theme.cobalt)
        case "error": ("Problem", Theme.heart)
        case "planned": ("Coming soon", Theme.label)
        case "blocked": ("Not available yet", Theme.label)
        default: ("Not connected", Theme.label)
        }
        HStack(spacing: 6) {
            if state == "connected" {
                // Live: rides arrive on their own.
                Circle().fill(color).frame(width: 7, height: 7)
                    .background(Ripple(color: color, size: 8))
                    .accessibilityHidden(true)
            }
            MonoLabel(text, color: color)
        }
    }
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.text(15, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18).frame(minHeight: 44)
            .background(Theme.cobalt.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
    }
}

struct SecondaryButton: ButtonStyle {
    var color: Color = Theme.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.text(14, .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(configuration.isPressed ? Theme.surfaceSelected : Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
    }
}

/// What a source reads, folded away under one line (polish audit 19, 4 Dec 2026).
struct WhatWeRead: View {
    let text: String
    @State private var open = false

    init(_ text: String) { self.text = text }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            Text(text).font(Theme.text(13)).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            Text("What we read").font(Theme.text(14, .medium)).foregroundStyle(Theme.inkMuted)
        }
        .tint(Theme.inkMuted)
    }
}
