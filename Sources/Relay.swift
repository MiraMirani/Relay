import AVFoundation
import SwiftUI

private let appTitle = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Relay"

struct WindowHook: NSViewRepresentable {
  var pin: Bool
  var opacity: Double
  func makeNSView(context: Context) -> NSView { NSView() }
  func updateNSView(_ view: NSView, context: Context) {
    DispatchQueue.main.async {
      view.window?.level = pin ? .floating : .normal
      view.window?.alphaValue = opacity
      view.window?.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    }
  }
}
@main struct Relay: App {
  init() {
    if CommandLine.arguments.contains("--test") {
      tests()
      exit(0)
    }
    NSApplication.shared.setActivationPolicy(.regular)
  }
  var body: some Scene {
    Window(appTitle, id: "main") { Dashboard().onAppear { NSApp.activate(ignoringOtherApps: true) } }
      .defaultSize(width: 640, height: 740)
  }
}
struct Dashboard: View {
  @StateObject var s = Session()
  let accent = Color(red: 0.29, green: 0.86, blue: 0.74)
  var body: some View {
    VStack(alignment: .leading, spacing: s.compact ? 7 : 12) {
      HStack {
        Image(systemName: "waveform").foregroundStyle(accent).font(.title)
        Text(appTitle).font(.title2.bold())
        Spacer()
        Picker("", selection: $s.tab) {
          Text("Live").tag(0)
          Text("Candidate").tag(1)
          Text("Setup").tag(2)
        }
        .pickerStyle(.segmented).frame(width: 260).disabled(s.running || !s.tasks.isEmpty)
        Toggle(isOn: $s.pin) { Image(systemName: s.pin ? "pin.fill" : "pin") }.toggleStyle(.button)
          .help("Keep above other windows")
      }
      Divider()
      if s.tab == 0 { live } else if s.tab == 1 { candidate } else { settings }
      Divider()
      HStack {
        Circle().fill(s.running ? accent : Color.secondary).frame(width: 8, height: 8)
        Text(s.status).textSelection(.enabled).lineLimit(3)
        Spacer()
        Text(!s.options.cloud ? "Local" : s.provider.rawValue).foregroundStyle(accent)
      }.font(.callout)
    }.padding(20).frame(minWidth: 570, minHeight: s.tab == 0 ? (s.options.replies ? 710 : 525) : 580)
      .background(Color(red: 0.065, green: 0.09, blue: 0.13))
      .background(WindowHook(pin: s.pin, opacity: s.opacity))
      .preferredColorScheme(.dark).tint(accent)
      .onChange(of: s.tab) {
        s.replies.reset()
        s.key = ""
      }
      .onDisappear { s.stop() }
      .onAppear {
        s.apps = Array(
          Set(
            s.apps
              + NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
              .compactMap { $0.localizedName })
        ).sorted()
      }
  }
  @ViewBuilder var live: some View {
    HStack {
      Picker("", selection: $s.source) {
        ForEach(["Mac audio", "Microphone"] + s.apps, id: \.self) { Text($0) }
      }.labelsHidden()
      Picker("", selection: $s.lang) {
        Text("English").tag("en")
        Text("Norwegian").tag("no")
      }.labelsHidden()
    }.disabled(s.running || !s.tasks.isEmpty)
    HStack(spacing: 16) {
      Toggle("Original", isOn: Binding(
        get: { !s.options.translate || s.showOriginal }, set: { s.showOriginal = $0 }
      )).disabled(!s.options.translate)
      Toggle("Persian translation", isOn: $s.options.translate)
        .disabled(s.running || !s.tasks.isEmpty)
      Spacer()
      Toggle("Smart replies", isOn: $s.options.replies)
        .disabled(s.running || !s.tasks.isEmpty)
    }.onChange(of: s.options) { s.replies.reset() }
    HStack(spacing: 16) {
      Text("Coaching").foregroundStyle(.secondary)
      Toggle("Key points", isOn: $s.options.points)
      Toggle("Suggested answer", isOn: $s.options.answer)
      Toggle("Persian advice", isOn: $s.options.advice)
    }.disabled(s.running || !s.tasks.isEmpty)
    Text(
      !s.options.cloud
        ? "Local only. No transcript is sent."
        : !s.options.coaching && !s.options.replies
          ? "Recent speech text goes to \(s.provider.rawValue)."
          : "Recent speech, CV, job and notes for \(s.profile.name) go to \(s.provider.rawValue)."
    ).foregroundStyle(.secondary)
    HStack {
      Toggle("I have permission (remembered)", isOn: $s.consent).disabled(
        s.running || !s.tasks.isEmpty)
        .help("Remember this choice across sessions, sources, modes and providers. Uncheck to revoke.")
      Spacer()
      Toggle("Fast", isOn: $s.fast).disabled(s.running).help(
        "Translate drafts while speaking. Uses more API requests.")
      Button(s.previewing ? "Exit preview" : "Clear") { s.clear() }.disabled(s.running)
      Button(s.running ? "Stop" : "Start") {
        if s.running { s.stop() } else { Task { await s.start() } }
      }
      .buttonStyle(.borderedProminent).disabled(!s.consent || s.previewing || s.installing)
      .keyboardShortcut("l")
    }
    HStack(spacing: 12) {
      Toggle(s.aiReady && s.useAI ? "Sortformer" : "Speakers", isOn: $s.identify).disabled(
        s.running
      ).help(
        "Experimental voice estimates. Click a label to rename it.")
      if s.source != "Microphone" {
        Toggle("Add mic", isOn: $s.includeMic).disabled(s.running).help(
          "Also transcribe your microphone as Me. Wear headphones to avoid echoes.")
      }
      Spacer()
      Button {
        s.follow.toggle()
      } label: {
        Label("Follow", systemImage: s.follow ? "arrow.down.circle.fill" : "arrow.down.circle")
      }
      .buttonStyle(.plain).foregroundStyle(s.follow ? accent : Color.secondary)
      Menu {
        Toggle("Compact", isOn: $s.compact)
        Toggle("Timestamps", isOn: $s.clocks)
        Button("Larger text") { s.size = min(s.size + 1, 30) }
        Button("Smaller text") { s.size = max(s.size - 1, 13) }
      } label: {
        Image(systemName: "textformat.size")
      }.menuStyle(.borderlessButton).fixedSize()
    }.font(.callout)
      .onChange(of: s.includeMic) { s.replies.reset() }
      .onChange(of: s.source) { s.replies.reset() }
    Divider()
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
          ForEach(s.blocks) { block in conversationRow(block) }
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
    if s.options.replies { ReplyPanel(s:s,panel:s.replies) }
    HStack {
      TextField("Type or paste a question", text: $s.manual).textFieldStyle(.roundedBorder).onSubmit
      { send() }
      Button("Submit") { send() }.disabled(s.previewing || !s.consent || s.manual.isEmpty)
    }
  }
  func conversationRow(_ block: ConversationBlock) -> some View {
    let palette: [Color] = [accent, .cyan, .orange, .purple, .pink, .yellow]
    let index = Int(block.speaker.split(separator: " ").last ?? "") ?? 1
    let color = block.speaker == "Me" ? Color.mint : palette[max(0, index - 1) % palette.count]
    let active = block.parts.contains { $0.partial || $0.busy }
    let saved = s.options.answer ? block.parts.compactMap { $0.savedAnswer }.joined(separator: "\n") : ""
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
            Button("Copy displayed text") {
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
              Button("Retry last phrase") { s.answer(i) }.disabled(active || !s.consent)
              Button("Shorten last phrase") { s.answer(i, true) }.disabled(active || !s.consent)
            }
          } label: {
            Image(systemName: "ellipsis")
          }.menuStyle(.borderlessButton).fixedSize()
        }
        if s.showOriginal || !s.options.translate {
          Text(block.original).font(.system(size: !s.options.translate ? s.size : max(13, s.size - 2)))
            .foregroundStyle(!s.options.translate ? Color.primary : Color.secondary).textSelection(.enabled)
            .lineSpacing(3)
        }
        if !text.isEmpty {
          Text(text).font(.system(size: s.size + 1)).lineSpacing(s.compact ? 3 : 7)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft).textSelection(.enabled)
        } else if s.options.translate && !s.showOriginal {
          Text(active ? "Translating…" : "Translation unavailable").foregroundStyle(.secondary)
        }
        if s.options.coaching && !block.tips.isEmpty {
          Text("Interview notes").font(.caption.bold()).foregroundStyle(accent)
          ForEach(Array(block.tips.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
            noteLine(line).textSelection(.enabled).font(.system(size: max(13, s.size - 2)))
          }
        }
        if !saved.isEmpty {
          Text(verbatim: saved).font(.system(size: s.size)).textSelection(.enabled)
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }
  func noteLine(_ line: String) -> Text {
    guard let split = line.range(of: " — ") else { return Text(verbatim: line) }
    let label = Text(verbatim: String(line[..<split.lowerBound])).bold().foregroundColor(accent)
    return Text("\(label)\(String(line[split.lowerBound...]))")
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
    field("CV • first 20,000 characters", \.cv)
    field("Job description • first 10,000", \.job)
    field("Additional facts • first 6,000", \.notes)
        HStack {
          Text("Saved questions and answers").bold()
          Spacer()
          Button("Add question") { s.profile.pairs.append(SavedQA()) }
        }
        Text("Exact matches use your wording. Key points sends the matched answer for bullet extraction. Click Save to keep changes.").foregroundStyle(.secondary)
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
          s.replies.reset()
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
      Section("Window") {
        Slider(value: $s.size, in: 13...30, step: 1) { Text("Text size • \(Int(s.size))") }
        Slider(value: $s.opacity, in: 0.55...1) { Text("Opacity") }
      }
    }.formStyle(.grouped)
  }
}
