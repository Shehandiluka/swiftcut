import AVFoundation
import SwiftUI

/// Films while the words roll by next to the lens.
final class Camera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    enum State: Equatable { case waiting, ready, denied, missing }
    @Published var state = State.waiting
    @Published var recording = false
    @Published var started: Date?
    @Published var takes: [URL] = []
    @Published var loud: Float = 0
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "swiftcut.camera"), out = AVCaptureMovieFileOutput()
    private var input: AVCaptureDeviceInput?, front = true, meter: Timer?

    func open() async {
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) ?? AVCaptureDevice.default(for: .video) != nil else { await set(.missing); return }
        guard await AVCaptureDevice.requestAccess(for: .video) else { await set(.denied); return }
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        queue.async { [self] in
            session.beginConfiguration(); session.sessionPreset = .hd1920x1080
            lens(front)
            if mic, let a = AVCaptureDevice.default(for: .audio), let i = try? AVCaptureDeviceInput(device: a), session.canAddInput(i) { session.addInput(i) }
            if session.canAddOutput(out) { session.addOutput(out) }
            session.commitConfiguration(); turn(); session.startRunning()
            Task { await self.set(.ready) }
        }
    }
    @MainActor private func set(_ s: State) { state = s }
    private func lens(_ f: Bool) {
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: f ? .front : .back), let i = try? AVCaptureDeviceInput(device: d) else { return }
        if let o = input { session.removeInput(o) }
        if session.canAddInput(i) { session.addInput(i); input = i } else if let o = input { session.addInput(o) }
    }
    private func turn() {
        guard let c = out.connection(with: .video) else { return }
        if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .auto }
        if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = false }
    }
    func flip() { queue.async { [self] in guard !out.isRecording else { return }; front.toggle(); session.beginConfiguration(); lens(front); session.commitConfiguration(); turn() } }
    @MainActor func start() {
        recording = true; started = Date(); let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        queue.async { [self] in guard session.isRunning else { Task { @MainActor in self.recording = false }; return }; out.startRecording(to: u, recordingDelegate: self) }
        meter = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in guard let self else { return }; let p = self.out.connection(with: .audio)?.audioChannels.first?.averagePowerLevel ?? -60; Task { @MainActor in self.loud = p } }
    }
    @MainActor func stop() { recording = false; started = nil; meter?.invalidate(); meter = nil; queue.async { [self] in if out.isRecording { out.stopRecording() } } }
    @MainActor func shut() { stop(); queue.async { [self] in session.stopRunning() } }
    func fileOutput(_ o: AVCaptureFileOutput, didFinishRecordingTo u: URL, from c: [AVCaptureConnection], error: Error?) {
        // Running out of room or a phone call ends a recording early, but what was filmed is still good.
        let good = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true
        Task { @MainActor in if good { self.takes.append(u) }; self.recording = false; self.started = nil }
    }
}
private struct Finder: UIViewRepresentable {
    let session: AVCaptureSession
    final class V: UIView { override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self } }
    func makeUIView(context: Context) -> V { let v = V(); let l = v.layer as! AVCaptureVideoPreviewLayer; l.session = session; l.videoGravity = .resizeAspectFill; return v }
    func updateUIView(_ v: V, context: Context) {}
}

