import Foundation

/// What may be done with a piece of music, as agreed with whoever owns it. A track without one of these is never offered.
struct License: Codable, Equatable {
    enum Use: String, Codable, CaseIterable { case post, ads, template }      // social posts, paid advertising, inside a published template
    /// Both sides of a song, and joining it to pictures, have to be cleared. `owned` means Swift Labs made the recording itself.
    struct Rights: Codable, Equatable { var composition: Bool; var master: Bool; var sync: Bool; var performers: Bool
        var complete: Bool { composition && master && sync && performers }
    }
    var kind: String               // owned, commissioned, licensed
    var rights: Rights
    var uses: [Use]
    var territories: [String]      // ISO country codes, or "*"
    var except: [String]?
    var starts: String?            // yyyy-MM-dd
    var ends: String?
    var credit: String?            // words the person must add to their post
    var holder: String?

    static func day(_ d: Date) -> String { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
    func allows(_ use: Use, in country: String? = Region.code, on date: Date = Date()) -> Bool {
        let d = License.day(date)
        guard rights.complete, uses.contains(use), (starts ?? "0") <= d, (ends ?? "9999") >= d else { return false }
        if territories.contains("*") { return country.map { !(except ?? []).contains($0) } ?? (except ?? []).isEmpty }
        return country.map(territories.contains) ?? false
    }
    var badge: String { allows(.ads) ? L("නිදහසේ post කරන්න", "Free to post") : credit != nil ? L("නම දාන්න ඕන", "Credit needed") : L("පෞද්ගලික posts වලට", "Personal posts only") }
}
/// The region chosen in the iPhone's settings. Never the phone's location.
enum Region { nonisolated(unsafe) static var code: String? = Locale.current.region?.identifier }
