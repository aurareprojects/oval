import AppKit
import SwiftUI

// La page des notifications : à gauche du lecteur (souris au bord gauche, comme l'agenda à droite),
// ou à la place du lecteur quand on va sur une notification qui vient d'arriver.
// Une ligne par conversation. Effacer ici efface aussi sur le téléphone, et l'inverse. Rien n'est écrit sur le disque.

struct NotifEntry: Identifiable {
    var id: String                      // la conversation (« app|titre »)
    var app, conv: String
    var lines: [Banner.Line]
    var icon: NSImage?
    var at: Date
    var keys: Set<String> = []          // les notifications du téléphone derrière cette ligne
    var replyKey: String?               // celle à laquelle on peut répondre
}

extension IslandModel {
    var notifsSide: Bool { page == -1 }         // à gauche du lecteur
    var notifsOnly: Bool { page == -2 }         // à la place du lecteur
    var notifsOpen: Bool { page < 0 }

    /// Range une notification qui arrive (avant tout affichage).
    func keep(_ banner: Banner) {
        var entry = notifs.first { $0.id == banner.group }
            ?? NotifEntry(id: banner.group, app: banner.app, conv: banner.conv, lines: [], icon: banner.icon, at: Date())
        for line in banner.lines where !entry.lines.contains(line) { entry.lines.append(line) }
        entry.lines = Banner.kept(entry.lines)
        entry.icon = banner.icon ?? entry.icon
        entry.at = Date()
        if let key = banner.key {
            entry.keys.insert(key)
            if banner.canReply { entry.replyKey = key }
        }
        withAnimation(Theme.open) {
            notifs.removeAll { $0.id == entry.id }
            notifs.insert(entry, at: 0)
            if notifs.count > 40 { notifs.removeLast() }
        }
    }

    func removeNotif(_ entry: NotifEntry) {
        withAnimation(Theme.open) { notifs.removeAll { $0.id == entry.id } }
        bannerHistory[entry.id] = nil
        if !entry.keys.isEmpty { onNotifRemove?(Array(entry.keys)) }
    }

    func clearNotifs() {
        let keys = notifs.flatMap(\.keys)
        withAnimation(Theme.open) { notifs = [] }
        bannerHistory = [:]
        if !keys.isEmpty { onNotifRemove?(keys) }
    }

    /// Effacées sur le téléphone (ou lues dans leur app) : elles partent d'ici aussi.
    func notifsGone(_ keys: Set<String>) {
        withAnimation(Theme.open) {
            notifs = notifs.compactMap { old in
                guard !old.keys.isDisjoint(with: keys) else { return old }
                var entry = old
                entry.keys.subtract(keys)
                if let key = entry.replyKey, keys.contains(key) { entry.replyKey = nil }
                return entry.keys.isEmpty ? nil : entry
            }
        }
    }

    func reply(_ entry: NotifEntry, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let key = entry.replyKey, let i = notifs.firstIndex(where: { $0.id == entry.id }) else { return }
        onNotifReply?(key, text)
        withAnimation(Theme.open) { notifs[i].lines.append(.init(from: tr("Toi"), text: text)) }
    }
}

/// Où en est le défilement de la liste : reste-t-il des lignes au-dessus, en dessous ?
private final class NotifEdges: ObservableObject {
    @Published var above = false
    @Published var below = false
}

private struct EdgeSpy: NSViewRepresentable {
    let edges: NotifEdges

    func makeNSView(context: Context) -> NSView { Spy(edges) }
    func updateNSView(_ view: NSView, context: Context) { (view as? Spy)?.read() }

    final class Spy: NSView {
        private let edges: NotifEdges
        private var observers: [NSObjectProtocol] = []
        init(_ edges: NotifEdges) { self.edges = edges; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let scroll = enclosingScrollView, observers.isEmpty else { return }
            scroll.contentView.postsBoundsChangedNotifications = true
            scroll.contentView.postsFrameChangedNotifications = true
            scroll.documentView?.postsFrameChangedNotifications = true
            func watch(_ name: Notification.Name, _ object: Any?) {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in self?.read() })
            }
            watch(NSView.boundsDidChangeNotification, scroll.contentView)
            watch(NSView.frameDidChangeNotification, scroll.contentView)
            watch(NSView.frameDidChangeNotification, scroll.documentView)
            read()
        }
        override func layout() { super.layout(); read() }
        func read() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = enclosingScrollView, let content = scroll.documentView else { return }
                let y = scroll.contentView.bounds.origin.y
                let above = y > 2, below = y < content.frame.height - scroll.contentView.bounds.height - 2
                if edges.above != above { edges.above = above }
                if edges.below != below { edges.below = below }
            }
        }
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}

