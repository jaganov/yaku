import SwiftUI
import Translation

struct ResultPanel: View {
    @ObservedObject var state: AppState
    var onClose: () -> Void
    var onCapture: () -> Void
    @FocusState private var sourceFocused: Bool

    private let accent = Brand.accent
    private let ok = Color(red: 0.18, green: 0.58, blue: 0.36)

    var body: some View {
        VStack(spacing: 0) {
            header
            languageRow
            banner
            Divider().opacity(0.4)
            content
            Divider().opacity(0.4)
            footer
            if state.showHistory {
                Divider().opacity(0.4)
                historyList
            }
        }
        .frame(minWidth: 560, idealWidth: 600, minHeight: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .translationTask(state.translationConfiguration) { session in
            let nonce = state.translationNonce
            let text = state.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                await MainActor.run {
                    if state.translationNonce == nonce, state.phase == .translating {
                        state.phase = .idle
                    }
                }
                return
            }
            do {
                try await session.prepareTranslation()
                let response = try await session.translate(text)
                await MainActor.run {
                    guard state.translationNonce == nonce else { return }
                    state.applyTranslation(response.targetText)
                }
            } catch {
                await MainActor.run {
                    guard state.translationNonce == nonce else { return }
                    state.applyTranslationFailure(error.localizedDescription)
                }
            }
        }
        .onChange(of: state.targetLanguage) { _, _ in
            retranslateIfNeeded()
        }
        .onChange(of: state.sourceLanguage) { _, _ in
            retranslateIfNeeded()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("訳")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(Brand.name)
                    .font(.headline)
                Text(Brand.reading)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var languageRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("From")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("From", selection: $state.sourceLanguage) {
                    ForEach(SourceChoice.allCases) { choice in
                        Text(choice.short).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 248)
                .help("Auto detects the source. Pick a language when the guess is wrong.")

                Spacer(minLength: 8)

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)

                Text("To")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("To", selection: $state.targetLanguage) {
                    ForEach(TextLanguage.allCases) { lang in
                        Text(lang.short).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 156)
                .help("Language you want the translation in")
            }

            if state.sourceLanguage == .auto, let detected = state.detectedLanguage {
                Text("Detected \(detected.name). Change From if this is wrong.")
                    .font(.caption2)
                    .foregroundStyle(accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var banner: some View {
        HStack(spacing: 10) {
            Image(systemName: bannerSymbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(bannerColor)
                .symbolEffect(.pulse, options: .repeating, isActive: isWorking)
            Text(state.statusMessage)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 8)
            if isWorking {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bannerColor.opacity(state.phase == .idle ? 0.06 : 0.14))
        .animation(.smooth(duration: 0.25), value: state.phase)
        .animation(.smooth(duration: 0.25), value: state.statusMessage)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsPipeline {
                pipeline
            }
            if let image = state.previewImage {
                previewCard(image)
            }
            sourceBlock
            translationBlock
        }
        .padding(16)
    }

    private var showsPipeline: Bool {
        state.previewImage != nil || state.phase == .reading || state.phase == .translating
    }

    private var pipeline: some View {
        HStack(spacing: 0) {
            pipelineStep("Shot", "viewfinder", mark: shotMark)
            pipelineLink(filled: shotMark == .done)
            pipelineStep("Read", "text.viewfinder", mark: readMark)
            pipelineLink(filled: readMark == .done)
            pipelineStep("Translate", "character.bubble", mark: translateMark)
        }
        .padding(.horizontal, 4)
    }

    private func pipelineStep(_ title: String, _ symbol: String, mark: StepMark) -> some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(stepColor(mark).opacity(mark == .waiting ? 0.08 : 0.16))
                    .frame(width: 22, height: 22)
                Image(systemName: mark == .done ? "checkmark" : symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(stepColor(mark))
                    .symbolEffect(.pulse, options: .repeating, isActive: mark == .active)
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(mark == .waiting ? Color.secondary : Color.primary)
        }
    }

    private func pipelineLink(filled: Bool) -> some View {
        Rectangle()
            .fill(filled ? ok.opacity(0.7) : Color.primary.opacity(0.12))
            .frame(width: 28, height: 2)
            .padding(.horizontal, 8)
    }

    private func previewCard(_ image: NSImage) -> some View {
        ZStack {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 140)

            if state.phase == .reading {
                ScanLine()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 72, maxHeight: 150)
        .background(Color.black.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            Text(state.phase == .reading ? "Reading this screenshot…" : "Screenshot")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(state.phase == .reading ? accent.opacity(0.8) : Color.primary.opacity(0.08), lineWidth: state.phase == .reading ? 2 : 1)
        )
        .id(state.previewToken)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private var sourceBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.panelMode == .type ? "Your text" : "Recognized text")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { state.clearAll() }
                    .buttonStyle(.borderless)
                    .disabled(state.sourceText.isEmpty && state.translatedText.isEmpty && state.previewImage == nil)
                Button("Copy") { copy(state.sourceText) }
                    .buttonStyle(.borderless)
                    .disabled(state.sourceText.isEmpty)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $state.sourceText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .focused($sourceFocused)
                    .onChange(of: state.focusSourceEditor) { _, shouldFocus in
                        if shouldFocus {
                            sourceFocused = true
                            state.focusSourceEditor = false
                        }
                    }

                if state.sourceText.isEmpty {
                    Text(state.panelMode == .type
                           ? "Type or paste text here…"
                           : "Recognized text will show up here…")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 18)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .frame(minHeight: 108)
        }
    }

    private var translationBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Translation · \(state.targetLanguage.name)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { copy(state.translatedText) }
                    .buttonStyle(.borderless)
                    .disabled(state.translatedText.isEmpty)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }

