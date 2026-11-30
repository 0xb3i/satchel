import Foundation

struct ProcessResult: Sendable {
    var exitCode: Int32
    var stdout: String
    var stderr: String

    var succeeded: Bool { exitCode == 0 }

    /// 失败时给用户看的一行说明：优先取 fatal:/error: 开头的行。
    var errorSummary: String {
        let lines = (stderr + "\n" + stdout)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if let line = lines.first(where: { $0.hasPrefix("fatal:") || $0.hasPrefix("error:") }) {
            return line
        }
        return lines.last ?? "退出码 \(exitCode)"
    }
}

/// 在后台线程运行子进程并收集输出；超时会终止进程。
enum ProcessRunner {
    static func run(
        _ executable: URL,
        _ arguments: [String],
        in directory: URL? = nil,
        environment: [String: String] = [:],
        timeout: TimeInterval = 60
    ) async -> ProcessResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(executable, arguments, in: directory, environment: environment, timeout: timeout))
            }
        }
    }

    private final class Box: @unchecked Sendable {
        var stderr = Data()
        var timedOut = false
    }

    private static func runBlocking(
        _ executable: URL,
        _ arguments: [String],
        in directory: URL?,
        environment: [String: String],
        timeout: TimeInterval
    ) -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }

        // 从访达启动的 GUI 应用 PATH 很短，补上 Homebrew 路径，git 的凭据助手（如 gh）才找得到。
        var env = ProcessInfo.processInfo.environment
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + basePath
        env.merge(environment) { _, new in new }
        process.environment = env

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ProcessResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
        }

        let box = Box()
        let killer = DispatchWorkItem {
            guard process.isRunning else { return }
            box.timedOut = true
            process.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

        // 两路输出并行读完，避免某一路写满管道缓冲后互相卡死。
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            box.stderr = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let stdoutData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        killer.cancel()

        let stderrText = box.timedOut
            ? "超时（\(Int(timeout)) 秒）未完成，已中止"
            : String(decoding: box.stderr, as: UTF8.self)
        return ProcessResult(
            exitCode: box.timedOut ? -2 : process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: stderrText
        )
    }
}
