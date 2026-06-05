import Foundation

/// Shell 命令执行器
///
/// 封装 Process 调用，提供同步执行 shell 命令并获取输出的能力。
/// 用于执行 pgrep、ps、lsof 等进程扫描命令。
///
/// - author: Claude
/// - date: 2026-06-05
struct ShellExecutor {

    /// 执行 shell 命令并返回标准输出
    static func execute(_ command: String) -> String {
        let process = Process()
        let pipe = Pipe()

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return output
        } catch {
            return ""
        }
    }

    /// 执行 shell 命令并返回按行分割的输出数组
    static func executeLines(_ command: String) -> [String] {
        let output = execute(command)
        guard !output.isEmpty else { return [] }
        return output.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
