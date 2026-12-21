import AppKit
import Combine
import QuickLookThumbnailing

/// A file resting on the shelf.
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    /// Isla made this file itself, from something dragged out of an app that had no file for
    /// it yet (a picture on a web page, for example).
    let isCopy: Bool
    /// The file can't be found: deleted, in the Trash, or on a disk that isn't connected.
    var isMissing = false

    var name: String { url.lastPathComponent }
}

/// Files on their way out of the shelf: tells apps what they may do with them, and the shelf
/// what became of them.
final class ShelfDrag: NSObject, NSDraggingSource {
    private weak var shelf: FileShelf?
    private let ids: [UUID]

    init(shelf: FileShelf, ids: [UUID]) {
        self.shelf = shelf
        self.ids = ids
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        guard context == .outsideApplication else { return [] }
        return shelf?.alwaysCopies == true ? [.copy] : [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        shelf?.dragEnded(ids, accepted: operation != [])
    }
}

/// Files dropped on the island, kept at hand until they're dragged somewhere else.
///
/// The shelf only remembers where a file is; it doesn't copy or move it, and taking a file off
/// the shelf leaves it where it was. It follows files that are moved or renamed.
final class FileShelf: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]

    /// Files stay on the shelf after being dragged out.
    var keepsFiles = false
    /// Files dragged to a folder are copied, even on the same disk.
    var alwaysCopies = false
    /// A drag that started on the shelf, so the island doesn't offer to take it back.
    private(set) var isDraggingOut = false
    /// Kept until the drag ends: the island, and the tile that was dragged, can close first.
    private var drag: ShelfDrag?

    private struct Saved: Codable {
        let id: UUID
        let bookmark: Data
        let path: String
        let isCopy: Bool
    }

    private var bookmarks: [UUID: Data] = [:]
    private let folder: URL
    private let promiseQueue = OperationQueue()

    private var listURL: URL { folder.appendingPathComponent("shelf.json") }

    /// `folder` replaces the usual place, for the README pictures.
    init(folder: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.folder = folder ?? support.appendingPathComponent("Isla", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        load()
        clearLeftoverCopies()
    }

    // MARK: - Adding and removing

    /// Puts files on the shelf. One that's already there isn't added twice.
    func add(_ urls: [URL], isCopy: Bool = false) {
        for url in urls {
            let url = url.standardizedFileURL
            guard !items.contains(where: { $0.url.standardizedFileURL == url }),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            let item = ShelfItem(id: UUID(), url: url, isCopy: isCopy)
            bookmarks[item.id] = try? url.bookmarkData()
            items.append(item)
            loadThumbnail(for: item)
        }
        save()
    }

    /// Takes files off the shelf. The files stay where they are; only the copies Isla made
    /// itself go to the Trash.
    func remove(_ ids: [UUID]) {
        for item in items where ids.contains(item.id) {
            if item.isCopy && item.url.path.hasPrefix(folder.path) && FileManager.default.fileExists(atPath: item.url.path) {
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                removeIfEmpty(item.url.deletingLastPathComponent())
            }
            bookmarks[item.id] = nil
            thumbnails[item.id] = nil
        }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    func clear() {
        remove(items.map { $0.id })
    }

    private func removeIfEmpty(_ url: URL) {
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path), contents.isEmpty {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Copies Isla made that aren't on the shelf anymore (sent with AirDrop, for example) go to
    /// the Trash the next time Isla opens.
    private func clearLeftoverCopies() {
        let copies = folder.appendingPathComponent("Shelf", isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil) else { return }
        for url in folders where !items.contains(where: { $0.url.path.contains(url.lastPathComponent) }) {
            removeIfEmpty(url)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }

    /// Finds files that were moved or renamed, and notices the ones that are gone.
    func refresh() {
        var updated = items
        for index in updated.indices {
            if let bookmark = bookmarks[updated[index].id] {
                var isStale = false
                if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale) {
                    updated[index].url = url.standardizedFileURL
                    if isStale, let fresh = try? url.bookmarkData() {
                        bookmarks[updated[index].id] = fresh
                    }
                }
            }
            let path = updated[index].url.path
            updated[index].isMissing = !FileManager.default.fileExists(atPath: path) || path.contains("/.Trash/")
        }
        if updated != items {
            items = updated
            save()
        }
    }

    // MARK: - Reading what's dropped

    private static let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static var dropTypes: [NSPasteboard.PasteboardType] { [.fileURL] + promiseTypes }

    /// Whether a drag carries files, or things an app can turn into files.
    static func holdsFiles(_ board: NSPasteboard) -> Bool {
        guard let types = board.types else { return false }
        return !Set(types).isDisjoint(with: dropTypes)
    }

    /// Hands over the dropped files. Files that an app still has to write arrive a moment
    /// later, in Isla's own folder. Returns false when there's nothing to take.
    func read(_ board: NSPasteboard, completion: @escaping (_ urls: [URL], _ areCopies: Bool) -> Void) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            completion(urls, false)
            return true
        }
        guard let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
              !promises.isEmpty else { return false }
        let destination = folder.appendingPathComponent("Shelf/\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)) != nil else { return false }
        var received: [URL] = []
        var waiting = promises.count
        for promise in promises {
            promise.receivePromisedFiles(atDestination: destination, options: [:], operationQueue: promiseQueue) { url, error in
                DispatchQueue.main.async {
                    if error == nil { received.append(url) }
                    waiting -= 1
                    if waiting == 0 && !received.isEmpty {
                        completion(received, true)
                    }
                }
            }
        }
        return true
    }

    // MARK: - Dragging out

    /// Starts keeping track of these files being dragged away. The result is the drag's source.
    func startDrag(_ ids: [UUID]) -> ShelfDrag {
        let drag = ShelfDrag(shelf: self, ids: ids)
        self.drag = drag
        isDraggingOut = true
        return drag
    }

    func dragEnded(_ ids: [UUID], accepted: Bool) {
        isDraggingOut = false
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isDraggingOut else { return }
            self.drag = nil
        }
        if accepted && !keepsFiles {
            remove(ids)
        } else {
            refresh()
        }
    }

    // MARK: - AirDrop

    @discardableResult
    static func airDrop(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return false
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
        return true
    }

    func airDropAll() {
        FileShelf.airDrop(items.filter { !$0.isMissing }.map { $0.url })
    }

    // MARK: - Pictures

    /// A preview of the file's content, or its icon until that's ready.
    func picture(for item: ShelfItem) -> NSImage {
        thumbnails[item.id] ?? NSWorkspace.shared.icon(forFile: item.url.path)
    }

    private func loadThumbnail(for item: ShelfItem) {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: 64, height: 64),
            scale: 2,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
            guard let image = result?.nsImage else { return }
            DispatchQueue.main.async {
                guard let self = self, self.items.contains(where: { $0.id == item.id }) else { return }
                self.thumbnails[item.id] = image
            }
        }
    }

    // MARK: - Saving

    private func save() {
        let saved = items.map { Saved(id: $0.id, bookmark: bookmarks[$0.id] ?? Data(), path: $0.url.path, isCopy: $0.isCopy) }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: listURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: listURL),
              let saved = try? JSONDecoder().decode([Saved].self, from: data) else { return }
        items = saved.map { ShelfItem(id: $0.id, url: URL(fileURLWithPath: $0.path), isCopy: $0.isCopy) }
        for entry in saved where !entry.bookmark.isEmpty {
            bookmarks[entry.id] = entry.bookmark
        }
        refresh()
        for item in items where !item.isMissing {
            loadThumbnail(for: item)
        }
    }
}
