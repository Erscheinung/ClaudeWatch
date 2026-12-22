import SwiftUI
import Security

@main
struct ClaudeWatchPhoneApp: App {
    @StateObject private var setup = PhoneSetupModel()
    @StateObject private var connection = CompanionConnection()

    var body: some Scene {
        WindowGroup {
            PhoneSetupView()
                .environmentObject(setup)
                .environmentObject(connection)
        }
    }
}

@MainActor
final class PhoneSetupModel: ObservableObject {
    @Published var apiKey = PhoneKeychain.read() {
        didSet {
            guard apiKey != oldValue else { return }
            cancelVerification()
            models = []
            selectedModel = nil
            verifiedKey = nil
            message = "Verify this key to fetch available Gemini models."
        }
    }
    @Published private(set) var models: [AIModel] = []
    @Published var selectedModel: AIModel?
    @Published private(set) var isVerifying = false
    @Published private(set) var message = "Your Gemini key is stored in Keychain on each device."
    private var verifiedKey: String?
    private var verification: Task<Void, Never>?
    private var requestID: UUID?

    var payload: CompanionSetup? {
        guard let verifiedKey, verifiedKey == apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
              let selectedModel else { return nil }
        return CompanionSetup(version: 1, apiKey: verifiedKey, selectedModel: selectedModel, models: models)
    }

    var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isVerified: Bool {
        guard let verifiedKey else { return false }
        return verifiedKey == apiKey.trimmingCharacters(in: .whitespacesAndNewlines) && !models.isEmpty
    }

    func verify() {
        cancelVerification()
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= 1024 else {
            message = "Paste a Gemini API key first."
            return
        }
        let id = UUID()
        requestID = id
        isVerifying = true
        verifiedKey = nil
        models = []
        selectedModel = nil
        message = "Checking your key with Google…"
        verification = Task { [weak self] in
            do {
                let models = try await GeminiModelCatalog.fetch(apiKey: key)
                try Task.checkCancellation()
                guard let self, self.requestID == id else { return }
                guard PhoneKeychain.save(key) else {
                    self.message = "The key was verified, but iPhone Keychain could not save it. Try again."
                    self.isVerifying = false
                    self.requestID = nil
                    self.verification = nil
                    return
                }
                self.models = models
                self.selectedModel = models.first { $0.rawValue == AIModel.geminiFlashLite.rawValue }
                    ?? models.first { $0.rawValue.contains("flash-lite") } ?? models.first
                self.verifiedKey = key
                self.message = "Key verified. Google returned \(models.count) compatible models. Model access and quota can still vary."
            } catch {
                guard let self, self.requestID == id, !Task.isCancelled else { return }
                self.message = (error as? GeminiModelCatalog.CatalogError)?.errorDescription
                    ?? "Could not fetch models. Check your connection and try again."
            }
            guard let self, self.requestID == id else { return }
            self.isVerifying = false
            self.requestID = nil
            self.verification = nil
        }
    }

    func cancelVerification() {
        requestID = nil
        verification?.cancel()
        verification = nil
        if isVerifying { message = "Verification cancelled. Tap Verify key to try again." }
        isVerifying = false
    }

    func removeLocalKey() {
        guard PhoneKeychain.remove() else {
            message = "Could not remove the iPhone copy. Try again."
            return
        }
        apiKey = ""
        message = "iPhone copy removed. The key on your watch is unchanged."
    }
}

private struct PhoneSetupView: View {
    @EnvironmentObject private var setup: PhoneSetupModel
    @EnvironmentObject private var connection: CompanionConnection
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var keyFieldFocused: Bool

    private var connectionStatusIcon: String {
        let status = connection.status.lowercased()
        if status.contains("saved") || status.contains("connected and ready") {
            return "checkmark.circle.fill"
        }
        if status.contains("checking") || status.contains("sending") {
            return "arrow.triangle.2.circlepath"
        }
        return "applewatch"
    }

