// SPDX-License-Identifier: MIT OR Apache-2.0
// Copyright (c) 2024-2025 OBIVERSE LLC

/// # BeeVerse App - Sovereign Computing
///
/// Multi-platform SwiftUI app showcasing the BeeVerse sovereign OS layer.
/// Runs on iOS, iPadOS, macOS, tvOS, and visionOS.

import SwiftUI
import BeeVerse

@main
struct BeeVerseApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environmentObject(appState)
        }
        #endif
    }
}

// MARK: - App State

@MainActor
class AppState: ObservableObject {
    @Published var isInitialized = false
    @Published var isUnlocked = false
    @Published var npub: String = ""
    @Published var mobi: String = ""
    @Published var error: String?

    private var stack: BeeVerseStack?

    var dataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BeeVerse")
    }

    func initialize() async {
        do {
            if BeeVerse.exists(at: dataDirectory) {
                // Show unlock screen
                isInitialized = true
            } else {
                // First launch - create new identity
                isInitialized = false
            }
        }
    }

    func create() async throws -> String {
        let newStack = try await BeeVerse.createFull(dataDirectory: dataDirectory)
        self.stack = newStack
        self.npub = newStack.npub
        self.mobi = newStack.mobi
        self.isInitialized = true
        self.isUnlocked = true
        return newStack.mnemonic
    }

    func restore(mnemonic: String) async throws {
        let newStack = try await BeeVerse.createFull(
            dataDirectory: dataDirectory,
            mnemonic: mnemonic
        )
        self.stack = newStack
        self.npub = newStack.npub
        self.mobi = newStack.mobi
        self.isInitialized = true
        self.isUnlocked = true
    }

    func lock() async {
        await stack?.lock()
        isUnlocked = false
    }

    func wipe() throws {
        try BeeVerse.wipe(at: dataDirectory)
        stack = nil
        isInitialized = false
        isUnlocked = false
        npub = ""
        mobi = ""
    }

    func read(_ path: String) async throws -> Scroll? {
        try await stack?.kernel.read(path)
    }

    func write(_ path: String, data: [String: ScrollData]) async throws -> Scroll? {
        try await stack?.kernel.write(path, data)
    }
}

// MARK: - Content View

struct ContentView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Group {
            if !appState.isInitialized {
                OnboardingView()
            } else if !appState.isUnlocked {
                UnlockView()
            } else {
                MainView()
            }
        }
        .task {
            await appState.initialize()
        }
    }
}

// MARK: - Onboarding View

