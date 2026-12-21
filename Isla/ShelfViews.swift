import SwiftUI
import AppKit

/// Where a dragged file would go: the island offers both, side by side.
enum DropSide: Equatable {
    case shelf
    case airDrop
}

/// Sits behind the island's views and receives files dragged onto it.
final class IslandDropView: NSView {
    /// The drag moved to this point, or left (nil). Returns whether it can be dropped there.
    var onMove: ((NSPoint?) -> Bool)?
    var onDrop: ((NSPasteboard) -> Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(FileShelf.dropTypes)
    }

    required init?(coder: NSCoder) {
        fatalError("IslandDropView is only made in code")
    }

    private func operation(for drag: NSDraggingInfo) -> NSDragOperation {
        // A drag with a source inside Isla came from the shelf itself.
        guard drag.draggingSource == nil, onMove?(convert(drag.draggingLocation, from: nil)) == true else { return [] }
        let allowed = drag.draggingSourceOperationMask
        for wanted in [NSDragOperation.copy, .generic, .link] where allowed.contains(wanted) {
            return wanted
        }
        return []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        operation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        operation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        _ = onMove?(nil)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender.draggingPasteboard) ?? false
    }
}

/// What the island shows while a file is dragged near it.
struct DropZoneView: View {
    let layout: IslandLayout
    let side: DropSide?
    var offersAirDrop = true

    var body: some View {
        HStack(spacing: 10) {
            target("Shelf", "Keep it here for now", "tray.and.arrow.down.fill", selected: side == .shelf)
            if offersAirDrop {
                target("AirDrop", "Send it right away", "dot.radiowaves.left.and.right", selected: side == .airDrop)
            }
        }
        .frame(height: IslandSizes.panel)
        .padding(.horizontal, 18)
        .padding(.top, layout.contentTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.12), value: side)
    }

    private func target(_ title: String, _ detail: String, _ symbol: String, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(height: 25)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            Text(detail)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(selected ? 0.75 : 0.4))
        }
        .foregroundStyle(Color.white.opacity(selected ? 1 : 0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.white.opacity(selected ? 0.2 : 0.06)))
        .overlay(
            shape.strokeBorder(
                Color.white.opacity(selected ? 0.8 : 0.25),
                style: StrokeStyle(lineWidth: 1.5, dash: selected ? [] : [5, 4])
            )
        )
    }
}

/// The small island when files are on the shelf and nothing else is going on.
struct CompactShelfView: View {
    @ObservedObject var shelf: FileShelf
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            Text(verbatim: "\(shelf.items.count)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// Opens the shelf. Shows how many files are on it.
struct ShelfButton: View {
    @ObservedObject var shelf: FileShelf
    let isOpen: Bool
    var size: CGFloat = 13
    var frameSize: CGFloat = 30
    let action: () -> Void

    var body: some View {
        IslandIconButton(
            systemName: shelf.items.isEmpty ? "tray" : "tray.full.fill",
            size: size,
            color: Color.white.opacity(isOpen ? 1 : (shelf.items.isEmpty ? 0.6 : 0.85)),
            frameSize: frameSize,
            action: action
        )
        .help(shelf.items.isEmpty ? "File shelf" : "File shelf (\(shelf.items.count))")
    }
}

/// The files on the shelf, ready to be dragged out.
struct ShelfPanel: View {
    @ObservedObject var shelf: FileShelf

    var body: some View {
        HStack(spacing: 10) {
            if shelf.items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Drag files onto the island to keep them here")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if shelf.items.count > 1 {
                            AllFilesTile(shelf: shelf)
                        }
                        ForEach(shelf.items) { item in
                            ShelfTile(shelf: shelf, item: item)
                        }
                    }
                }
                VStack(spacing: 6) {
                    IslandChip(title: "AirDrop", fills: true, action: shelf.airDropAll)
                    IslandChip(title: "Clear", fills: true, action: shelf.clear)
                }
                .frame(width: 76)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: IslandSizes.panel)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}

private struct ShelfTile: View {
    @ObservedObject var shelf: FileShelf
    let item: ShelfItem

