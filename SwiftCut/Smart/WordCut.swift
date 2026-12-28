import Foundation

/// Editing by words: taking a stretch of time out of a project closes the gap and carries everything after it along.
extension Project {
    /// Removes the timeline from `a` to `b`. Music keeps playing underneath; everything else moves with the picture.
    mutating func remove(from a: Double, to b: Double) {
        guard b - a > 0.02 else { return }
        let was = mainEnd; var next: [Clip] = []
        for x in layout {
            let c = x.clip, l = max(0, a - x.start), r = min(c.duration, b - x.start)
            guard r - l > 0.01 else { next.append(c); continue }
            var head: Clip?, tail: Clip?
            if l > 0.08 { head = c.split(at: l)?.0 ?? c }
            if r < c.duration - 0.08 { tail = c.split(at: r)?.1 ?? c }
            if var h = head { if tail == nil { h.transition = c.transition }; next.append(h) }
            if var t = tail { if head != nil { t.id = UUID() } else { t.id = c.id }; next.append(t) }
        }
        clips = next
        let gone = was - mainEnd, b = a + gone; guard gone > 0.005 else { return }
        /// Where a moment is after the cut.
        func moved(_ t: Double) -> Double { t <= a ? t : t >= b ? t - gone : a }
        texts = texts.compactMap { x in
            var t = x; let s = moved(x.start), e = moved(x.end); guard e - s > 0.12 else { return nil }
            t.start = s; t.duration = e - s
            if !x.words.isEmpty, x.start < b, x.end > a {
                let keep = x.words.filter { let m = x.start + $0.t + $0.d / 2; return m < a || m > b }; guard !keep.isEmpty else { return nil }
                t.words = keep.map { w in let q = moved(x.start + w.t); return Word(text: w.text, t: max(0, q - s), d: max(0.05, moved(x.start + w.t + w.d) - q)) }
                t.text = t.words.map(\.text).joined(separator: " ")
            }
            return t
        }
        overlays = overlays.compactMap { x in
            var c = x; let e = x.start + x.duration
            if e <= a { return x }
            if x.start >= b { c.start -= gone; return c }
            if x.start >= a { guard e > b + 0.1, let t = x.split(at: b - x.start)?.1 else { return nil }; c = t; c.id = x.id; c.start = a; return c }
            return x.split(at: a - x.start)?.0 ?? x
        }
        effects = effects.compactMap { x in var f = x; let s = moved(x.start), e = moved(x.end); guard e - s > 0.1 else { return nil }; f.start = s; f.duration = e - s; return f }
        var sounds: [AudioItem] = []
        for x in audios {
            if x.name != Voice.name && x.duration > 4 { var m = x; if m.start >= b { m.start -= gone }; sounds.append(m); continue }      // music
            if x.end <= a { sounds.append(x); continue }
            if x.start >= b { var y = x; y.start -= gone; sounds.append(y); continue }
            if x.start < a - 0.05 { var h = x; h.duration = a - x.start; h.fadeOut = 0; sounds.append(h) }
            if x.end > b + 0.05 { var t = x; if x.start < a - 0.05 { t.id = UUID() }; let k = b - x.start; t.start = a; t.sourceStart += k; t.duration -= k; t.fadeIn = 0; sounds.append(t) }
        }
        audios = sounds
    }
    mutating func remove(_ spans: [Listen.Span]) { for s in Project.joined(spans).reversed() { remove(from: s.start, to: s.end) } }
    static func joined(_ spans: [Listen.Span]) -> [Listen.Span] {
        var out: [Listen.Span] = []
        for s in spans.sorted(by: { $0.start < $1.start }) { if let l = out.last, s.start <= l.end + 0.01 { out[out.count - 1].end = max(l.end, s.end) } else { out.append(s) } }
        return out
    }
}

/// The spoken words of a project in order, with the pauses between them.
struct Transcript {
    struct Item: Identifiable, Equatable { let id: Int; var text: String; var start: Double; var end: Double; var pause: Bool; var line: UUID? }
    var items: [Item] = []
    init(_ p: Project) {
        var last = 0.0, n = 0
        func gap(_ to: Double) { if to - last > 0.7 { items.append(Item(id: n, text: String(format: "%.1fs", to - last), start: last + 0.08, end: to - 0.08, pause: true)); n += 1 } }
        for c in p.texts.filter({ $0.isCaption && $0.under != true }).sorted(by: { $0.start < $1.start }) {
            let words = c.words.isEmpty ? Captions.align(c.text, to: [.init(start: 0, end: c.duration)]) : c.words
            for w in words { let s = c.start + w.t; gap(s); items.append(Item(id: n, text: w.text, start: s, end: s + w.d, pause: false, line: c.id)); n += 1; last = max(last, s + w.d) }
        }
        if !items.isEmpty { gap(p.mainEnd) }
    }
    /// What to cut for the chosen items: a word takes the short gap after it along, so no breath is left behind.
    func spans(_ ids: Set<Int>) -> [Listen.Span] {
        items.indices.filter { ids.contains(items[$0].id) }.map { i in
            let x = items[i]; var e = x.end
            if i + 1 < items.count, !items[i + 1].pause, items[i + 1].start - x.end < 0.4 { e = items[i + 1].start }
            return .init(start: x.start, end: e)
        }
    }
    static let fillers: Set<String> = ["අහ්", "අහහ්", "ආහ්", "එහ්", "ම්", "ම්ම්", "ම්ම්ම්", "හ්ම්", "හ්ම්ම්", "අඅ", "ඒඒ", "um", "umm", "uh", "uhh", "uhm", "er", "erm", "hmm", "mm", "mmm", "ah", "ahh", "eh"]
    var filler: Set<Int> { Set(items.filter { !$0.pause && Transcript.fillers.contains(Fixes.bare($0.text).lowercased()) }.map(\.id)) }
    var pauses: Set<Int> { Set(items.filter(\.pause).map(\.id)) }
    /// A word said twice in a row: the first one is the slip.
    var repeats: Set<Int> {
        let w = items.filter { !$0.pause }
        return Set(zip(w, w.dropFirst()).filter { a, b in Fixes.bare(a.text).count > 1 && Fixes.bare(a.text).lowercased() == Fixes.bare(b.text).lowercased() && b.start - a.end < 0.6 }.map { $0.0.id })
    }
}