struct NotifColumn: View {
    @ObservedObject var model: IslandModel
    @StateObject private var edges = NotifEdges()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Notifications")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                if !model.notifs.isEmpty {
                    Button(tr("Tout effacer")) { model.clearNotifs() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.4))
                }
            }
            if model.notifs.isEmpty {
                Text(tr("Rien de neuf")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { list in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(model.notifs) { entry in
                            NotifRow(model: model, entry: entry) {
                                // Le temps que la ligne ait grandi, puis on descend jusqu'à « Répondre ».
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    withAnimation(Theme.open) { list.scrollTo(entry.id, anchor: .bottom) }
                                }
                            }
                        }
                    }
                    .background(EdgeSpy(edges: edges))
                }
                // Dégradés noirs sur les bords, selon le défilement : les mêmes que dans « À suivre ».
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Tokens.fadeTop).allowsHitTesting(false)
                        .opacity(edges.above ? 1 : 0)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Tokens.fadeBottom).allowsHitTesting(false)
                        .opacity(edges.below ? 1 : 0)
                }
                .animation(.easeInOut(duration: 0.2), value: edges.above)
                .animation(.easeInOut(duration: 0.2), value: edges.below)
                }
            }
        }
    }
}

/// L'app du Mac qui porte le nom de celle du téléphone (« WhatsApp », « Beeper » → « Beeper Desktop »), si elle est installée.
private enum SameApp {
    private static var known: [String: URL] = [:]

    static func url(_ name: String) -> URL? {
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        guard wanted.count > 1 else { return nil }
        if let url = known[wanted] { return url }
        let folders = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
        let apps = folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".app") }
                .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
        }
        func called(_ url: URL) -> String {
            url.deletingPathExtension().lastPathComponent.lowercased().replacingOccurrences(of: "\u{200E}", with: "")
        }
        let url = apps.first { called($0) == wanted } ?? apps.first { called($0).hasPrefix(wanted + " ") }
        if let url { known[wanted] = url }
        return url
    }
}

private struct NotifRow: View {
    @ObservedObject var model: IslandModel
    let entry: NotifEntry
    /// La ligne vient de s'ouvrir ou de s'allonger : la liste montre son bas.
    let reveal: () -> Void
    @StateObject private var state = RowState()
    @FocusState private var typing: Bool

    final class RowState: ObservableObject {
        @Published var open = false
        @Published var text = ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Group {
                    if let icon = entry.icon {
                        Image(nsImage: icon).resizable().scaledToFit()
                    } else {
                        Image(systemName: "bell.fill").font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white.opacity(0.12))
                    }
                }
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(entry.conv).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(entry.at, style: .time).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.35))
                    }
                    if !entry.app.isEmpty, entry.app.lowercased() != entry.conv.lowercased() {
                        Text(entry.app).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                    }
                    if !state.open { MessageLines(lines: entry.lines, fits: 2, size: 11) }
                    ForEach(Array((state.open ? entry.lines : []).enumerated()), id: \.offset) { _, line in
                        (Text(line.from.isEmpty ? "" : line.from + "  ").foregroundColor(.white.opacity(0.9)).fontWeight(.medium)
                            + Text(line.text).foregroundColor(.white.opacity(0.6)))
                            .font(.system(size: 11)).lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Button { model.removeNotif(entry) } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                        .frame(width: 18, height: 18).background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain).help(tr("Effacer"))
            }
            if state.open, let app = SameApp.url(entry.app) {
                Button {
                    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                } label: {
                    HStack(spacing: 5) {
                        Text(tr("Ouvrir dans") + " " + entry.app).lineLimit(1)
                        Image(systemName: "arrow.up.forward").font(.system(size: 8.5, weight: .bold))
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity).frame(height: 26)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if state.open, entry.replyKey != nil {
                HStack(spacing: 6) {
                    TextField(tr("Répondre"), text: $state.text)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white)
                        .focused($typing)
                        .onSubmit(send)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Button(action: send) {
                        Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 28, height: 28).background(Color.white.opacity(state.text.isEmpty ? 0.35 : 1), in: Circle())
                    }.buttonStyle(.plain)
                }
                // Un clic à côté des lettres reste dans le champ : il refermait la ligne.
                .contentShape(Rectangle())
                .onTapGesture { typing = true }
            }
        }
        .padding(9)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(Theme.open) { state.open.toggle() }
            if state.open { reveal() }
        }
        .onChange(of: entry.lines.count) { _, _ in if state.open { reveal() } }
        .onChange(of: state.text) { _, text in model.replying = typing || !text.isEmpty }
        .onChange(of: typing) { _, on in model.replying = on || !state.text.isEmpty }
        .onDisappear { if typing || !state.text.isEmpty { model.replying = false } }
        .onAppear {
            guard model.notifFocus == entry.id else { return }
            model.notifFocus = nil
            state.open = true
            reveal()
        }
    }

    private func send() {
        model.reply(entry, state.text)
        state.text = ""
    }
}
