import CoreServices
import Foundation

#if os(macOS)
/// Watches a notes directory, including every subfolder, for changes made
/// outside Inkdown. The watcher reports a debounced change on the main queue;
/// Workspace then reconciles the on-disk library without touching the note the
/// user is currently typing in.
public final class NotesFolderWatcher: @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "com.inkdown.notes-watcher")
    private var stream: FSEventStreamRef?
    private var debounce: DispatchWorkItem?
    private let onChange: @Sendable () -> Void

    public init(folderURL: URL, onChange: @escaping @Sendable () -> Void) {
        self.url = folderURL
        self.onChange = onChange
    }

    deinit {
        cancel()
    }

    public func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let paths = [url.path] as CFArray
        let flags = UInt32(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
                | kFSEventStreamCreateFlagIgnoreSelf
        )
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, eventCount, _, _, _ in
                guard eventCount > 0, let info else { return }
                let watcher = Unmanaged<NotesFolderWatcher>
                    .fromOpaque(info)
                    .takeUnretainedValue()
                watcher.schedule()
            },
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.25,
            flags
        ) else { return }

        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        self.stream = stream
    }

    public func cancel() {
        debounce?.cancel()
        debounce = nil
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
    }

    private func schedule() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                self.onChange()
            }
        }
        debounce = work
        queue.asyncAfter(deadline: .now() + 0.65, execute: work)
    }
}
#endif
