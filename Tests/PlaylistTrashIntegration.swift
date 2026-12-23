import AppKit

extension DropIntegration {
    @MainActor static func checkPlaylistTrash(_ player: PlayerController, _ fixture: URL) {
        let fm = FileManager.default, library = player.library
        let folder = fixture.deletingLastPathComponent()
        let movie = folder.appendingPathComponent("Lzn-trash-\(UUID()).mp4")
        let second = folder.appendingPathComponent("Lzn-other-\(UUID()).mp4")
        let link = folder.appendingPathComponent("Lzn-link.mp4")
        try! fm.copyItem(at: fixture, to: movie)
        try! fm.copyItem(at: fixture, to: second)
        try! fm.createSymbolicLink(at: link, withDestinationURL: movie)
        precondition(PlaylistTrashRequest(link) == nil && PlaylistTrashRequest(folder) == nil)
        let untouched = MotThumbnail.fileVersion(fixture)
        player.open([movie, second, fixture])
        wait("Trash fixture failed to load") { player.active == movie && player.loaded }
        player.pause(true)
        player.duplicateTab()
        player.perform(.rotate)
        // Removing another row in list-only mode must leave both files in place.
        player.ui.playlist.onRemove?(2)
        precondition(library.items == [movie, second] && MotThumbnail.fileVersion(fixture) == untouched)
        let stale = PlaylistTrashRequest(second)!
        try! Data("replacement".utf8).write(to: second, options: .atomic)
        precondition(player.trashPlaylistSource(stale) == nil && fm.fileExists(atPath: second.path))
        try! fm.removeItem(at: second)
        try! fm.copyItem(at: fixture, to: second)
        let request = PlaylistTrashRequest(movie)!
        player.markerExportSource = movie
        player.ui.toast.isHidden = true
        player.ui.playlist.onTrash?(request)
        precondition(player.window.attachedSheet == nil && !player.ui.toast.isHidden)
        precondition(fm.fileExists(atPath: movie.path) && library.items.contains(movie))
        player.markerExportSource = nil
        player.rotationSaves.insert(movie)
        precondition(player.trashPlaylistSource(request) == nil)
        player.rotationSaves.remove(movie)
        precondition(player.videoRotation?.degrees == 90 && player.tabs.count == 2 && player.paused)
        library.move(from: 0, to: 1)
        player.ui.playlist.refresh(library)
        // Exercise the real macOS Trash on unique copies only. Return each
        // item to the disposable test directory before making assertions.
        func trashAndRestore(_ source: URL, action: () -> URL?) {
            player.ui.toast.isHidden = true
            let moved = action()!
            let absent = !fm.fileExists(atPath: source.path)
            try! fm.moveItem(at: moved, to: source)
            precondition(absent && fm.contentsEqual(atPath: source.path, andPath: fixture.path))
            precondition(player.window.attachedSheet == nil && player.ui.toast.isHidden)
        }
        trashAndRestore(movie) { player.trashPlaylistSource(request) }
        wait("Surviving file did not load") { player.loaded && player.active == second }
        precondition(library.items == [second] && player.tabs.map(\.file) == [second])
        precondition(player.rotationSaves.isEmpty && !library.recent.contains(movie))
        trashAndRestore(second) { player.trashPlaylistSource(PlaylistTrashRequest(second)) }
        precondition(library.items.isEmpty && player.active == nil && player.tabs.isEmpty)
        precondition(MotThumbnail.fileVersion(fixture) == untouched)
        print("Playlist trash passed: no prompts, list only, replacement, symlink, export, rotation, reorder, tabs, recovery and last file")
    }
}
