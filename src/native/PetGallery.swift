import SwiftUI

/// One selection across built-ins, packages and loose models.
struct PetGallery: View {
    @ObservedObject var app: AppDelegate
    let accent: Color
    @State private var page = 0
    @Environment(\.colorScheme) private var scheme
    private let pageSize = 6

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let model: InstalledPet?
        var builtIn: Bool { id.hasPrefix("@") }
    }

    private var entries: [Entry] {
        var items = [Entry(id:"@cat", title:app.text(.catTitle), model:nil),
                     Entry(id:"@bird", title:app.text(.birdTitle), model:nil)]
        for file in app.packFiles {
            items.append(Entry(id:file.lastPathComponent, title:file.deletingPathExtension().lastPathComponent, model:nil))
        }
        if let pack = app.pack, !items.contains(where: { $0.id == pack.key }) {
            items.append(Entry(id:pack.key, title:pack.name, model:nil))
        }
        for pet in app.pets {
            items.append(Entry(id:pet.id, title:(pet.name as NSString).deletingPathExtension, model:pet))
        }
        return items
    }

    private func revealSelection() {
        if let i = entries.firstIndex(where: { $0.id == app.selectedKey }) { page = i / pageSize }
        else { page = 0 }
    }

    private func card(_ entry: Entry) -> some View {
        let selected = app.selectedKey == entry.id
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let tint = scheme == .dark ? Color.mint : accent
        let image = entry.model.flatMap { NSImage(data:$0.thumbnail) } ?? app.packIcons[entry.id]
        let kind = entry.model != nil ? "GLB" : app.text(entry.builtIn ? .builtin : .packKind)
        return Button {
            Task {
                if entry.model != nil { await app.selectPet(entry.id) }
                else if !selected { await app.choosePack(entry.id) }
            }
        } label: {
            VStack(spacing: 1) {
                Group {
                    if let image {
                        Image(nsImage:image).resizable().scaledToFit()
                    } else {
                        Image(systemName:"shippingbox.fill").font(.system(size:26))
                            .foregroundStyle(tint.opacity(0.8))
                    }
                }.frame(height:54)
                Text(verbatim:entry.title).font(.system(size:12,weight:.medium))
                    .lineLimit(1).truncationMode(.middle)
                Text(verbatim:kind).font(.system(size:10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal,6).padding(.vertical,6).frame(maxWidth:.infinity)
            .background(selected ? tint.opacity(0.11) : Color.primary.opacity(0.05),in:shape)
            .overlay(shape.strokeBorder(selected ? tint : .clear,lineWidth:1.6))
            .overlay(alignment:.topTrailing) {
                if selected {
                    Image(systemName:"checkmark.circle.fill").font(.system(size:13,weight:.medium))
                        .symbolRenderingMode(.palette).foregroundStyle(.white,accent).padding(5)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(entry.model?.name ?? entry.title)
        .accessibilityLabel(entry.title + " · " + kind)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if let pet = entry.model {
                Button(app.text(.removeModel),role:.destructive) { Task { await app.removePet(pet.id) } }
            }
        }
    }

    var body: some View {
        let all = entries
        let pages = (all.count + pageSize - 1) / pageSize
        let current = min(page,pages-1)
        VStack(spacing:10) {
            HStack(spacing:8) {
                Text(app.text(.pets)).fontWeight(.semibold)
                Text("\(all.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                if pages > 1 {
                    Button { page = current-1 } label: { Image(systemName:"chevron.left") }
                        .disabled(current==0).accessibilityLabel(app.text(.previous))
                    Text("\(current+1) / \(pages)").font(.caption.monospacedDigit())
                    Button { page = current+1 } label: { Image(systemName:"chevron.right") }
                        .disabled(current==pages-1).accessibilityLabel(app.text(.next))
                    Spacer()
                }
                Menu {
                    Button(app.text(.importPack),action:app.pickPack)
                    Button(app.text(.chooseFiles),action:app.chooseFiles)
                    Divider()
                    Button(app.text(.openPacks)) {
                        app.popover.performClose(nil)
                        NSWorkspace.shared.open(app.library.packs)
                    }
                } label: { Label(app.text(.add),systemImage:"plus") }
                .menuStyle(.borderlessButton).fixedSize()
            }.buttonStyle(.borderless)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) {
                ForEach(all.dropFirst(current*pageSize).prefix(pageSize)) { card($0) }
            }
        }
        .onAppear(perform:revealSelection)
        .onChange(of: app.selectedKey) { _ in revealSelection() }
        .onChange(of: all.map(\.id)) { _ in revealSelection() }
    }
}
