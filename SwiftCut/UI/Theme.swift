import CoreTransferable
import PhotosUI
import SwiftUI

/// A mid-dark grey room so footage reads true, with one colour per kind of track, as on an edit log.
enum Theme {
    static let base = Color(UIColor(hex: "23262E")), surface = Color(UIColor(hex: "2F333D")), raised = Color(UIColor(hex: "3D424F"))
    static let text = Color(UIColor(hex: "F4F2EC")), quiet = Color(UIColor(hex: "A9AEBB"))
    static let head = Color(UIColor(hex: "FFC53D"))          // the playhead, and whatever is chosen
    static let video = Color(UIColor(hex: "3E7CB1")), words = Color(UIColor(hex: "E0527A")), sound = Color(UIColor(hex: "4FA36B")), layer = Color(UIColor(hex: "8A6FD1"))
    static let ink = Color(UIColor(hex: "23262E"))
}
extension Color { init(hexString: String) { self.init(UIColor(hex: hexString)) } }

struct PickedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try PickedFile(copy: $0.file) }
        FileRepresentation(importedContentType: .image) { try PickedFile(copy: $0.file) }
    }
    init(copy u: URL) throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        url = d.appendingPathComponent(u.lastPathComponent)
        try FileManager.default.copyItem(at: u, to: url)
    }
    func discard() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

/// Brings picked photos and videos into a project, in the order they were tapped.
func bring(_ items: [PhotosPickerItem], into id: UUID, progress: @MainActor (Int) -> Void) async throws -> [Media] {
    var out: [Media] = [], failure: Error?
    for (i, it) in items.enumerated() {
        await progress(i)
        do {
            guard let f = try await it.loadTransferable(type: PickedFile.self) else { throw Store.ImportError.unreadable }
            defer { f.discard() }
            out.append(try await Store.importMedia(f.url, into: id))
        } catch { failure = error }
    }
    if out.isEmpty, let failure { throw failure }
    return out
}

struct BigButton: ButtonStyle {
    var fill = Theme.head, ink = Theme.ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: RoundedRectangle(cornerRadius: 10)).opacity(configuration.isPressed ? 0.75 : 1)
    }
}
struct Busy: View {
    var text: String; var value: Double?; var cancel: (() -> Void)?
    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                if let v = value { ProgressView(value: min(1, max(0, v))).tint(Theme.head) } else { ProgressView().tint(Theme.head) }
                Text(text).font(.subheadline).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                if let cancel { Button(L("නවත්තන්න", "Cancel"), action: cancel).foregroundStyle(Theme.head) }
            }.padding(24).frame(maxWidth: 280).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(L("බැරි වුණා", "That didn't work"), isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) { Button(L("හරි", "OK")) {} } message: { Text(message.wrappedValue ?? "") }
    }
}

extension Look { var name: String {
    switch self { case .none: return L("මුල් එක", "Original"); case .vivid: return L("දීප්ත", "Vivid"); case .warm: return L("උණුසුම්", "Warm"); case .cool: return L("සිසිල්", "Cool"); case .film: return L("ෆිල්ම්", "Film"); case .teal: return L("සිනමා", "Cinema"); case .mono: return L("කළු සුදු", "Mono"); case .noir: return L("නොයාර්", "Noir"); case .fade: return L("මැකුණු", "Faded"); case .sunset: return L("හවස", "Sunset"); case .dreamy: return L("සිහින", "Dreamy"); case .crisp: return L("පැහැදිලි", "Crisp") } } }
extension Fx { var name: String {
    switch self { case .none: return L("නැත", "None"); case .pulse: return L("ගැස්ම", "Pulse"); case .shake: return L("හෙල්ලෙන", "Shake"); case .rgb: return "RGB"; case .glitch: return L("ග්ලිච්", "Glitch"); case .vhs: return "VHS"; case .flash: return L("ෆ්ලෑෂ්", "Flash"); case .strobe: return L("ස්ට්‍රෝබ්", "Strobe"); case .mirror: return L("කණ්ණාඩිය", "Mirror"); case .drift: return L("හෙමින් ළං", "Slow zoom"); case .blurIn: return L("පැහැදිලි වෙන", "Blur in") } } }
extension TransitionKind { var name: String {
    switch self { case .none: return L("නැත", "None"); case .dissolve: return L("දියවෙන", "Dissolve"); case .slide: return L("පැත්තට", "Slide"); case .slideUp: return L("උඩට", "Slide up"); case .push: return L("තල්ලුව", "Push"); case .zoom: return L("සූම්", "Zoom"); case .spin: return L("කැරකෙන", "Spin"); case .wipe: return L("පිස්සුම", "Wipe"); case .circle: return L("රවුම", "Circle"); case .blur: return L("බ්ලර්", "Blur"); case .flash: return L("ෆ්ලෑෂ්", "Flash"); case .glitch: return L("ග්ලිච්", "Glitch") } } }
extension Blend { var name: String {
    switch self { case .normal: return L("සාමාන්‍ය", "Normal"); case .screen: return "Screen"; case .multiply: return "Multiply"; case .overlay: return "Overlay"; case .softLight: return "Soft light"; case .add: return "Add"; case .darken: return "Darken"; case .lighten: return "Lighten"; case .difference: return "Difference" } } }
extension TextAnim { var name: String {
    switch self { case .none: return L("නැත", "None"); case .fade: return L("මතුවෙන", "Fade"); case .pop: return L("පොප්", "Pop"); case .rise: return L("උඩට", "Rise"); case .typewriter: return L("ටයිප්", "Type"); case .bounce: return L("පනින", "Bounce") } } }
extension WordStyle { var name: String {
    switch self { case .none: return L("නැත", "None"); case .colour: return L("පාට", "Colour"); case .box: return L("කොටුව", "Box"); case .grow: return L("ලොකු", "Grow"); case .oneByOne: return L("එකින් එක", "One by one") } } }
