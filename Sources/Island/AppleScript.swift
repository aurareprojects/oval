import Foundation

/// Lance un AppleScript hors du fil de l'interface.
/// Les textes venus du téléphone passent UNIQUEMENT par `arguments` (`argv` dans
/// le script), jamais collés dans le code : sinon on pourrait y injecter des ordres.
enum AppleScript {
    private static let queue = DispatchQueue(label: "island.applescript")

    static func run(_ source: String, _ arguments: [String] = [], then: @escaping (String?) -> Void = { _ in }) {
        queue.async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source] + arguments
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var output: String?
            if (try? process.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
                }
            }
            DispatchQueue.main.async { then(output) }
        }
    }
}
