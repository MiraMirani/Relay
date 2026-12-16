import AVFoundation
import SwiftUI

private let appTitle = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Relay"

struct WindowHook: NSViewRepresentable {
  var pin: Bool
  var opacity: Double
  func makeNSView(context: Context) -> NSView { NSView() }
  func updateNSView(_ view: NSView, context: Context) {
    DispatchQueue.main.async {
      if let w = view.window, w.frameAutosaveName.isEmpty { w.setFrameAutosaveName("RelayLive3") }
      view.window?.level = pin ? .floating : .normal
      view.window?.alphaValue = opacity
      view.window?.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    }
  }
}
@main struct Relay: App {
  @StateObject private var session = Session()
  init() {
    if CommandLine.arguments.contains("--test-ui") {
      testDisplay()
      exit(0)
    }
    if CommandLine.arguments.contains("--test") {
      tests()
      exit(0)
    }
    _ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
      object: nil, queue: nil) { _ in Recognizer.shutdown() }
    NSApplication.shared.setActivationPolicy(.regular)
  }
  var body: some Scene {
    Window(appTitle, id: "main") { Dashboard(s: session).onAppear { NSApp.activate(ignoringOtherApps: true) } }
      .windowStyle(.hiddenTitleBar)
      .windowToolbarStyle(.unifiedCompact(showsTitle: false))
      .defaultSize(width: 475, height: 740)
      .commands {
        CommandGroup(replacing: .appSettings) {
          Button("Settings…") { session.preferencesOpen = true }.keyboardShortcut(",")
        }
        CommandMenu("Assistant") {
          Button("Type Question") { session.typing = true }.keyboardShortcut("k")
            .disabled(session.previewing || session.preferencesOpen)
          Button("Shorter Answer") { session.generate(shorter: true) }
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            .disabled(!session.canGenerate)
          Divider()
          Button(session.floating ? "Show Answer In-App" : "Float Answer") { session.floating.toggle() }
            .keyboardShortcut("f", modifiers: [.command, .shift])
          Button(session.dismissed ? "Show Answer" : "Hide Answer") { session.dismissed.toggle() }
            .keyboardShortcut("h", modifiers: [.command, .shift]).disabled(session.pinned == nil)
          Divider()
          Button("Increase Text Size") { session.size = min(30, session.size + 1) }.keyboardShortcut("+")
          Button("Decrease Text Size") { session.size = max(13, session.size - 1) }.keyboardShortcut("-")
          Divider()
          Button("Clear Transcript") { session.clear() }.disabled(session.running)
        }
      }
  }
}
struct Dashboard: View {
  @ObservedObject var s: Session
  let accent = Color(red: 0.29, green: 0.86, blue: 0.74)
  @StateObject private var overlay = AnswerWindow()
  @FocusState private var editing: Bool
  @AppStorage("floatingFont") var floatingFont = 23.0
  @AppStorage("answerFont") var answerFont = 19.0
  @AppStorage("overlayBackground") var overlayBackground = 0.90
  private var locked: Bool { s.running || !s.tasks.isEmpty }
  var body: some View {
    VStack(spacing: 0) {
      Divider()
      if s.options.coaching && !s.floating && !s.dismissed && s.pinned != nil {
        VSplitView {
          transcript.frame(minHeight: 130)
          VStack(spacing: 0) {
            actions
            AnswerContent(s: s, floating: false)
          }.frame(minHeight: 135, idealHeight: 280)
        }
      } else {
        transcript
        if s.options.coaching && !s.previewing { actions }
      }
      if s.typing {
        TextField("Type or paste a question", text: $s.manual)
          .focused($editing).onAppear { editing = true }
          .onSubmit { if s.consent { send(); s.typing = false } else { s.preferencesOpen = true } }
          .padding(12)
      }
    }
    .frame(minWidth: 350, minHeight: 400)
    .background(Color(red: 0.065, green: 0.08, blue: 0.105))
    .background(WindowHook(pin: s.pin, opacity: s.opacity))
    .toolbar {
      ToolbarItem(placement: .principal) {
        HStack(spacing: 6) {
          Circle().fill(s.running ? accent : Color.secondary).frame(width: 8, height: 8)
          Text(s.previewing ? "Preview" : s.running ? "Listening" : "Relay").help(s.status)
        }
      }
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          if s.previewing { s.clear() }
          else if s.running { s.stop() }
          else if !s.consent { s.pane = 0; s.preferencesOpen = true }
          else { Task { await s.start() } }
        } label: {
          Image(systemName: s.previewing ? "xmark" : s.running ? "stop.fill" : "play.fill")
        }.help(s.previewing ? "Exit preview" : s.running ? "Stop" : "Start").keyboardShortcut("l")
          .disabled(s.installing && !s.running)
        Button { s.pane = 0; s.preferencesOpen = true } label: { Image(systemName: "gearshape") }
          .help("Settings")
      }
    }
    .sheet(isPresented: $s.preferencesOpen, onDismiss: { s.key = ""; s.applyCaptureSettings() }) { preferences }
    .preferredColorScheme(.dark).tint(accent)
    .overlay(alignment: .top) {
      if !s.notice.isEmpty {
        Text(s.notice).font(.callout).padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
          .padding(8).allowsHitTesting(false)
      }
    }
    .task(id: s.status) {
      s.notice = s.status == "Ready" || s.status.hasPrefix("Listening") ? "" : s.status
      try? await Task.sleep(for: .seconds(5))
      if !Task.isCancelled { s.notice = "" }
    }
    .onExitCommand { if s.typing { s.typing = false } else { s.dismissed = true } }
    .onChange(of: s.options) { _, new in
      if !new.coaching { s.pinned = nil }
    }
    .onChange(of: s.answerRevision) { overlay.update(s) }
    .onChange(of: s.floating) { overlay.update(s) }
    .onChange(of: s.dismissed) { overlay.update(s) }
    .onChange(of: s.preferencesOpen) { overlay.update(s) }
    .onDisappear { overlay.hide(); s.stop() }
    .onAppear { overlay.update(s) }
  }

  var actions: some View {
    HStack {
      if !s.floating && !s.dismissed && s.pinned != nil {
        Label("Suggested answer", systemImage: "sparkles").foregroundStyle(accent).font(.headline)
      }
      Button { s.generate() } label: {
        Text("Generate  ⌘↩").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
      }.buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
        .disabled(!s.canGenerate).help("Generate for the latest completed turn")
    }.padding(12)
  }

  var preferences: some View {
    VStack {
      HStack {
        Picker("Settings", selection: $s.pane) {
          Text("Live").tag(0)
          Text("Assistant").tag(4)
          Text("Candidate").tag(2)
          Text("Appearance").tag(1)
          Text("Setup").tag(3)
        }.labelsHidden().pickerStyle(.segmented)
        Button("Done") { s.preferencesOpen = false }.keyboardShortcut(.cancelAction)
      }
      if s.pane == 0 { liveSettings }
      else if s.pane == 4 { assistantSettings }
      else if s.pane == 1 {
        Form {
          Section("Main window") {
            Toggle("Always on top", isOn: $s.pin)
            Slider(value: $s.opacity, in: 0.55...1) { Text("Opacity") }
            Slider(value: $s.size, in: 13...30, step: 1) { Text("Transcript size • \(Int(s.size))") }
            Slider(value: $answerFont, in: 13...34, step: 1) { Text("In-app answer • \(Int(answerFont))") }
            Toggle("Follow conversation", isOn: $s.follow)
            Toggle("Compact", isOn: $s.compact)
            Toggle("Timestamps", isOn: $s.clocks)
          }
          Section("Floating answer") {
            Slider(value: $floatingFont, in: 14...42, step: 1) { Text("Text size • \(Int(floatingFont))") }
            Slider(value: $overlayBackground, in: 0.35...1) { Text("Background opacity") }
          }
        }.formStyle(.grouped)
      } else if s.pane == 2 { VStack { candidate }.disabled(locked) }
      else { settings.disabled(locked) }
      if s.restartPending {
        Text("Done restarts audio and cancels pending requests. Your transcript stays.").foregroundStyle(.orange)
      }
      Text(locked && (s.pane == 2 || s.pane == 3) ? "Stop listening and wait for requests to finish before editing." : s.status)
        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
    }.padding(18).frame(width: 620, height: 615)
      .onAppear {
        s.apps = Array(Set(s.apps + NSWorkspace.shared.runningApplications.filter {
          $0.activationPolicy == .regular
        }.compactMap { $0.localizedName })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
      }
  }

  var assistantSettings: some View {
    Form {
      Section("Answer controls") {
        LabeledContent("Generation") {
          Picker("Generation", selection: $s.options.mode) {
            ForEach(AssistantMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.labelsHidden().pickerStyle(.segmented).frame(width: 220)
        }
        LabeledContent("Response display") {
          Picker("Response display", selection: $s.floating) {
            Text("In-app").tag(false)
            Text("Floating").tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 220)
        }
      }
      Section("Include in each response") {
        Toggle("Suggested answer", isOn: $s.options.answer)
        Toggle("Key points", isOn: $s.options.points)
        Toggle("Persian advice", isOn: $s.options.advice)
      }
      Text("Changes apply to the next answer.").foregroundStyle(.secondary)
      Section("Shortcuts") {
        LabeledContent("Generate answer", value: "⌘↩")
        LabeledContent("Shorter answer", value: "⇧⌘↩")
        LabeledContent("Switch display", value: "⇧⌘F")
      }
    }.formStyle(.grouped)
  }

  var liveSettings: some View {
    Form {
      Section("Audio") {
        Picker("Source", selection: $s.source) {
          ForEach(["Mac audio", "Microphone"] + s.apps, id: \.self) { Text($0) }
        }
        if s.source != "Microphone" { Toggle("Include my microphone", isOn: $s.includeMic) }
        Toggle(s.aiReady && s.useAI ? "Identify speakers with Sortformer" : "Identify speakers", isOn: $s.identify)
      }
      Section("Transcript") {
        Picker("Spoken language", selection: $s.lang) {
          Text("English").tag("en")
          Text("Norwegian").tag("no")
        }
        Toggle("Fast drafts", isOn: $s.fast)
        Toggle("Persian translation", isOn: $s.options.translate)
        if s.options.translate { Toggle("Show original text", isOn: $s.showOriginal) }
      }
      Section("Permission") {
        Text(s.options.cloud ? "Speech goes to \(s.provider.rawValue)." + (s.options.coaching ? " Answers may also share the full profile for \(s.profile.name)." : "") : "Local only. No transcript is sent.")
        Toggle("I have permission (remembered)", isOn: Binding(get: { s.consent }, set: { allowed in
          if !allowed { s.stop() }
          s.consent = allowed
        }))
      }
    }.formStyle(.grouped)
  }
  var transcript: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: s.compact ? 10 : 20) {
          if s.turns.isEmpty {
            VStack(spacing: 12) {
              Image(systemName: "waveform").font(.system(size: 34)).foregroundStyle(accent)
              Text(s.running ? "Listening for speech…" : "Ready for a conversation").font(
                .title3.bold())
              Text(
                s.includeMic && s.source != "Microphone"
                  ? "Use headphones to keep the two audio sources separate."
                  : "Speech from the same speaker stays together.")
              if !s.running && s.lang == "en" {
                Button("Preview conversation") { s.sample() }.foregroundStyle(accent)
              }
              if s.identify {
                Text("Speaker labels are estimates. Select a name to edit it.").font(.callout)
              }
            }.foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity)
              .padding(.top, 50)
          }
          ForEach(s.blocks) { block in
            conversationRow(block).opacity(block.parts.last?.id == s.turns.first?.id ? 1 : 0.76)
          }
          Color.clear.frame(height: 2).id("end")
        }.padding(.horizontal, 6).padding(.vertical, 8)
      }
      .onScrollGeometryChange(for: CGFloat.self) {
        $0.contentSize.height
      } action: { _, _ in
        if s.follow { proxy.scrollTo("end", anchor: .bottom) }
      }
      .onChange(of: s.follow) { if s.follow { proxy.scrollTo("end", anchor: .bottom) } }
    }
    .alert("Rename speaker", isPresented: $s.renaming) {
      TextField("Name", text: $s.renameValue)
      Button("Cancel", role: .cancel) {}
      Button("Save") {
        let name = s.renameValue.trimmingCharacters(in: .whitespacesAndNewlines)
        s.labels[s.renameID] = name.isEmpty ? nil : name
      }
    } message: {
      Text("Updates all turns with this label in the current conversation.")
    }
    .padding(.horizontal, 10)
  }
  func conversationRow(_ block: ConversationBlock) -> some View {
    let palette: [Color] = [accent, .cyan, .orange, .purple, .pink, .yellow]
    let index = Int(block.speaker.split(separator: " ").last ?? "") ?? 1
    let color = block.speaker == "Me" ? Color.mint : palette[max(0, index - 1) % palette.count]
    let active = block.parts.contains { $0.partial || $0.busy }
    let saved = s.options.coaching ? block.parts.flatMap { [$0.savedAnswer ?? "", $0.coachingText] }.filter { !$0.isEmpty }.joined(separator: "\n") : ""
    let text = s.options.translate ? block.translation : ""
    return HStack(alignment: .top, spacing: 12) {
      RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.65)).frame(width: 3)
      VStack(alignment: .leading, spacing: s.compact ? 4 : 8) {
        HStack {
          Button(s.label(block.speaker)) { s.rename(block.speaker) }
            .buttonStyle(.plain).font(.headline).foregroundStyle(color)
          if s.clocks, let first = block.parts.first {
            Text(first.time, style: .time).font(.caption).foregroundStyle(.secondary)
          }
          if active {
            Image(systemName: "waveform").foregroundStyle(color).accessibilityLabel("Updating")
          }
          Spacer()
          Menu {
            Button("Copy transcript and answers") {
              let value = [!s.options.translate || s.showOriginal ? block.original : "", text, s.options.coaching ? block.tips : "", saved]
                .filter { !$0.isEmpty }.joined(separator: "\n")
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(value, forType: .string)
            }
            Button("Rename speaker") { s.rename(block.speaker) }
            Menu("Assign this turn") {
              ForEach(
                Array(Set(s.turns.map { $0.speaker } + ["Speaker 1", "Speaker 2", "Speaker 3"]))
                  .sorted(), id: \.self
              ) { name in
                Button(s.label(name)) { s.reassign(block, to: name) }
              }
            }
            if block.parts.count > 1 { Button("Split off last phrase") { s.splitLast(block) } }
            if !s.previewing, s.options.inline,
              let i = s.turns.firstIndex(where: { $0.id == block.parts.last?.id })
            {
              if s.options.coaching && block.speaker != "Me" {
                Button("Generate Answer") { s.answer(i, force: true) }.disabled(active || !s.consent)
              }
              Button("Retry last phrase") { s.answer(i) }.disabled(active || !s.consent)

            }
          } label: {
            Image(systemName: "ellipsis")
          }.menuStyle(.borderlessButton).fixedSize()
        }
        if s.showOriginal || !s.options.translate {
          Text(block.original).font(.system(size: s.size))
            .foregroundStyle(Color.primary).textSelection(.enabled)
            .lineSpacing(3)
        }
        if !text.isEmpty {
          Text(text).foregroundStyle(s.showOriginal ? Color.secondary : Color.primary).font(.system(size: s.size + 1)).lineSpacing(s.compact ? 3 : 7)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft).textSelection(.enabled)
        } else if s.options.translate && !s.showOriginal {
          Text(active ? "Translating…" : "Translation unavailable").foregroundStyle(.secondary)
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }
  func send() {
    if s.consent {
      s.submit(s.manual)
      s.manual = ""
    }
  }
  func field(_ title: String, _ path: WritableKeyPath<Profile, String>) -> some View {
    VStack(alignment: .leading) {
      HStack {
        Text(title).bold()
        Spacer()
        Button("Import…") { s.load(path) }
      }
      TextEditor(text: $s.profile[dynamicMember: path]).font(.body).frame(minHeight: 64).padding(6)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
  }
  @ViewBuilder var candidate: some View {
    HStack {
      Menu("Profiles") {
        Button("New") {
          s.clear()
          s.profile = Profile()
        }
        ForEach(s.profiles) { p in
          Button(p.name) {
            s.clear()
            s.profile = p
          }
        }
      }
      TextField("Candidate name", text: $s.profile.name)
      Button("Save") { s.store() }
      Button("Delete") { s.store(true) }.disabled(!s.profiles.contains { $0.id == s.profile.id })
    }
    Text(
      "Import PDF, DOCX or TXT. Review and remove private details before coaching. Saved profiles are local files. Switching profiles clears this session."
    ).foregroundStyle(.secondary)
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        let parsed = s.profile.extracted
        Text("\(parsed.answers.count) prepared answers · \(s.profile.contextBytes) / 96,000 bytes")
          .foregroundStyle(s.profile.contextBytes > Profile.limit ? Color.orange : accent)
        if s.profile.contextBytes > Profile.limit {
          Text("Shorten the profile before cloud coaching. Relay will not cut off your text.").foregroundStyle(.orange)
        }
        if let first = parsed.incomplete.first {
          Text("Check incomplete answers (\(parsed.incomplete.count)) · \(first)").foregroundStyle(.orange)
        }
        field("CV", \.cv)
        field("Job description", \.job)
        field("Additional facts", \.notes)
        field("Interview preparation", \.document)
        Text("Paste numbered questions and answers in either notes field, or import a document. Start each answer on a new line. Click Save to keep changes. Cloud coaching can share all four fields.").foregroundStyle(.secondary)
        if !s.profile.pairs.isEmpty { Text("Previously saved answers").bold() }
        ForEach($s.profile.pairs) { $pair in
          VStack(alignment: .leading) {
            HStack {
              TextField("Interviewer question", text: $pair.question)
              Button("Remove") {
                let id = pair.id
                s.profile.pairs.removeAll { $0.id == id }
              }
            }
            Text("Exact answer").font(.caption)
            TextEditor(text: $pair.answer).frame(minHeight: 88)
          }.padding(8).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
      }
    }
  }
  var settings: some View {
    Form {
      Section("Speaker recognition • On this Mac") {
        if s.aiReady {
          Toggle("Use Sortformer v2.1", isOn: $s.useAI)
          Slider(value: $s.sensitivity, in: 0...1) { Text("Sensitivity") }.disabled(!s.useAI)
        }
        Button(s.aiReady ? "Test Sortformer" : "Download and enable Sortformer") {
          Task { await s.installAI() }
        }.disabled(s.installing)
        if !s.speakerStatus.isEmpty { Text(s.speakerStatus).textSelection(.enabled) }
        Text(
          "Up to four meeting voices. Add mic keeps your voice separate. NVIDIA Sortformer • Fluid Inference Core ML conversion • CC BY 4.0"
        ).font(.caption)
      }
      Section("AI connection") {
        Picker("Provider", selection: $s.provider) {
          ForEach(Provider.allCases, id: \.self) { Text($0.rawValue) }
        }.disabled(s.testing).onChange(of: s.provider) {
          s.key = ""
          s.model = s.provider.model
          s.pinned = nil
          s.status = "Selected " + s.provider.rawValue
        }
        TextField("Model", text: $s.model)
        SecureField("API key", text: $s.key, prompt: Text("Enter a replacement key"))
        HStack {
          Button("Save in Keychain") {
            do {
              try s.provider.save(s.key.trimmingCharacters(in: .whitespacesAndNewlines))
              s.key = ""
              s.status = "Key saved"
            } catch { s.status = error.localizedDescription }
          }.disabled(s.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          Button("Test saved key") {
            s.testing = true
            Task {
              defer { s.testing = false }
              do {
                let r = try s.provider.request(s.provider.key(), s.model, "Reply with OK.", "Hello")
                try await Provider.stream(r) { _ in }
                s.status = "Connected to " + s.provider.rawValue
              } catch { s.status = error.localizedDescription }
            }
          }.disabled(s.testing)
        }
        Text("The test sends a short greeting only. API usage may incur charges.").font(.caption)
      }
      Section("Local speech recognition") {
        Text(
          english == nil
            ? "Download multilingual Whisper for English and Norwegian."
            : "English Whisper is ready. Norwegian requires the multilingual model.")
        Button("Download multilingual Whisper • 142 MB") { Task { await s.download() } }.disabled(
          s.downloading || FileManager.default.fileExists(atPath: multi.path))
      }
    }.formStyle(.grouped)
  }
}
