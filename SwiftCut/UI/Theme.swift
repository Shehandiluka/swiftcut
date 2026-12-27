import CoreTransferable
import PhotosUI
import SwiftUI

/// Neutral graphite, so the only colour on screen is the footage. White means chosen, blue means act.
enum Theme {
    static let base = Color(UIColor(hex: "0C0D0F")), surface = Color(UIColor(hex: "16181C")), raised = Color(UIColor(hex: "24272D")), line = Color.white.opacity(0.08)
    static let text = Color(UIColor(hex: "F4F5F7")), quiet = Color(UIColor(hex: "8D939E"))
    static let accent = Color(UIColor(hex: "3D7BFF")), ink = Color(UIColor(hex: "0C0D0F"))
    static let words = Color(UIColor(hex: "8C4F44")), sound = Color(UIColor(hex: "17404C")), wave = Color(UIColor(hex: "6FC7DE")), effect = Color(UIColor(hex: "57498C")), video = Color(UIColor(hex: "2B2F37"))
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
    var fill = Theme.accent, ink = Color.white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold)).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).opacity(configuration.isPressed ? 0.7 : 1)
    }
}
struct Press: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).opacity(configuration.isPressed ? 0.7 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed) } }
struct Busy: View {
    var text: String; var value: Double?; var cancel: (() -> Void)?
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Theme.raised, lineWidth: 4)
                    if let v = value { Circle().trim(from: 0, to: min(1, max(0.01, v))).stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)); Text("\(Int(v * 100))").font(.system(size: 15, weight: .semibold).monospacedDigit()) }
                    else { ProgressView().tint(.white) }
                }.frame(width: 56, height: 56)
                Text(text).font(.system(size: 14)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                if let cancel { Button(L("නවත්තන්න", "Cancel"), action: cancel).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet) }
            }.padding(26).frame(minWidth: 190, maxWidth: 270).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}
extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(L("බැරි වුණා", "That didn't work"), isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) { Button(L("හරි", "OK")) {} } message: { Text(message.wrappedValue ?? "") }
    }
}

enum Haptic {
    private static let tick = UISelectionFeedbackGenerator(), bump = UIImpactFeedbackGenerator(style: .light)
    @MainActor static func select() { tick.selectionChanged() }
    @MainActor static func snap() { bump.impactOccurred() }
}

extension Look {
    var name: String { switch self { case .none: return "Original"; case .teal: return "Teal & Orange"; default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst() } }
    static let groups: [(String, [Look])] = [("Cinema", [.teal, .moody, .film, .midnight, .bleach, .emerald]), ("Life", [.portrait, .golden, .vivid, .crisp, .warm, .cool, .ocean]), ("Soft", [.dreamy, .pastel, .rose, .fade, .sunset]), ("Retro", [.vintage, .cinnamon, .chrome, .neon]), ("Mono", [.mono, .noir, .silver])]
}
extension Fx {
    var name: String { switch self { case .none: return "None"; case .rgb: return "RGB split"; case .vhs: return "VHS"; case .drift: return "Slow zoom"; case .blurIn: return "Focus in"; case .zoomBlur: return "Zoom blur"; case .leak: return "Light leak"; case .bars: return "Scan lines"; case .kaleido: return "Kaleido"; case .edges: return "Neon edge"; case .motion: return "Motion blur"; case .soul: return "Echo"; default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst() } }
    static let groups: [(String, [Fx])] = [("Motion", [.pulse, .drift, .shake, .zoomBlur, .soul, .bulge, .motion]), ("Retro", [.vhs, .grain, .bars, .halftone, .pixel]), ("Glitch", [.glitch, .rgb, .strobe, .flash]), ("Light", [.leak, .edges, .spectrum, .dim, .blurIn]), ("Mirror", [.mirror, .kaleido])]
}
extension TransitionKind {
    var name: String { switch self { case .none: return "None"; case .slideUp: return "Slide up"; case .pushUp: return "Push up"; case .fadeBlack: return "Fade to black"; case .circle: return "Iris"; default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst() } }
    static let groups: [(String, [TransitionKind])] = [("Basic", [.dissolve, .fadeBlack, .blur, .flash]), ("Camera", [.whip, .warp, .zoom, .spin, .push, .pushUp]), ("Shape", [.wipe, .circle, .split, .blinds, .slide, .slideUp]), ("Style", [.ink, .glitch, .pixel])]
}
extension Blend { var name: String { self == .softLight ? "Soft light" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() } }
extension TextAnim { var name: String { self == .zoomOut ? "Zoom" : self == .typewriter ? "Type" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() } }
extension WordStyle { var name: String { switch self { case .none: return "None"; case .colour: return "Colour"; case .box: return "Box"; case .grow: return "Grow"; case .oneByOne: return "One by one" } } }
extension Ease { var name: String { switch self { case .smooth: return "Smooth"; case .linear: return "Linear"; case .slowIn: return "Ease in"; case .slowOut: return "Ease out"; case .overshoot: return "Overshoot" } } }
extension MaskShape {
    var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var icon: String { switch self { case .none: return "nosign"; case .line: return "rectangle.bottomhalf.filled"; case .mirror: return "rectangle.split.1x2"; case .circle: return "circle.fill"; case .rect: return "rectangle.portrait.fill"; case .heart: return "heart.fill"; case .star: return "star.fill" } }
}