    private var connectionStatusColor: Color {
        let status = connection.status.lowercased()
        if status.contains("saved") || status.contains("connected and ready") {
            return .indigo
        }
        if status.contains("could not") || status.contains("did not") || status.contains("unavailable") {
            return .orange
        }
        return .secondary
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    heroCard
                    keyCard
                    modelCard
                    watchCard
                    privacyCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 30)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("ClaudeWatch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { keyFieldFocused = false }
                }
            }
        }
        .tint(.indigo)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                keyFieldFocused = false
                setup.cancelVerification()
            }
        }
        .onDisappear {
            keyFieldFocused = false
            setup.cancelVerification()
        }
    }

    private var heroCard: some View {
        PhoneCard {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 12) {
                    HStack(spacing: 8) {
                        deviceIcon("applewatch")
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        deviceIcon("iphone")
                    }
                    Spacer(minLength: 8)
                    Text("COMPANION SETUP")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Pair your watch with ClaudeWatch")
                        .font(.title3.weight(.bold))
                    Text("Verify a Gemini key, choose a model, and send the setup securely to your watch.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SetupProgressView(
                    steps: [
                        .init(title: "Key", isComplete: setup.hasKey),
                        .init(title: "Model", isComplete: setup.isVerified),
                        .init(title: "Watch", isComplete: setup.selectedModel != nil)
                    ]
                )
            }
        }
    }

    private var keyCard: some View {
        PhoneCard {
            VStack(alignment: .leading, spacing: 16) {
                CardHeading(step: "1", title: "Gemini API key", systemImage: "key.fill")

                HStack(spacing: 8) {
                    SecureField("Paste your API key", text: $setup.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                        .submitLabel(.done)
                        .focused($keyFieldFocused)
                        .privacySensitive()
                        .disabled(connection.isSending)
                        .onSubmit { keyFieldFocused = false }

                    if setup.hasKey {
                        Button {
                            setup.apiKey = ""
                            keyFieldFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Clear API key")
                        .disabled(connection.isSending)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(.tertiarySystemGroupedBackground))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                }

                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Stored securely in iPhone Keychain")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                        Label("Get a key", systemImage: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                    }
                }

                if setup.isVerifying {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Verifying with Google…")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button("Cancel") { setup.cancelVerification() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(minHeight: 44)
                    }
                } else {
                    Button {
                        keyFieldFocused = false
                        setup.verify()
                    } label: {
                        Label("Verify key", systemImage: "checkmark.shield")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!setup.hasKey || connection.isSending)
                }

                SetupMessageCallout(message: setup.message, isVerified: setup.isVerified, isBusy: setup.isVerifying)
            }
        }
    }

    private var modelCard: some View {
        let isUnlocked = setup.isVerified && !setup.models.isEmpty

        return PhoneCard {
            VStack(alignment: .leading, spacing: 16) {
                CardHeading(step: "2", title: "Choose a model", systemImage: "sparkles")

                if isUnlocked {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Model", selection: $setup.selectedModel) {
                            ForEach(setup.models) { model in
                                Text(model.displayName).tag(Optional(model))
                            }
                        }
                        .pickerStyle(.menu)
                        .disabled(connection.isSending)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(Color(.tertiarySystemGroupedBackground))
                        )

                        if let model = setup.selectedModel {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "number")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                                Text(model.rawValue)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(.tertiarySystemGroupedBackground))
                            )
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "lock.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color(.tertiarySystemGroupedBackground)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Model selection is locked")
                                .font(.subheadline.weight(.semibold))
                            Text("Verify your Gemini key above to load compatible models from Google.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private var watchCard: some View {
        PhoneCard {
            VStack(alignment: .leading, spacing: 16) {
                CardHeading(step: "3", title: "Send to Watch", systemImage: "applewatch.radiowaves.left.and.right")

                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: connectionStatusIcon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(connectionStatusColor)
                        .frame(width: 30)
                    Text(connection.status)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        connection.checkConnection()
                    } label: {
                        Label("Check Connection", systemImage: "arrow.clockwise")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 44)
                    .disabled(connection.isSending)
                }

                Button {
                    keyFieldFocused = false
                    if let payload = setup.payload { connection.send(payload) }
                } label: {
                    HStack(spacing: 10) {
                        if connection.isSending {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        } else {
                            Image(systemName: "applewatch.radiowaves.left.and.right")
                        }
                        Text(connection.isSending ? "Sending…" : "Send to Watch")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: 44)
                .disabled(setup.payload == nil || connection.isSending)

                Label("Keep ClaudeWatch open on your watch while setup finishes. Your key is saved only after the watch confirms the transfer.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var privacyCard: some View {
        PhoneCard {
            VStack(alignment: .leading, spacing: 14) {
                CardHeading(title: "Privacy & local storage", systemImage: "lock.shield.fill")
                Text("Your key is sent directly to Google for verification and directly to your paired watch through Apple WatchConnectivity. ClaudeWatch stores it in Keychain on each device and does not use a server.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Button("Remove iPhone Copy", role: .destructive) {
                        keyFieldFocused = false
                        setup.removeLocalKey()
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44, alignment: .leading)
                    .disabled(connection.isSending || !setup.hasKey)
                    Text("Only removes the iPhone copy; your watch key stays intact.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func deviceIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.indigo)
            .frame(width: 38, height: 38)
            .background(Circle().fill(Color.indigo.opacity(0.11)))
            .accessibilityHidden(true)
    }
}

private struct PhoneCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            }
    }
}

private struct CardHeading: View {
    var step: String?
    let title: String
    let systemImage: String

    init(step: String? = nil, title: String, systemImage: String) {
        self.step = step
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.indigo)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.indigo.opacity(0.11)))
            VStack(alignment: .leading, spacing: 1) {
                if let step {
                    Text("STEP \(step)")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.headline)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SetupProgressView: View {
    struct Step {
        let title: String
        let isComplete: Bool
    }

    let steps: [Step]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 7) {
                    if step.isComplete {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.indigo)
                    } else {
                        Text("\(index + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .overlay {
                                Circle()
                                    .stroke(Color.secondary.opacity(0.55), lineWidth: 1.2)
                            }
                    }
                    Text(step.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(step.isComplete ? .primary : .secondary)
                }
                .accessibilityLabel("Step \(index + 1), \(step.title), \(step.isComplete ? "complete" : "not complete")")
                if index < steps.count - 1 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(height: 1)
                        .padding(.horizontal, 8)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

private struct SetupMessageCallout: View {
    let message: String
    let isVerified: Bool
    let isBusy: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: isBusy ? "arrow.triangle.2.circlepath" : isVerified ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.indigo)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.indigo.opacity(0.09))
        )
    }
}

private enum PhoneKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.claudewatch.companion.credentials",
         kSecAttrAccount as String: "google"]
    }
    static func read() -> String {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ key: String) -> Bool {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func remove() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
