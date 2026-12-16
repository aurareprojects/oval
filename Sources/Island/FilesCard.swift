import SwiftUI

/// La pilule en mode « fichiers » : on glisse un fichier dessus, il part vers le téléphone branché ;
/// un fichier envoyé par le téléphone s'y montre aussi. Trois états : déposer, en cours, fini.
struct FilesCard: View {
    @ObservedObject var model: IslandModel
    /// La marge du lecteur : la vignette tombe à la même place que la pochette.
    let side: CGFloat

    var body: some View {
        Group {
            if model.dropActive { drop }
            else if let t = model.transfer { progress(t) }
            else if let note = model.fileNote { message(note) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, model.dropActive ? 22 : side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Déposer

    @ViewBuilder private var drop: some View {
        if model.phones.count > 1 { chooser } else { single }
    }

    /// Plusieurs téléphones : une colonne chacun, celle sous le fichier s'allume (le Mac décide d'après la position).
    private var chooser: some View {
        VStack(spacing: 10) {
            Text(tr("Déposer sur un téléphone")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(Array(model.phones.enumerated()), id: \.element.id) { index, phone in
                    let on = model.dropIndex == index
                    VStack(spacing: 8) {
                        Image(systemName: on ? "arrow.down.doc.fill" : "iphone").font(.system(size: 24))
                            .symbolRenderingMode(.hierarchical)
                        Text(phone.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(on ? 0.22 : 0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(on ? 0.9 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: on ? [] : [6, 5])))
                    .animation(.easeOut(duration: 0.12), value: on)
                }
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var single: some View {
        let none = model.phones.isEmpty
        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08))
                Image(systemName: none ? "iphone.slash" : "arrow.down.doc.fill").font(.system(size: 26, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
            }
            .frame(width: 60, height: 60)
            Text(none ? tr("Aucun téléphone branché") : tr("Déposer pour envoyer")).font(.system(size: 15, weight: .semibold))
            if !none { PhoneChips(names: model.phones.map(\.name)) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).padding(8))
    }

    // MARK: En cours / fini

    private func progress(_ t: Transfer) -> some View {
        let done = t.state == .done, failed = t.state == .failed
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                FileIcon(url: t.url, name: t.name).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 5) {
                        Image(systemName: done ? "checkmark.circle.fill" : failed ? "exclamationmark.circle.fill" : (t.direction == .out ? "arrow.up.circle" : "arrow.down.circle"))
                            .foregroundStyle(done ? Color.green : failed ? .red : .white.opacity(0.6))
                        Text(status(t)).foregroundStyle(.secondary).lineLimit(1)
                        if let end = t.closesAt {
                            TimelineView(.periodic(from: .now, by: 0.2)) { time in
                                Text("· \(max(Int(end.timeIntervalSince(time.date).rounded(.up)), 1)) s")
                                    .foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }.font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Capsule().fill(.white.opacity(0.14)).frame(height: 5)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill(failed ? Color.red : done ? Color.green : .white)
                            .frame(width: g.size.width * (failed ? 1 : t.fraction))
                            .animation(.smooth(duration: 0.25), value: t.fraction)
                    }
                }
            if t.state == .active {
                Button { model.onCancel?() } label: {
                    Text(tr("Annuler")).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14).frame(height: 24)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }.buttonStyle(.plain)
            } else if t.state == .failed {
                Button { model.onCancel?() } label: {
                    Text(tr("Fermer")).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14).frame(height: 24)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }.buttonStyle(.plain)
            }
            if done, t.direction == .incoming, let url = t.url {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Text(tr("Afficher dans le Finder")).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 24)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }.buttonStyle(.plain)
            }
        }
    }

    private func status(_ t: Transfer) -> String {
        switch (t.state, t.direction) {
        case (.done, .out): return tr("Envoyé à ") + t.phone
        case (.done, .incoming): return tr("Reçu de ") + t.phone
        case (.failed, _): return tr("N'est pas arrivé")
        case (.active, .out) where t.preparing: return tr("Préparation du dossier…")
        case (.active, .out): return tr("Vers ") + "\(t.phone) · \(Int(t.fraction * 100)) %"
        case (.active, .incoming): return tr("De ") + "\(t.phone) · \(Int(t.fraction * 100)) %"
        }
    }

    private func message(_ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 26, weight: .light))
            Text(text).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
        }
    }
}

/// Les noms des téléphones, en pastilles.
private struct PhoneChips: View {
    let names: [String]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(names, id: \.self) { name in
                HStack(spacing: 5) {
                    Image(systemName: "iphone").font(.system(size: 10))
                    Text(name).lineLimit(1)
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 9).frame(height: 22)
                .background(Capsule().fill(.white.opacity(0.14)))
            }
        }
    }
}

/// L'icône du fichier, comme dans le Finder (sa vignette si c'est une image, sinon l'icône de son type).
struct FileIcon: View {
    let url: URL?
    let name: String
    var body: some View {
        Image(nsImage: icon)
            .resizable().interpolation(.high).scaledToFit()
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }
    private var icon: NSImage {
        if let url, FileManager.default.fileExists(atPath: url.path) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: .data)
    }
}
