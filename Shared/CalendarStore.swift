import Foundation
import Dispatch
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Each app/extension process opens the same stable lock file. The JSON is
/// atomically replaced, so locking the JSON inode itself would be unsafe.
struct CalendarStore: Sendable {
    let folder: URL
    var file: URL { folder.appendingPathComponent("calendar-v1.json") }

    #if os(macOS)
    static func shared() throws -> CalendarStore {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "LeafturnGroup") as? String,
              !id.contains("$"), !id.hasPrefix("."), !id.isEmpty,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else {
            throw WidgetProblem.unavailable
        }
        return CalendarStore(folder: container.appendingPathComponent("Leafturn", isDirectory: true))
    }
    #endif

    func read() throws -> WidgetState {
        try locked(exclusive: false) { try load() }
    }

    @discardableResult
    func change(_ mutation: (inout WidgetState) throws -> Void) throws -> WidgetState {
        try locked(exclusive: true) {
            let initial = try load()
            var result = initial
            try mutation(&result)
            try result.validate()
            if result != initial {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let data = try encoder.encode(result)
                // Validate the exact next bytes before touching a previous format.
                let roundTrip = try JSONDecoder().decode(WidgetState.self, from: data)
                guard roundTrip == result else { throw WidgetProblem.invalidState }
                if FileManager.default.fileExists(atPath: file.path) {
                    let original = try Data(contentsOf: file)
                    let header = try JSONDecoder().decode(VersionHeader.self, from: original)
                    if header.ledger.version == 1 {
                        let backup = folder.appendingPathComponent("before-currencies-v1.json")
                        if FileManager.default.fileExists(atPath: backup.path) {
                            guard try Data(contentsOf: backup) == original else { throw LedgerError.changedFile }
                        } else {
                            try original.write(to: backup, options: .withoutOverwriting)
                        }
                    }
                }
                try data.write(to: file, options: .atomic)
            }
            return result
        }
    }

    private struct VersionHeader: Decodable {
        struct Header: Decodable { let version: Int }
        let ledger: Header
    }

    private func load() throws -> WidgetState {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return WidgetState()
        }
        do {
            let state = try JSONDecoder().decode(WidgetState.self, from: data)
            try state.validate()
            return state
        } catch {
            throw WidgetProblem.invalidState
        }
    }

    func locked<T>(exclusive: Bool, body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = folder.appendingPathComponent("calendar.lock")
        let descriptor = lock.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        }
        guard descriptor >= 0 else { throw WidgetProblem.unavailable }
        defer { _ = close(descriptor) }
        let deadline = DispatchTime.now() + .milliseconds(800)
        let operation = (exclusive ? LOCK_EX : LOCK_SH) | LOCK_NB
        while flock(descriptor, operation) != 0 {
            let reason = errno
            guard reason == EWOULDBLOCK || reason == EINTR else { throw WidgetProblem.unavailable }
            guard DispatchTime.now() < deadline else { throw WidgetProblem.busy }
            usleep(5_000)
        }
        defer { _ = flock(descriptor, LOCK_UN) }
        return try body()
    }
}
