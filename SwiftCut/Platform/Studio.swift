import Foundation
import UIKit

/// AI video. The phone asks; SwiftCut's server talks to whichever company makes the video, holds the keys, and keeps the count of credits.
struct StudioModel: Codable, Identifiable, Equatable, Hashable { var id: String, name: String, provider: String, kinds: [String], seconds: [Int], aspects: [String], creditsPerSecond: Double, note: String?
    func cost(_ s: Int) -> Int { Int((creditsPerSecond * Double(s)).rounded(.up)) }
}
struct StudioJob: Codable, Identifiable, Equatable { var id: String, kind: String, model: String, provider: String?, status: String, progress: Double?, credits: Int, prompt: String?, error: String?, url: String?, at: Date, expires: Date?, seconds: Int?
    var over: Bool { ["succeeded", "failed", "cancelled", "expired"].contains(status) }
}
@MainActor final class Studio: ObservableObject {
    static let shared = Studio()
    @Published private(set) var models: [StudioModel] = []
    @Published private(set) var jobs: [StudioJob] = []
    private var watch: Task<Void, Never>?
    var open: Bool { Services.shared.has(.studio) }
    private struct Models: Decodable { var models: [StudioModel] }; private struct Jobs: Decodable { var jobs: [StudioJob] }
    func load() async {
        guard open else { return }
        if let m = try? await API.get(Models.self, "studio/models").models { models = m }
        if Account.shared.signedIn, let j = try? await API.get(Jobs.self, "studio/jobs", as: .account).jobs { jobs = j; follow() }
    }
    /// The order matters: permission, then the price the person saw, then the request. The same key is sent if it has to be repeated, so nobody pays twice.
    func start(kind: String, model: StudioModel, seconds: Int, aspect: String, prompt: String, picture: Data?, key: String) async throws -> StudioJob {
        try await Consent.need(.pictures)
        var b: [String: Any] = ["kind": kind, "model": model.id, "seconds": seconds, "aspect": aspect, "prompt": prompt, "credits": model.cost(seconds)]; if let p = picture { b["image"] = p.base64EncodedString() }
        let j = try await API.call(StudioJob.self, "POST", "studio/jobs", b, as: .account, headers: ["Idempotency-Key": key]); put(j); follow(); await Account.shared.refresh(); return j
    }
    func cancel(_ j: StudioJob) async throws { put(try await API.call(StudioJob.self, "DELETE", "studio/jobs/" + j.id, as: .account)); await Account.shared.refresh() }
    private func put(_ j: StudioJob) { if let i = jobs.firstIndex(where: { $0.id == j.id }) { jobs[i] = j } else { jobs.insert(j, at: 0) } }
    /// Asks now and then while something is being made: often at first, then every twenty seconds.
    func follow() {
        guard watch == nil, jobs.contains(where: { !$0.over }) else { return }
        watch = Task {
            var wait = 4.0
            while !Task.isCancelled, let _ = jobs.first(where: { !$0.over }) {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)); wait = min(20, wait * 1.3)
                for j in jobs where !j.over { if let n = try? await API.get(StudioJob.self, "studio/jobs/" + j.id, as: .account) { put(n); if n.over { await Account.shared.refresh() } } }
            }
            watch = nil
        }
    }
    func stopFollowing() { watch?.cancel(); watch = nil }
    /// Brings a finished video into a new project.
    func bring(_ j: StudioJob) async throws -> Project {
        guard let s = j.url, let u = URL(string: s), u.scheme == "https", u.host == Services.shared.base?.host else { throw API.Failure(code: "not_found", status: 404) }
        let (f, a) = try await URLSession.shared.download(from: u); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw API.Failure(code: "not_found", status: 404) }
        let m = f.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mp4"); try FileManager.default.moveItem(at: f, to: m); defer { try? FileManager.default.removeItem(at: m) }
        let id = UUID(); do { let x = try await Store.importMedia(m, into: id); var p = Project(name: "AI " + (j.prompt.map { String($0.prefix(24)) } ?? "video")); p.id = id; p.aspect = x.width < x.height * 0.7 ? .tall : x.width > x.height * 1.3 ? .wide : .square; p.clips = [Clip(media: x, sourceDuration: max(0.1, x.duration))]; try Store.save(p); return p } catch { Store.delete(id); throw error }
    }
    /// At most 1536 pixels and without the place and camera written inside the photo.
    static func picture(_ i: UIImage) -> Data? {
        let k = min(1, 1536 / max(i.size.width * i.scale, i.size.height * i.scale)), s = CGSize(width: (i.size.width * i.scale * k).rounded(), height: (i.size.height * i.scale * k).rounded()), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: s, format: f).jpegData(withCompressionQuality: 0.88) { _ in i.draw(in: CGRect(origin: .zero, size: s)) }
    }
}
