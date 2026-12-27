import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Projects on disk: Documents/Projects/<id>/project.json, with its media beside it.
enum Store {
    static let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static var projects: URL { root.appendingPathComponent("Projects", isDirectory: true) }
    static func folder(_ id: UUID) -> URL { projects.appendingPathComponent(id.uuidString, isDirectory: true) }

    /// Media names come from saved files and opened templates, so only a bare file name is ever accepted.
    static func safeName(_ s: String) -> String {
        let last = (s as NSString).lastPathComponent
        return last.isEmpty || last.hasPrefix(".") || last == "/" ? "missing" : last
    }
    static func url(_ project: UUID, _ file: String) -> URL { folder(project).appendingPathComponent(safeName(file)) }

    static func save(_ p: Project) {
        let dir = folder(p.id)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(p) { try? d.write(to: dir.appendingPathComponent("project.json"), options: .atomic) }
    }
    static func all() -> [Project] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { d in
            guard let data = try? Data(contentsOf: d.appendingPathComponent("project.json")) else { return nil }
            return try? JSONDecoder().decode(Project.self, from: data)
        }.sorted { $0.modified > $1.modified }
    }
    static func delete(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id)) }
    static func duplicate(_ p: Project) -> Project {
        var q = p; q.id = UUID(); q.name += " 2"; q.modified = Date()
        try? FileManager.default.copyItem(at: folder(p.id), to: folder(q.id))
        save(q); return q
    }

    enum ImportError: LocalizedError {
        case unreadable
        var errorDescription: String? { L("මේ ගොනුව කියවන්න බැහැ. වෙන එකක් තෝරන්න.", "This file can't be read. Choose another one.") }
    }

    /// Copies a file into the project and measures it.
    static func importMedia(_ src: URL, into project: UUID) async throws -> Media {
        try FileManager.default.createDirectory(at: folder(project), withIntermediateDirectories: true)
        let ext = src.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) { return try importImage(src, into: project) }
        let name = UUID().uuidString + "." + (ext.isEmpty ? "mov" : ext)
        let dst = url(project, name)
        try FileManager.default.copyItem(at: src, to: dst)
        do {
            let a = AVURLAsset(url: dst, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let v = try await a.loadTracks(withMediaType: .video).first else { throw ImportError.unreadable }
            let (size, tf, range) = try await v.load(.naturalSize, .preferredTransform, .timeRange)
            let r = CGRect(origin: .zero, size: size).applying(tf)
            let sound = try await !a.loadTracks(withMediaType: .audio).isEmpty
            return Media(file: name, kind: .video, duration: range.duration.seconds, width: abs(r.width), height: abs(r.height), hasAudio: sound)
        } catch { try? FileManager.default.removeItem(at: dst); throw ImportError.unreadable }
    }

    /// Photos are straightened and kept at no more than 3840 pixels, which is all a 4K export can show.
    static func importImage(_ src: URL, into project: UUID) throws -> Media {
        let opt: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3840]
        guard let s = CGImageSourceCreateWithURL(src as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, opt as CFDictionary) else { throw ImportError.unreadable }
        let alpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(cg.alphaInfo)
        let name = UUID().uuidString + (alpha ? ".png" : ".jpg")
        let type = alpha ? UTType.png : UTType.jpeg
        guard let d = CGImageDestinationCreateWithURL(url(project, name) as CFURL, type.identifier as CFString, 1, nil) else { throw ImportError.unreadable }
        CGImageDestinationAddImage(d, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw ImportError.unreadable }
        return Media(file: name, kind: .photo, duration: 0, width: Double(cg.width), height: Double(cg.height), hasAudio: false)
    }

    /// Music, a voice recording, or the sound of a video.
    static func importAudio(_ src: URL, name: String, into project: UUID) async throws -> AudioItem {
        try FileManager.default.createDirectory(at: folder(project), withIntermediateDirectories: true)
        let asset = AVURLAsset(url: src)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw ImportError.unreadable }
        let file: String
        if try await !asset.loadTracks(withMediaType: .video).isEmpty {
            file = UUID().uuidString + ".m4a"
            guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw ImportError.unreadable }
            ex.outputURL = url(project, file); ex.outputFileType = .m4a
            await ex.export()
            guard ex.status == .completed else { throw ex.error ?? ImportError.unreadable }
        } else {
            file = UUID().uuidString + "." + (src.pathExtension.isEmpty ? "m4a" : src.pathExtension.lowercased())
            try FileManager.default.copyItem(at: src, to: url(project, file))
        }
        let d = try await AVURLAsset(url: url(project, file)).load(.duration).seconds
        return AudioItem(file: file, name: name, total: d, duration: d)
    }
}

/// Sinhala first, English when chosen in Settings.
func L(_ si: String, _ en: String) -> String { UserDefaults.standard.string(forKey: "language") == "en" ? en : si }

func timecode(_ t: Double, frames: Bool = false) -> String {
    let s = max(0, t)
    if frames { return String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60)) }
    return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
}