struct CameraView: View {
    let done: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var cam = Camera()
    @AppStorage("script") private var script = ""
    @AppStorage("scriptSpeed") private var speed = 1.0
    @AppStorage("scriptSize") private var size = 30.0
    @AppStorage("scriptFollow") private var follow = true
    @State private var writing = false
    @State private var count: Int?
    @State private var y = 0.0
    @State private var tall = 0.0
    @State private var tick: Task<Void, Never>?
    private let box = 230.0
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if cam.state == .ready { Finder(session: cam.session).ignoresSafeArea() }
            else { LinearGradient(colors: [Color(hexString: "2B2F37"), Color(hexString: "0C0D0F")], startPoint: .top, endPoint: .bottom).ignoresSafeArea(); if cam.state != .waiting { Text(cam.state == .denied ? L("Camera අවසරය නැහැ. iPhone Settings → SwiftCut වලින් දෙන්න.", "SwiftCut can't use the camera. Allow it in iPhone Settings → SwiftCut.") : L("මේ device එකේ camera එකක් නැහැ.", "This device has no camera.")).font(.system(size: 15)).multilineTextAlignment(.center).padding(40) } }
            VStack(spacing: 0) {
                prompter
                Spacer()
                if let c = count { Text("\(c)").font(.system(size: 120, weight: .bold)).shadow(radius: 12).transition(.scale); Spacer() }
                if !cam.recording && count == nil { settings }
                controls
            }
        }.foregroundStyle(.white).statusBarHidden()
        .task { await cam.open() }.onDisappear { tick?.cancel(); cam.shut() }
        .sheet(isPresented: $writing) { ScriptEditor(text: $script) }
    }
    private var prompter: some View {
        ZStack(alignment: .top) {
            if script.isEmpty { Button { writing = true } label: { Label(L("කියවන්න ඕන දේ ලියන්න", "Write what to read"), systemImage: "text.alignleft").font(.system(size: 16, weight: .semibold)) }.frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityIdentifier("writeScript") }
            else {
                Text(script).font(.system(size: size, weight: .semibold)).lineSpacing(size * 0.25).multilineTextAlignment(.center).frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                    .background { GeometryReader { g in Color.clear.onAppear { tall = g.size.height }.onChange(of: g.size.height) { _, h in tall = h } } }
                    .offset(y: 24 - y).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle()).gesture(DragGesture().onChanged { v in y = min(tall, max(0, y - v.velocity.height / 60)) }).onTapGesture { if !cam.recording { writing = true } }
            }
        }.padding(.horizontal, 22).frame(height: box).clipped()
        .mask { LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        .background(.black.opacity(0.55))
    }
    private var settings: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) { Image(systemName: "textformat.size").frame(width: 26); Slider(value: $size, in: 20...48).tint(.white) }
            HStack(spacing: 12) { Image(systemName: "gauge.with.needle").frame(width: 26); Slider(value: $speed, in: 0.4...2.2).tint(.white) }
            Toggle(L("කතා කරද්දී විතරක් යන්න", "Roll only while I speak"), isOn: $follow).font(.system(size: 14)).tint(Theme.accent)
        }.padding(16).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(.horizontal, 18).padding(.bottom, 16)
    }
    private var controls: some View {
        HStack {
            if cam.recording { TimelineView(.periodic(from: .now, by: 0.5)) { t in Text(timecode(t.date.timeIntervalSince(cam.started ?? t.date))).font(.system(size: 15, weight: .semibold).monospacedDigit()).frame(width: 64, height: 44).background(.black.opacity(0.5), in: Capsule()) } }
            else { Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).frame(width: 52, height: 52).background(.black.opacity(0.5), in: Circle()) }.frame(width: 64).accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("closeCamera") }
            Spacer()
            Button { if cam.recording { end() } else if count == nil { begin() } } label: {
                ZStack { Circle().strokeBorder(.white, lineWidth: 4).frame(width: 78, height: 78); RoundedRectangle(cornerRadius: cam.recording ? 7 : 31, style: .continuous).fill(.red).frame(width: cam.recording ? 32 : 62, height: cam.recording ? 32 : 62) }
            }.disabled(cam.state != .ready).opacity(cam.state == .ready ? 1 : 0.4).animation(.easeOut(duration: 0.2), value: cam.recording).accessibilityLabel(cam.recording ? "Stop" : "Record")
            Spacer()
            if cam.takes.isEmpty || cam.recording { Button { cam.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 19)).frame(width: 52, height: 52).background(.black.opacity(0.5), in: Circle()) }.frame(width: 64).disabled(cam.recording).opacity(cam.recording ? 0 : 1).accessibilityLabel(L("Camera මාරු කරන්න", "Switch camera")) }
            else { Button { done(cam.takes) } label: { VStack(spacing: 2) { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)); Text("\(cam.takes.count)").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(Theme.ink).frame(width: 52, height: 52).background(.white, in: Circle()) }.frame(width: 64).accessibilityLabel(L("Edit කරන්න", "Edit")) }
        }.padding(.horizontal, 28).padding(.bottom, 26)
    }
    private func begin() {
        tick = Task {
            y = 0
            for i in [3, 2, 1] { withAnimation { count = i }; try? await Task.sleep(nanoseconds: 1_000_000_000); if Task.isCancelled { count = nil; return } }
            count = nil; cam.start(); var quiet = 0.0, last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_000_000); let now = Date(), dt = min(0.1, now.timeIntervalSince(last)); last = now
                quiet = cam.loud > -38 ? 0 : quiet + dt
                if !follow || quiet < 0.6 { y = min(max(0, tall - 40), y + dt * size * 0.95 * speed) }
            }
        }
    }
    private func end() { tick?.cancel(); cam.stop() }
}
private struct ScriptEditor: View {
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var on: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Script").font(.system(size: 18, weight: .semibold)); Spacer(); if !text.isEmpty { Button(L("මකන්න", "Clear")) { text = "" }.foregroundStyle(Theme.quiet).padding(.trailing, 14) }; Button(L("හරි", "Done")) { dismiss() }.fontWeight(.semibold).foregroundStyle(Theme.accent).accessibilityIdentifier("scriptDone") }.font(.system(size: 15)).frame(height: 44)
            TextEditor(text: $text).font(.system(size: 18)).scrollContentBackground(.hidden).focused($on).accessibilityIdentifier("script")
            Text(L("වචන \(words). තත්පර \(Int(Double(words) / 2.2)) විතර", "\(words) words, about \(Int(Double(words) / 2.2)) seconds")).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.quiet)
        }.padding(18).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).onAppear { on = true }.presentationDragIndicator(.visible)
    }
    private var words: Int { text.split(whereSeparator: \.isWhitespace).count }
}