    var body: some View {
        TileFrame(name: item.isMissing ? "Not found" : item.name) {
            Image(nsImage: shelf.picture(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .opacity(item.isMissing ? 0.4 : 1)
        .overlay(ShelfDragArea(shelf: shelf, items: [item]))
    }
}

/// Drags everything at once.
private struct AllFilesTile: View {
    @ObservedObject var shelf: FileShelf

    var body: some View {
        TileFrame(name: "All \(shelf.items.count)") {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .overlay(ShelfDragArea(shelf: shelf, items: shelf.items))
    }
}

private struct TileFrame<Picture: View>: View {
    let name: String
    @ViewBuilder let picture: Picture

    @State var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            picture
                .frame(width: 40, height: 40)
            Text(name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(width: 62)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.12 : 0))
        )
        .onHover { hovering = $0 }
    }
}

/// Handles the mouse on a tile: drag it out like a file in the Finder, double-click to open
/// it, right-click for more. SwiftUI's own dragging can only copy files; this lets the Finder
/// move them too, as it does for its own.
private struct ShelfDragArea: NSViewRepresentable {
    let shelf: FileShelf
    let items: [ShelfItem]

    func makeNSView(context: Context) -> ShelfDragView {
        ShelfDragView()
    }

    func updateNSView(_ view: ShelfDragView, context: Context) {
        view.shelf = shelf
        view.items = items
        view.toolTip = items.count == 1 ? items[0].name : "Drag all \(items.count) files"
    }
}

final class ShelfDragView: NSView {
    weak var shelf: FileShelf?
    var items: [ShelfItem] = []
    private var pressed: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressed = event
        if event.clickCount == 2 {
            openFiles()
        }
    }

    override func mouseUp(with event: NSEvent) {
        pressed = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed, let shelf = shelf,
              hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 4 else { return }
        pressed = nil
        shelf.refresh()
        let available = shelf.items.filter { item in !item.isMissing && items.contains { $0.id == item.id } }
        guard !available.isEmpty else { return }
        let center = convert(start.locationInWindow, from: nil)
        let drags = available.enumerated().map { index, item -> NSDraggingItem in
            let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let shift = CGFloat(min(index, 4)) * 5
            drag.setDraggingFrame(
                NSRect(x: center.x - 24 + shift, y: center.y - 24 - shift, width: 48, height: 48),
                contents: shelf.picture(for: item)
            )
            return drag
        }
        beginDraggingSession(with: drags, event: start, source: shelf.startDrag(available.map { $0.id }))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add(items.count == 1 ? "Open" : "Open All", #selector(openFiles))
        add("Show in Finder", #selector(showInFinder))
        add("AirDrop…", #selector(airDrop))
        menu.addItem(NSMenuItem.separator())
        add("Remove from Shelf", #selector(removeFromShelf))
        return menu
    }

    private var urls: [URL] { items.filter { !$0.isMissing }.map { $0.url } }

    @objc private func openFiles() {
        urls.forEach { NSWorkspace.shared.open($0) }
    }

    @objc private func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func airDrop() {
        FileShelf.airDrop(urls)
    }

    @objc private func removeFromShelf() {
        shelf?.remove(items.map { $0.id })
    }
}

/// The shelf's page in Settings.
struct ShelfSettingsPane: View {
    @ObservedObject var shelf: FileShelf
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Drop files on the island", isOn: $settings.shelfEnabled)
                if settings.shelfEnabled {
                    Toggle("Offer AirDrop too", isOn: $settings.shelfOffersAirDrop)
                    Toggle("Keep files on the shelf after dragging them out", isOn: $settings.shelfKeepsFiles)
                    Toggle("Always copy files dragged to a folder", isOn: $settings.shelfAlwaysCopies)
                    Toggle("Show the shelf in the small island when nothing plays", isOn: $settings.shelfInSmallIsland)
                }
            } footer: {
                Text("Drag a file to the top middle of the screen and the island opens to take it, or to send it with AirDrop. Later, drag it out wherever you need it. Double-click opens a file and right-click has more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                if shelf.items.isEmpty {
                    Text("Nothing on the shelf.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shelf.items) { item in
                    HStack(spacing: 8) {
                        Image(nsImage: shelf.picture(for: item))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(item.isMissing ? "Not found" : (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button {
                            shelf.remove([item.id])
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove from the shelf")
                    }
                }
                if !shelf.items.isEmpty {
                    Button("Clear Shelf", action: shelf.clear)
                }
            } header: {
                Text("On the shelf")
            } footer: {
                Text(settings.shelfAlwaysCopies
                    ? "The shelf only remembers where your files are. Removing one here never deletes it. Dragging one to a folder copies it and leaves the original where it is."
                    : "The shelf only remembers where your files are. Removing one here never deletes it. Dragging one to a folder works like in the Finder: on the same disk the file moves, and holding Option copies it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { shelf.refresh() }
    }
}
