import SwiftUI

struct ProjectsView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var sync = Sync.shared
    @ObservedObject private var exports = ExportCenter.shared
    private enum Shelf: Hashable { case all, cloud, exports }
    private enum Order: String, CaseIterable { case edited = "Last edited", name = "Name", length = "Length" }
    @State private var shelf = Shelf.all
    @State private var order = Order.edited
    @State private var find = ""
    @State private var renaming: Project?
    @State private var newName = ""
    @State private var deleting: ProjectFile.Entry?
    @State private var conflict: UUID?
    @State private var past: Project?
    @State private var busy: String?
    @State private var problem: String?
    private var shown: [Project] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased(), l = r.projects.filter { q.isEmpty || $0.name.lowercased().holds(q) }
        switch order { case .edited: return l; case .name: return l.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }; case .length: return l.sorted { $0.duration > $1.duration } }
    }
    private var broken: [ProjectFile.Entry] { r.entries.filter { $0.project == nil } }
    private var away: [Sync.Remote] { let here = Set(r.entries.map(\.id.uuidString)); return sync.remote.filter { !here.contains($0.id.uppercased()) && $0.deleted != true } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Title("Projects"); Spacer(); Menu { Picker("", selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue) } } } label: { Image(systemName: "arrow.up.arrow.down").font(.system(size: 16)).frame(width: 44, height: 44) }.accessibilityLabel(L("පිළිවෙළ", "Sort")); Button { r.start() } label: { Image(systemName: "plus").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel("New project") }.padding(.leading, 18).padding(.trailing, 8).frame(height: 50)
                FindField(text: $find, hint: L("Projects හොයන්න", "Search projects"), id: "projectSearch").padding(.horizontal, 18)
                Strip([Shelf.all, .cloud, .exports], now: shelf, name: { $0 == .all ? L("මේ ෆෝන් එකේ", "On this phone") : $0 == .cloud ? "Cloud" : "Exports" }) { shelf = $0 }.padding(.vertical, 10)
                switch shelf { case .all: local; case .cloud: cloud; case .exports: made }
            }.padding(.bottom, 30)
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).onAppear { r.reload() }.refreshable { r.reload(); await sync.list(); sync.run() }
        .sheet(item: $past) { p in Earlier(p: p) { v in past = nil; busy = L("Cloud එකෙන් ගන්නවා…", "Bringing it from the cloud…"); Task { defer { busy = nil; r.reload() }; do { try await sync.pull(p.id.uuidString, revision: v, beside: true) } catch { problem = error.localizedDescription } } } }
        .overlay { if let busy { Busy(text: busy) } }.errorAlert($problem)
        .alert(L("නම", "Name"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("", text: $newName)
            Button("Save") { if var p = renaming { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { p.name = n; attempt { try Store.save(p) }; sync.touch(p.id) } } }
            Button(L("එපා", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("මේ project එක මකන්නද?", "Delete this project?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { e in
            Button(L("මකන්න", "Delete"), role: .destructive) { if sync.isOn(e.id) { sync.turnOff(e.id) }; Store.delete(e.id); withAnimation { r.reload() } }
        } message: { e in Text(sync.isOn(e.id) ? L("ෆෝන් එකෙනුත් cloud එකෙනුත් මැකෙනවා. ආපහු ගන්න බැහැ.", "It's removed from this phone and from the cloud. This can't be undone.") : L("ඒකේ clips වල copies එක්ක මැකෙනවා. Photos වල තියෙන ඒවාට කිසිවක් වෙන්නේ නැහැ. ආපහු ගන්න බැහැ.", "Its copies of your clips are removed too. Nothing in Photos changes. This can't be undone.")) }
        .confirmationDialog(L("Versions දෙකක් තියෙනවා", "There are two versions"), isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } }), titleVisibility: .visible, presenting: conflict) { id in
            Button(L("දෙකම තියාගන්න", "Keep both")) { settle(id, .both) }; Button(L("මේ ෆෝන් එකේ එක තියාගන්න", "Keep this phone's")) { settle(id, .phone) }
        } message: { _ in Text(L("මේ project එක වෙන ෆෝන් එකකිනුත් වෙනස් කරලා.", "This project was also changed on another phone.")) }
    }
    private func attempt(_ f: () throws -> Void) { do { try f(); r.reload() } catch { problem = error.localizedDescription } }
    private func settle(_ id: UUID, _ c: Sync.Choice) { busy = L("ගන්නවා…", "Working…"); Task { defer { busy = nil; r.reload() }; do { try await sync.settle(id, c) } catch { problem = error.localizedDescription } } }

    @ViewBuilder private var local: some View {
        ForEach(broken) { e in Damaged(e: e, recover: { do { let p = try ProjectFile.recover(e.id); r.reload(); r.resume(p) } catch { problem = error.localizedDescription } }, delete: { deleting = e }) }
        if shown.isEmpty { Empty(icon: "film", text: find.isEmpty ? L("ඔයාගේ projects මෙතන auto-save වෙනවා.", "Your projects are saved here automatically.") : L("ඒ නමින් project එකක් නැහැ.", "No project has that name."), button: find.isEmpty ? "New project" : nil) { r.start() } }
        LazyVStack(spacing: 0) { ForEach(shown) { p in
            HStack(spacing: 0) {
                Button { r.resume(p) } label: { Row(p: p, state: sync.state(p.id)) }.buttonStyle(Press())
                Menu {
                    if FileManager.default.fileExists(atPath: Vlog.url(p.id).path) { Button { r.cover = .vlog(p.id) } label: { Label(L("Vlog එක වෙනස් කරන්න", "Change the vlog"), systemImage: "figure.walk.motion") } }
                    Button { newName = p.name; renaming = p } label: { Label("Rename", systemImage: "pencil") }
                    Button { attempt { _ = try Store.duplicate(p) } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    if sync.state(p.id) == .conflict { Button { conflict = p.id } label: { Label(L("Versions දෙක විසඳන්න", "Resolve versions"), systemImage: "arrow.triangle.branch") } }
                    if sync.available, sync.isOn(p.id) { Button { past = p } label: { Label(L("කලින් versions", "Earlier versions"), systemImage: "clock.arrow.circlepath") } }
                    if sync.available { if sync.isOn(p.id) { Button { sync.turnOff(p.id) } label: { Label(L("Cloud එකෙන් අයින් කරන්න", "Remove from cloud"), systemImage: "icloud.slash") } } else { Button { Task { do { try await sync.turnOn(p.id) } catch { problem = error.localizedDescription } } } label: { Label(L("Cloud එකට දාන්න", "Keep in cloud"), systemImage: "icloud.and.arrow.up") } } }
                    Button(role: .destructive) { deleting = r.entries.first { $0.id == p.id } } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Theme.quiet).frame(width: 44, height: 60) }.accessibilityLabel(L("තව", "More"))
            }.padding(.leading, 18).padding(.trailing, 6)
        } }
    }
    @ViewBuilder private var cloud: some View {
        if !Services.shared.has(.sync) { Empty(icon: "icloud", text: L("Cloud projects තාම පටන් අරන් නැහැ. Profile → Backup වලින් iCloud Drive හෝ Google Drive එකකට backup කරන්න පුළුවන්.", "Cloud projects haven't started yet. You can back up to iCloud Drive or Google Drive in Profile → Backup.")) }
        else if !Account.shared.signedIn { Empty(icon: "icloud", text: L("Projects ෆෝන් කීපයකින් පාවිච්චි කරන්න sign in වෙන්න.", "Sign in to use your projects on more than one phone."), button: "Sign in") { r.tab = .profile } }
        else if away.isEmpty { Empty(icon: "checkmark.icloud", text: L("Cloud එකේ තියෙන හැමදේම මේ ෆෝන් එකේත් තියෙනවා.", "Everything in the cloud is also on this phone.")) }
        ForEach(away) { x in
            Button { busy = L("Cloud එකෙන් ගන්නවා…", "Bringing it from the cloud…"); Task { defer { busy = nil; r.reload() }; do { try await sync.pull(x.id) } catch { problem = error.localizedDescription } } } label: { Label2(icon: "icloud.and.arrow.down", title: x.name, detail: ByteCountFormatter.string(fromByteCount: x.bytes, countStyle: .file) + " · " + x.updated.formatted(.relative(presentation: .named))).frame(minHeight: 62).padding(.horizontal, 18) }.buttonStyle(Press())
        }
    }
    @ViewBuilder private var made: some View {
        if exports.history.isEmpty { Empty(icon: "square.and.arrow.up", text: L("Export කරපු වීඩියෝ මෙතන තියෙනවා.", "Videos you export are listed here.")) }
        ForEach(exports.history) { x in
            HStack(spacing: 0) {
                Label2(icon: ExportCenter.here(x) ? "play.rectangle" : "clock", title: x.name, detail: "\(x.options.quality.label) · \(x.options.fps) fps · \(ByteCountFormatter.string(fromByteCount: x.bytes, countStyle: .file)) · " + x.at.formatted(.relative(presentation: .named)))
                if ExportCenter.here(x) { ShareLink(item: ExportCenter.url(x)) { Image(systemName: "square.and.arrow.up").font(.system(size: 16)).frame(width: 44, height: 60) }.accessibilityLabel("Share") }
                Button { exports.remove(x) } label: { Image(systemName: "trash").font(.system(size: 15)).foregroundStyle(Theme.quiet).frame(width: 44, height: 60) }.accessibilityLabel("Delete")
            }.padding(.leading, 18).padding(.trailing, 6)
        }
    }
    private struct Row: View {
        let p: Project, state: Sync.State
        var body: some View {
            HStack(spacing: 14) {
                Poster(p: p).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(p.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    HStack(spacing: 10) { Text(timecode(p.duration)); Text(p.aspect.rawValue); Text(p.modified, format: .relative(presentation: .named)); mark }.font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 8).contentShape(Rectangle())
        }
        @ViewBuilder private var mark: some View {
            switch state {
            case .off: EmptyView()
            case .waiting: Image(systemName: "icloud").accessibilityLabel(L("Cloud එකට යන්න ඉන්නවා", "Waiting to sync"))
            case .working: Image(systemName: "arrow.clockwise.icloud").accessibilityLabel(L("Sync වෙනවා", "Syncing"))
            case .synced: Image(systemName: "checkmark.icloud").accessibilityLabel(L("Sync වෙලා", "Synced"))
            case .conflict: Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange).accessibilityLabel(L("Versions දෙකක්", "Two versions"))
            case .failed: Image(systemName: "xmark.icloud").foregroundStyle(.orange).accessibilityLabel(L("Sync වුණේ නැහැ", "Not synced"))
            }
        }
    }
    private struct Damaged: View {
        let e: ProjectFile.Entry, recover: () -> Void, delete: () -> Void
        private var newer: Bool { if case .newer = e.state { return true }; return false }
        private var can: Bool { if case .damaged(let r) = e.state { return r }; return false }
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Label(newer ? L("අලුත් SwiftCut එකකින් හදපු project එකක්", "A project from a newer SwiftCut") : L("කියවන්න බැරි project එකක්", "A project that can't be read"), systemImage: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
                Text(newer ? L("App එක update කළාම අරින්න පුළුවන්. Files වලට හානියක් නැහැ.", "Update the app to open it. Nothing in it is damaged.") : can ? L("කලින් හොඳට තිබුණු copy එකක් තියෙනවා.", "There is an earlier good copy.") : L("ඒකේ වීඩියෝ සහ ෆොටෝ තාම ෆෝන් එකේ තියෙනවා, ඒත් edit එක ආපහු ගන්න copy එකක් නැහැ.", "Its videos and photos are still on this phone, but there is no copy of the edit to go back to.")).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                if !newer { HStack(spacing: 18) { if can { Button(L("ආපහු ගන්න", "Recover"), action: recover).font(.system(size: 14, weight: .semibold)).frame(minHeight: 36).accessibilityIdentifier("recover") }; Button(L("මකන්න", "Delete"), role: .destructive, action: delete).font(.system(size: 14)).frame(minHeight: 36) } }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).card().padding(.horizontal, 18).padding(.bottom, 10)
        }
    }
}

/// The last ten saves the cloud has. One of them comes back as a project of its own, so the present one isn't touched.
struct Earlier: View {
    let p: Project, bring: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var list: [Sync.Version]?
    @State private var problem: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let list { ForEach(list) { v in HStack { Text(v.at, format: .dateTime.day().month().hour().minute()); Spacer(); if v == list.first { Text(L("දැන් තියෙන එක", "Current")).foregroundStyle(Theme.quiet) } else { Button(L("ආපහු ගන්න", "Bring back")) { bring(v.revision) } } } } } else if let problem { Text(problem).foregroundStyle(Theme.quiet) } else { ProgressView() }
                } footer: { Text(L("ආපහු ගන්න එක වෙනම project එකක් විදියට එනවා.", "What you bring back opens as a separate project.")) }
            }.scrollContentBackground(.hidden).background(Theme.surface).navigationTitle(p.name).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.medium, .large]).task { do { list = try await Sync.shared.history(p.id) } catch { problem = error.localizedDescription } }
    }
}
