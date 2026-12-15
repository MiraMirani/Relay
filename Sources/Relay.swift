import AVFoundation
import SwiftUI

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
    Window("Relay", id: "main") { Dashboard().onAppear { NSApp.activate(ignoringOtherApps: true) } }
      .defaultSize(width: 640, height: 740)
  }
}
struct Dashboard: View {
  @StateObject var s = Session()
  let accent = Color(red: 0.29, green: 0.86, blue: 0.74)
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Image(systemName: "waveform").foregroundStyle(accent).font(.title)
        Text("Relay").font(.title2.bold())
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
        Text(s.mode == 0 ? "Local" : s.provider.rawValue).foregroundStyle(accent)
      }.font(.callout)
    }.padding(20).frame(minWidth: 550, minHeight: 580)
      .background(Color(red: 0.065, green: 0.09, blue: 0.13))
      .background(WindowHook(pin: s.pin, opacity: s.opacity))
      .preferredColorScheme(.dark).tint(accent)
      .onChange(of: s.tab) {
        s.consent = false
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
      Picker("", selection: $s.mode) {
        ForEach(modes.indices, id: \.self) { Text(modes[$0]).tag($0) }
      }.labelsHidden()
    }.disabled(s.running || !s.tasks.isEmpty).onChange(of: s.mode) { s.consent = false }
    Text(
      s.mode == 0
        ? "Local only. No transcript is sent."
        : s.mode == 1
          ? "Recent speech text goes to \(s.provider.rawValue)."
          : "Recent speech, CV, job and notes for \(s.profile.name) go to \(s.provider.rawValue)."
    ).foregroundStyle(.secondary)
    HStack {
      Toggle("I have permission for this use", isOn: $s.consent).disabled(
        s.running || !s.tasks.isEmpty)
      Spacer()
      Toggle("Fast", isOn: $s.fast).disabled(s.running).help(
        "Translate drafts while speaking. Uses more API requests.")
      Button("Clear") { s.clear() }.disabled(s.running)
      Button(s.running ? "Stop" : "Start") {
        if s.running { s.stop() } else { Task { await s.start() } }
      }
      .buttonStyle(.borderedProminent).disabled(!s.consent).keyboardShortcut("l")
    }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 12) {
        if s.turns.isEmpty {
          VStack(spacing: 12) {
            Image(systemName: "captions.bubble").font(.system(size: 40)).foregroundStyle(accent)
            Text("Your transcript will appear here").font(.headline)
            Text(
              "Choose an audio source and press Start.\nYou can also type a practice question below."
            ).multilineTextAlignment(.center).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity).padding(.top, 70)
        }
        ForEach(s.turns) { t in
          VStack(alignment: .leading, spacing: 10) {
            Text(t.text).font(.system(size: s.size)).textSelection(.enabled)
            if !t.result.isEmpty {
              Divider()
              Text(t.result).font(.system(size: s.size)).lineSpacing(5).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack {
              if t.partial { Text("Live draft").foregroundStyle(accent) }
              if t.busy {
                ProgressView().controlSize(.small)
              } else if s.mode > 0 && !t.partial {
                ForEach(["Retry", "Shorter"], id: \.self) { label in
                  Button(label) {
                    if let i = s.turns.firstIndex(where: { $0.id == t.id }) {
                      s.answer(i, label == "Shorter")
                    }
                  }.disabled(!s.consent)
                }
              }
              Spacer()
              Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t.text + "\n" + t.result, forType: .string)
              }
            }.controlSize(.small)
          }.padding(16).background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
        }
      }
    }
    HStack {
      TextField("Type or paste a question", text: $s.manual).textFieldStyle(.roundedBorder).onSubmit
      { send() }
      Button("Submit") { send() }.disabled(!s.consent || s.manual.isEmpty)
    }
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
    field("CV • first 20,000 characters", \.cv)
    field("Job description • first 10,000", \.job)
    field("Additional facts • first 6,000", \.notes)
  }
  var settings: some View {
    Form {
      Section("AI connection") {
        Picker("Provider", selection: $s.provider) {
          ForEach(Provider.allCases, id: \.self) { Text($0.rawValue) }
        }.disabled(s.testing).onChange(of: s.provider) {
          s.key = ""
          s.model = s.provider.model
          s.consent = false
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
