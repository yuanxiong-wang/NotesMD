import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum ProcessRunner {
    struct TimeoutError: Error {}
    struct LaunchError: Error {
        let message: String
    }

    private final class Buffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    @discardableResult
    static func run(_ executable: String, arguments: [String], timeout: TimeInterval) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        let outBox = Buffer()
        let errBox = Buffer()
        let drains = DispatchGroup()
        drain(stdout.fileHandleForReading, into: outBox, group: drains)
        drain(stderr.fileHandleForReading, into: errBox, group: drains)

        do {
            try process.run()
        } catch {
            try? stdout.fileHandleForWriting.close()
            try? stderr.fileHandleForWriting.close()
            drains.wait()
            throw LaunchError(message: error.localizedDescription)
        }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 1) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 1)
            }
            drains.wait()
            throw TimeoutError()
        }
        drains.wait()

        let output = String(data: outBox.value, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            let err = String(data: errBox.value, encoding: .utf8) ?? ""
            let message = err.isEmpty ? output : err
            throw LaunchError(message: stripSingleTrailingNewline(message))
        }
        return stripSingleTrailingNewline(output)
    }

    static func osascript(_ source: String, timeout: TimeInterval = 8) throws -> String {
        try run("/usr/bin/osascript", arguments: ["-e", source], timeout: timeout)
    }

    static func osascriptFile(_ url: URL, timeout: TimeInterval = 12) throws -> String {
        try run("/usr/bin/osascript", arguments: [url.path], timeout: timeout)
    }

    /// `osascript` appends one trailing newline. Keep the rest of the payload intact.
    static func stripSingleTrailingNewline(_ text: String) -> String {
        if text.hasSuffix("\r\n") {
            return String(text.dropLast(2))
        }
        if text.hasSuffix("\n") || text.hasSuffix("\r") {
            return String(text.dropLast())
        }
        return text
    }

    private static func drain(_ handle: FileHandle, into buffer: Buffer, group: DispatchGroup) {
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            while true {
                let chunk = handle.readData(ofLength: 64 * 1024)
                if chunk.isEmpty { break }
                buffer.append(chunk)
            }
            group.leave()
        }
    }
}
