import Foundation

/// Des écouteurs Bluetooth branchés à ce Mac, avec leur batterie (`nil` : le Mac ne la connaît pas).
/// macOS ne donne ça qu'à `system_profiler` : on l'interroge de temps en temps, en arrière-plan, jamais à l'écran.
struct Earbuds: Equatable {
    var name: String
    var left: Int?, right: Int?, box: Int?, level: Int?

    /// Le premier appareil audio branché (écouteurs, casque), ou `nil`.
    static func read(_ done: @escaping (Earbuds?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var found: Earbuds?
            if (try? process.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                found = parse(data)
            }
            DispatchQueue.main.async { done(found) }
        }
    }

    static func parse(_ data: Data) -> Earbuds? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["SPBluetoothDataType"] as? [[String: Any]],
              let connected = list.first?["device_connected"] as? [[String: Any]] else { return nil }
        for entry in connected {
            for (name, value) in entry {
                guard let device = value as? [String: Any], let kind = device["device_minorType"] as? String,
                      ["headphones", "headset", "handsfree", "speaker"].contains(kind.lowercased()), kind.lowercased() != "speaker" else { continue }
                func percent(_ key: String) -> Int? { Int((device[key] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
                return Earbuds(name: name, left: percent("device_batteryLevelLeft"), right: percent("device_batteryLevelRight"),
                               box: percent("device_batteryLevelCase"), level: percent("device_batteryLevelMain"))
            }
        }
        return nil
    }
}
