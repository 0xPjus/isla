import Foundation

/// Reads AirPods (and other headphone) battery levels from `system_profiler`, the same
/// data the Bluetooth menu shows. It takes about a second, so it runs in the background.
enum BluetoothBattery {
    static func fetch(deviceName: String, completion: @escaping (BatteryLevels?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let levels = read(deviceName: deviceName)
            DispatchQueue.main.async {
                completion(levels)
            }
        }
    }

    private static func read(deviceName: String) -> BatteryLevels? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        // Read before waiting, otherwise a full pipe could block the process.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(data, deviceName: deviceName)
    }

    static func parse(_ data: Data, deviceName: String) -> BatteryLevels? {
        guard let root = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }

        var devices: [(name: String, properties: [String: Any])] = []
        for controller in controllers {
            guard let connected = controller["device_connected"] as? [[String: Any]] else { continue }
            for entry in connected {
                for (name, value) in entry {
                    if let properties = value as? [String: Any] {
                        devices.append((name: name, properties: properties))
                    }
                }
            }
        }

        let target = normalize(deviceName)
        let ordered = devices.sorted { score(normalize($0.name), target) > score(normalize($1.name), target) }
        for device in ordered {
            let levels = levels(from: device.properties)
            if !levels.isEmpty {
                return levels
            }
        }
        return nil
    }

    private static func normalize(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func score(_ name: String, _ target: String) -> Int {
        if name == target { return 3 }
        if !target.isEmpty && (name.contains(target) || target.contains(name)) { return 2 }
        if name.contains("airpods") || name.contains("beats") { return 1 }
        return 0
    }

    /// Keys look like "device_batteryLevelLeft": "85%".
    private static func levels(from properties: [String: Any]) -> BatteryLevels {
        var result = BatteryLevels()
        for (key, value) in properties {
            let lower = key.lowercased()
            guard lower.contains("batterylevel"), let percent = percentValue(value) else { continue }
            if lower.hasSuffix("left") {
                result.left = percent
            } else if lower.hasSuffix("right") {
                result.right = percent
            } else if lower.hasSuffix("case") {
                result.caseLevel = percent
            } else {
                result.main = percent
            }
        }
        return result
    }

    private static func percentValue(_ value: Any) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let text = value as? String {
            let digits = text.filter { $0.isASCII && $0.isNumber }
            return Int(digits)
        }
        return nil
    }
}
