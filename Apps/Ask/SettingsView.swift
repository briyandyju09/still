import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var openAIKey = SecretStore.get(ChatStore.openAIKeyName) ?? ""
    @State private var openAIStatus: String?
    @State private var models: [String] = []
    @State private var loadingModels = false
    @State private var modelError: String?
    @State private var customModel = ""
    @State private var showAllModels = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    providerSection
                    keySection
                    modelSection
                    promptSection
                    temperatureSection
                    Text("Ask · chats are stored only on this iPhone.")
                        .font(Typo.regular(12))
                        .foregroundColor(Ink.tertiary)
                        .frame(maxWidth: .infinity)
                }
                .padding(Metric.gutter)
            }
            .pageBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(Typo.bold(16))
                }
            }
        }
        .task(id: store.settings.provider) { await loadModels() }
    }

    // MARK: - Sections

    private var providerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Provider")
            Picker("Provider", selection: $store.settings.provider) {
                ForEach(Provider.allCases) { p in
                    Text(p.title).tag(p)
                }
            }
            .pickerStyle(.segmented)
            Text(store.settings.provider == .hackClub
                 ? "Free for teens through Hack Club AI. Includes OpenAI, Claude and Gemini models."
                 : "Uses your own OpenAI API key, billed to your OpenAI account.")
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
        }
    }

    @ViewBuilder
    private var keySection: some View {
        if store.settings.provider == .hackClub {
            AIKeySection()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("OpenAI API key")
                FieldBox {
                    SecureField("sk-…", text: $openAIKey)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                PillButton(title: "Save key") {
                    SecretStore.set(openAIKey, for: ChatStore.openAIKeyName)
                    openAIStatus = openAIKey.isEmpty ? "Key removed." : "Saved."
                    Task { await loadModels() }
                }
                if let openAIStatus {
                    Text(openAIStatus).font(Typo.medium(13)).foregroundColor(Ink.secondary)
                }
            }
        }
    }

    private var visibleModels: [String] {
        var list = models.isEmpty ? ModelCatalog.defaults(for: store.settings.provider) : models
        if !list.contains(store.settings.model) { list.insert(store.settings.model, at: 0) }
        return showAllModels ? list : Array(list.prefix(8))
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Model")
                if loadingModels { ProgressView().scaleEffect(0.8) }
            }
            VStack(spacing: 0) {
                ForEach(Array(visibleModels.enumerated()), id: \.element) { i, id in
                    Button {
                        store.settings.setModel(id)
                        Haptics.tap()
                    } label: {
                        HStack {
                            Text(id)
                                .font(Typo.mono(14))
                                .foregroundColor(Ink.primary)
                                .lineLimit(1)
                            Spacer()
                            if id == store.settings.model {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(Ink.primary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < visibleModels.count - 1 {
                        Rectangle().fill(Ink.hairline).frame(height: 1).padding(.leading, 14)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))

            if models.count > 8 {
                Button(showAllModels ? "Show fewer" : "Show all \(models.count) models") {
                    showAllModels.toggle()
                }
                .font(Typo.semibold(14))
                .foregroundColor(Ink.primary)
            }
            if let modelError {
                Text(modelError).font(Typo.regular(13)).foregroundColor(Ink.secondary)
            }
            HStack(spacing: 10) {
                FieldBox {
                    TextField("Custom model id", text: $customModel)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .font(Typo.mono(14))
                }
                Button("Use") {
                    let id = customModel.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !id.isEmpty else { return }
                    store.settings.setModel(id)
                    customModel = ""
                    Haptics.success()
                }
                .font(Typo.bold(15))
                .foregroundColor(Ink.primary)
            }
        }
    }

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Default system prompt")
            TextEditor(text: $store.settings.systemPrompt)
                .font(Typo.regular(15))
                .foregroundColor(Ink.primary)
                .padding(10)
                .frame(minHeight: 120)
                .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))
            Button("Reset") { store.settings.systemPrompt = AskSettings.defaultPrompt }
                .font(Typo.semibold(14))
                .foregroundColor(Ink.primary)
            Text("Each chat can override this from its ••• menu.")
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
        }
    }

    private var temperatureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Temperature")
            Toggle(isOn: $store.settings.useTemperature) {
                Text("Custom temperature")
                    .font(Typo.medium(15))
                    .foregroundColor(Ink.primary)
            }
            .tint(Ink.primary)
            if store.settings.useTemperature {
                HStack(spacing: 12) {
                    Slider(value: $store.settings.temperature, in: 0...1.5, step: 0.1)
                        .tint(Ink.primary)
                    Text(String(format: "%.1f", store.settings.temperature))
                        .font(Typo.mono(14, .semibold))
                        .foregroundColor(Ink.primary)
                        .frame(width: 36)
                }
                Text("Lower is focused, higher is creative. Reasoning models ignore it.")
                    .font(Typo.regular(13))
                    .foregroundColor(Ink.secondary)
            }
        }
        .tile()
    }

    // MARK: - Models

    private func loadModels() async {
        modelError = nil
        let provider = store.settings.provider
        guard let client = store.modelListClient() else {
            models = []
            return
        }
        loadingModels = true
        defer { loadingModels = false }
        do {
            let all = try await client.models()
            guard provider == store.settings.provider else { return }
            models = ModelCatalog.filter(all.map(\.id), for: provider)
        } catch {
            guard provider == store.settings.provider else { return }
            models = []
            modelError = "Couldn't load the model list: \(error.localizedDescription)"
        }
    }
}