struct OnboardingView: View {
    @EnvironmentObject var appState: AppState
    @State private var showingRestore = false
    @State private var mnemonic = ""
    @State private var generatedMnemonic: String?
    @State private var showingBackup = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                // Logo
                Image(systemName: "hexagon.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.orange.gradient)

                Text("BeeVerse")
                    .font(.largeTitle.bold())

                Text("Sovereign Computing")
                    .font(.headline)
                    .foregroundStyle(.secondary)

                Spacer()

                // Actions
                VStack(spacing: 16) {
                    Button {
                        Task {
                            do {
                                let words = try await appState.create()
                                generatedMnemonic = words
                                showingBackup = true
                            } catch {
                                self.error = error.localizedDescription
                            }
                        }
                    } label: {
                        Label("Create New Identity", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        showingRestore = true
                    } label: {
                        Label("Restore from Backup", systemImage: "arrow.clockwise.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding(.horizontal, 32)

                Spacer()
            }
            .padding()
            .sheet(isPresented: $showingRestore) {
                RestoreView(mnemonic: $mnemonic) {
                    Task {
                        do {
                            try await appState.restore(mnemonic: mnemonic)
                            showingRestore = false
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
            .sheet(isPresented: $showingBackup) {
                BackupView(mnemonic: generatedMnemonic ?? "")
            }
            .alert("Error", isPresented: .constant(error != nil)) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }
}

// MARK: - Backup View

struct BackupView: View {
    let mnemonic: String
    @Environment(\.dismiss) var dismiss

    var words: [String] {
        mnemonic.split(separator: " ").map(String.init)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.orange)

                    Text("Backup Your Seed Phrase")
                        .font(.title2.bold())

                    Text("Write down these words in order. This is the ONLY way to recover your identity.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    // Words grid
                    LazyVGrid(columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ], spacing: 12) {
                        ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                            HStack {
                                Text("\(index + 1).")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)
                                Text(word)
                                    .fontWeight(.medium)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding()

                    Button("I've Saved My Backup") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
            }
            .navigationTitle("Backup")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Restore View

struct RestoreView: View {
    @Binding var mnemonic: String
    let onRestore: () -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("Enter your 12 or 24 word seed phrase")
                    .font(.headline)

                TextEditor(text: $mnemonic)
                    .frame(height: 150)
                    .padding(8)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                Button("Restore Identity") {
                    onRestore()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(mnemonic.split(separator: " ").count < 12)

                Spacer()
            }
            .padding()
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Unlock View

struct UnlockView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)

            Text("BeeVerse Locked")
                .font(.title2.bold())

            Button("Unlock") {
                // TODO: Biometric or PIN unlock
                Task {
                    // For now, auto-unlock
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Main View

struct MainView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            IdentityTab()
                .tabItem {
                    Label("Identity", systemImage: "person.circle.fill")
                }
                .tag(0)

            WalletTab()
                .tabItem {
                    Label("Wallet", systemImage: "bitcoinsign.circle.fill")
                }
                .tag(1)

            VaultTab()
                .tabItem {
                    Label("Vault", systemImage: "lock.shield.fill")
                }
                .tag(2)

            SettingsTab()
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
                .tag(3)
        }
    }
}

// MARK: - Identity Tab

struct IdentityTab: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                Section("Nostr") {
                    LabeledContent("npub") {
                        Text(appState.npub.prefix(20) + "...")
                            .font(.caption.monospaced())
                    }
                }

                Section("Mobi") {
                    LabeledContent("ID") {
                        Text(appState.mobi)
                            .font(.title3.monospaced().bold())
                    }
                }

                Section("Actions") {
                    Button {
                        UIPasteboard.general.string = appState.npub
                    } label: {
                        Label("Copy npub", systemImage: "doc.on.doc")
                    }

                    Button {
                        UIPasteboard.general.string = appState.mobi
                    } label: {
                        Label("Copy Mobi", systemImage: "doc.on.doc")
                    }
                }
            }
            .navigationTitle("Identity")
        }
    }
}

// MARK: - Wallet Tab

struct WalletTab: View {
    @EnvironmentObject var appState: AppState
    @State private var balance: Int64 = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .center, spacing: 8) {
                        Text("\(balance)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                        Text("sats")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                }

                Section("Actions") {
                    NavigationLink {
                        Text("Send")
                    } label: {
                        Label("Send", systemImage: "arrow.up.circle.fill")
                    }

                    NavigationLink {
                        Text("Receive")
                    } label: {
                        Label("Receive", systemImage: "arrow.down.circle.fill")
                    }
                }
            }
            .navigationTitle("Wallet")
            .task {
                if let scroll = try? await appState.read("/wallet/balance") {
                    balance = scroll.data["confirmed"]?.intValue ?? 0
                }
            }
        }
    }
}

// MARK: - Vault Tab

struct VaultTab: View {
    @EnvironmentObject var appState: AppState
    @State private var notes: [String] = []

    var body: some View {
        NavigationStack {
            List {
                Section("Encrypted Notes") {
                    if notes.isEmpty {
                        Text("No notes yet")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(notes, id: \.self) { note in
                            Text(note)
                        }
                    }
                }

                Section {
                    Button {
                        // Add note
                    } label: {
                        Label("Add Note", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("Vault")
        }
    }
}

// MARK: - Settings Tab

struct SettingsTab: View {
    @EnvironmentObject var appState: AppState
    @State private var showingWipeConfirm = false

    var body: some View {
        NavigationStack {
            List {
                Section("About") {
                    LabeledContent("Version", value: beeVerseVersion)
                    LabeledContent("Nine S Core", value: nineSVersion)
                }

                Section("Security") {
                    Button {
                        Task { await appState.lock() }
                    } label: {
                        Label("Lock Wallet", systemImage: "lock.fill")
                    }

                    Button(role: .destructive) {
                        showingWipeConfirm = true
                    } label: {
                        Label("Wipe All Data", systemImage: "trash.fill")
                    }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Wipe All Data?", isPresented: $showingWipeConfirm, titleVisibility: .visible) {
                Button("Wipe Everything", role: .destructive) {
                    try? appState.wipe()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete all data and cannot be undone. Make sure you have your seed phrase backed up.")
            }
        }
    }
}

// MARK: - Settings View (macOS)

#if os(macOS)
struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        TabView {
            Form {
                LabeledContent("Version", value: beeVerseVersion)
                LabeledContent("Nine S Core", value: nineSVersion)
            }
            .tabItem {
                Label("General", systemImage: "gear")
            }
        }
        .frame(width: 400, height: 200)
    }
}
#endif

// MARK: - UIPasteboard Compatibility

#if os(macOS)
import AppKit

enum UIPasteboard {
    static var general: UIPasteboard { UIPasteboard() }

    var string: String? {
        get { NSPasteboard.general.string(forType: .string) }
        set {
            NSPasteboard.general.clearContents()
            if let value = newValue {
                NSPasteboard.general.setString(value, forType: .string)
            }
        }
    }
}
#else
import UIKit
#endif