            ZStack(alignment: .topLeading) {
                ScrollView {
                    Text(state.translatedText.isEmpty ? " " : state.translatedText)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                        .opacity(state.phase == .translating ? 0.35 : 1)
                }

                if state.phase == .translating {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Translating into \(state.targetLanguage.name)…")
                                .font(.callout.weight(.medium))
                        }
                        ShimmerLines()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(state.translatedText.isEmpty ? Color.clear : Color(nsColor: .windowBackgroundColor).opacity(0.35))
                }
            }
            .frame(minHeight: 108)
            .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(state.phase == .translating ? 0.7 : 0.18), lineWidth: state.phase == .translating ? 2 : 1)
            )
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                state.showHistory.toggle()
            } label: {
                Label("History", systemImage: "clock")
            }
            .buttonStyle(.borderless)
            .disabled(state.history.isEmpty)

            Toggle("Auto-copy", isOn: $state.autoCopyTranslation)
                .toggleStyle(.checkbox)
                .font(.caption)

            Spacer()

            Button("Capture") {
                onCapture()
            }
            .keyboardShortcut("n", modifiers: .command)

            Button(state.panelMode == .type ? "Translate" : "Re-translate") {
                state.requestTranslation()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .buttonStyle(.borderedProminent)
            .disabled(state.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.phase == .translating)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(state.history) { item in
                        Button {
                            state.restoreHistory(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.source)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                Text(item.translation)
                                    .lineLimit(1)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .frame(maxHeight: 140)
        }
        .background(Color.primary.opacity(0.02))
    }

    private var isWorking: Bool {
        state.phase == .reading || state.phase == .translating || state.phase == .selecting
    }

    private var bannerSymbol: String {
        switch state.phase {
        case .idle: return "sparkles"
        case .selecting: return "selection.pin.in.out"
        case .reading: return "text.viewfinder"
        case .translating: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var bannerColor: Color {
        switch state.phase {
        case .idle: return .secondary
        case .selecting: return .blue
        case .reading: return .orange
        case .translating: return accent
        case .done: return ok
        case .failed: return .red
        }
    }

    private enum StepMark {
        case waiting, active, done
    }

    private var shotMark: StepMark {
        switch state.phase {
        case .reading, .translating, .done, .failed:
            return state.previewImage == nil ? .waiting : .done
        default:
            return .waiting
        }
    }

    private var readMark: StepMark {
        switch state.phase {
        case .reading: return .active
        case .translating, .done: return .done
        case .failed: return state.sourceText.isEmpty ? .active : .done
        default: return .waiting
        }
    }

    private var translateMark: StepMark {
        switch state.phase {
        case .translating: return .active
        case .done: return state.translatedText.isEmpty ? .waiting : .done
        default: return .waiting
        }
    }

    private func stepColor(_ mark: StepMark) -> Color {
        switch mark {
        case .waiting: return .secondary
        case .active: return accent
        case .done: return ok
        }
    }

    private func retranslateIfNeeded() {
        guard !state.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        state.requestTranslation()
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.noteCopied()
    }
}

private struct ScanLine: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let cycle = 1.5
            let progress = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: cycle) / cycle
            GeometryReader { geo in
                LinearGradient(
                    colors: [.clear, Color.white.opacity(0.9), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 40)
                .offset(y: (geo.size.height + 40) * progress - 40)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ShimmerLines: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let progress = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.2) / 1.2
            VStack(alignment: .leading, spacing: 8) {
                ForEach([1.0, 0.84, 0.58], id: \.self) { width in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(maxWidth: .infinity)
                        .frame(height: 10)
                        .scaleEffect(x: width, anchor: .leading)
                        .overlay {
                            GeometryReader { geo in
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(0.7), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: geo.size.width * 0.45)
                                .offset(x: geo.size.width * (progress * 1.4 - 0.3))
                            }
                            .mask(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .scaleEffect(x: width, anchor: .leading)
                            )
                        }
                }
            }
        }
    }
}
