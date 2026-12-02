import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.headline)
                Spacer()
                Button("Done") { state.showSettings = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)

            Divider()

            Form {
                Section("General") {
                    Toggle("Auto-copy translation", isOn: $state.autoCopyTranslation)
                    Picker("Default From", selection: $state.sourceLanguage) {
                        ForEach(TextLanguage.allCases) { lang in
                            Text(lang.name).tag(lang)
                        }
                    }
                    Picker("Default To", selection: $state.targetLanguage) {
                        ForEach(TextLanguage.allCases) { lang in
                            Text(lang.name).tag(lang)
                        }
                    }
                }

                Section("Ozek (optional)") {
                    HStack {
                        Circle()
                            .fill(state.ozekAvailable ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(state.ozekAvailable ? "Available" : "Not available")
                            .font(.body.weight(.medium))
                        Spacer()
                        if state.isProbingOzek {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Check") { state.refreshOzekAvailability() }
                        }
                    }
                    Text(state.ozekStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("Base URL", text: $state.ozekBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { state.refreshOzekAvailability() }

                    if state.ozekModels.isEmpty {
                        Text(state.ozekAvailable
                             ? "No model presets/profiles reported yet."
                             : "Start ozek-server to load the model list.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Model", selection: $state.ozekModelID) {
                            ForEach(state.ozekModels) { model in
                                Text(model.label).tag(model.selectionID)
                            }
                        }
                        if let selected = state.selectedOzekModel {
                            Text(selected.kind == .preset ? "Preset · \(selected.key)" : "Profile · \(selected.key)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            if let path = selected.model, !path.isEmpty {
                                Text(path)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                            }
                        }
                    }

                    Text("Model list is loaded from Ozek `/v1/presets` (with a model) and `/v1/profiles`. Apple Translate remains the default.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .padding(.bottom, 8)
        }
        .frame(width: 420, height: 520)
        .onAppear { state.refreshOzekAvailability() }
    }
}

struct AboutSheet: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 14) {
            Text("訳")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Brand.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(spacing: 4) {
                Text(Brand.name)
                    .font(.title2.weight(.semibold))
                Text(Brand.reading)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(Brand.versionLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Local-first macOS menubar utility.\nSelect a screen region → OCR → translate on-device.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            Text("Apple Translation by default. Optional Ozek / llm-jp compare when a local server is running.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 8)

            Link("github.com/jaganov/yaku", destination: URL(string: "https://github.com/jaganov/yaku")!)
                .font(.caption)

            Text("Apache License 2.0")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button("Close") { state.showAbout = false }
                .keyboardShortcut(.defaultAction)
                .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 360)
    }
}
