import Foundation

struct ShellResult {
    let code: Int32
    let out: String
    let err: String
}

enum Shell {
    @discardableResult
    static func run(_ launchPath: String, _ args: [String], cwd: URL? = nil) throws -> ShellResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        try p.run()
        p.waitUntilExit()
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return ShellResult(code: p.terminationStatus, out: out, err: err)
    }

    static func which(_ name: String) -> String? {
        guard let r = try? run("/usr/bin/env", ["which", name]), r.code == 0 else { return nil }
        let path = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    static func runLogged(_ launchPath: String, _ args: [String], onLine: @escaping (String) -> Void) throws -> ShellResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let outPipe = Pipe(); let errPipe = Pipe()
        p.standardOutput = outPipe; p.standardError = errPipe
        var out = ""; var err = ""
        let lock = NSLock()
        outPipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData; if data.isEmpty { return }
            if let s = String(data: data, encoding: .utf8) {
                lock.lock(); out += s; lock.unlock()
                s.split(separator: "\n").forEach { onLine(String($0)) }
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData; if data.isEmpty { return }
            if let s = String(data: data, encoding: .utf8) {
                lock.lock(); err += s; lock.unlock()
                s.split(separator: "\n").forEach { onLine(String($0)) }
            }
        }
        try p.run()
        p.waitUntilExit()
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        return ShellResult(code: p.terminationStatus, out: out, err: err)
    }
}

enum DeviceBackend: String {
    case devicectl = "xcrun devicectl"
    case iosDeploy = "ios-deploy"
    case ideviceinstaller = "ideviceinstaller"
    case none = "none"
}

final class DeviceInstaller {
    func availableBackend() -> DeviceBackend {
        if Shell.which("xcrun") != nil {
            // devicectl may exist only on newer Xcode; probe cheaply.
            if let r = try? Shell.run("/usr/bin/xcrun", ["--find", "devicectl"]), r.code == 0 { return .devicectl }
        }
        if Shell.which("ios-deploy") != nil { return .iosDeploy }
        if Shell.which("ideviceinstaller") != nil { return .ideviceinstaller }
        return .none
    }

    func listDevices() -> [ConnectedDevice] {
        switch availableBackend() {
        case .devicectl:
            return listDevicectlDevices()
        case .iosDeploy:
            return listIOSDeployDevices()
        case .ideviceinstaller:
            return listIdeviceInstallerDevices()
        case .none:
            return []
        }
    }

    private func listDevicectlDevices() -> [ConnectedDevice] {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("devicectl-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let args = ["devicectl", "list", "devices", "--json-output", tmp.path]
        guard let r = try? Shell.run("/usr/bin/xcrun", args), r.code == 0,
              let data = try? Data(contentsOf: tmp),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        let devices = (obj["result"] as? [String: Any])?["devices"] as? [[String: Any]] ?? []
        return devices.compactMap { d in
            let props = d["deviceProperties"] as? [String: Any] ?? [:]
            let hw = d["hardwareProperties"] as? [String: Any] ?? [:]
            let conn = d["connectionProperties"] as? [String: Any] ?? [:]
            let udid = (d["identifier"] as? String) ?? (hw["udid"] as? String) ?? ""
            guard !udid.isEmpty else { return nil }
            let name = (props["name"] as? String) ?? "iOS Device"
            let model = (hw["marketingName"] as? String) ?? (hw["productType"] as? String) ?? "-"
            let os = (props["osVersionNumber"] as? String) ?? "-"
            let pairing = (conn["pairingState"] as? String) ?? "connected"
            let transport = (conn["transportType"] as? String) ?? "usb"
            return ConnectedDevice(id: udid, name: name, model: model, osVersion: os, connection: "\(transport), \(pairing)")
        }
    }

    private func listIOSDeployDevices() -> [ConnectedDevice] {
        guard let r = try? Shell.run("/usr/bin/env", ["ios-deploy", "-c", "--no-wifi"]), r.code == 0 else { return [] }
        // Lines often contain: Found <udid> ( ... ) a.k.a. 'Name' ...
        return r.out.split(separator: "\n").compactMap { line in
            let s = String(line)
            guard s.contains("Found ") else { return nil }
            let parts = s.split(separator: " ")
            guard parts.count > 1 else { return nil }
            let udid = String(parts[1])
            let name = s.components(separatedBy: "a.k.a. '").last?.components(separatedBy: "'").first ?? "iOS Device"
            return ConnectedDevice(id: udid, name: name, model: "iPhone/iPad", osVersion: "-", connection: "usb")
        }
    }

    private func listIdeviceInstallerDevices() -> [ConnectedDevice] {
        guard let r = try? Shell.run("/usr/bin/env", ["idevice_id", "-l"]), r.code == 0 else { return [] }
        return r.out.split(separator: "\n").map { udid in
            ConnectedDevice(id: String(udid).trimmingCharacters(in: .whitespacesAndNewlines), name: "iOS Device", model: "iPhone/iPad", osVersion: "-", connection: "usb")
        }.filter { !$0.id.isEmpty }
    }

    func install(appOrIPA: URL, device: ConnectedDevice?, onLine: @escaping (String) -> Void) throws {
        let backend = availableBackend()
        switch backend {
        case .devicectl:
            try installWithDevicectl(appOrIPA: appOrIPA, device: device, onLine: onLine)
        case .iosDeploy:
            try installWithIOSDeploy(appOrIPA: appOrIPA, device: device, onLine: onLine)
        case .ideviceinstaller:
            try installWithIdeviceInstaller(appOrIPA: appOrIPA, device: device, onLine: onLine)
        case .none:
            throw NSError(domain: "DoomIOSInstaller", code: 1, userInfo: [NSLocalizedDescriptionKey: "No USB installer backend found. Install Xcode (for devicectl), or install ios-deploy / ideviceinstaller."])
        }
    }

    private func installWithDevicectl(appOrIPA: URL, device: ConnectedDevice?, onLine: @escaping (String) -> Void) throws {
        var args = ["devicectl", "device", "install", "app", "--device"]
        args.append(device?.id ?? "default")
        args.append(appOrIPA.path)
        let r = try Shell.runLogged("/usr/bin/xcrun", args, onLine: onLine)
        if r.code != 0 {
            throw NSError(domain: "devicectl", code: Int(r.code), userInfo: [NSLocalizedDescriptionKey: r.err.isEmpty ? r.out : r.err])
        }
    }

    private func installWithIOSDeploy(appOrIPA: URL, device: ConnectedDevice?, onLine: @escaping (String) -> Void) throws {
        var args = ["ios-deploy", "--bundle", appOrIPA.path, "-W"]
        if let id = device?.id { args += ["--id", id] }
        let r = try Shell.runLogged("/usr/bin/env", args, onLine: onLine)
        if r.code != 0 {
            throw NSError(domain: "ios-deploy", code: Int(r.code), userInfo: [NSLocalizedDescriptionKey: r.err.isEmpty ? r.out : r.err])
        }
    }

    private func installWithIdeviceInstaller(appOrIPA: URL, device: ConnectedDevice?, onLine: @escaping (String) -> Void) throws {
        var args = ["ideviceinstaller", "-i", appOrIPA.path]
        if let id = device?.id { args += ["-u", id] }
        let r = try Shell.runLogged("/usr/bin/env", args, onLine: onLine)
        if r.code != 0 {
            throw NSError(domain: "ideviceinstaller", code: Int(r.code), userInfo: [NSLocalizedDescriptionKey: r.err.isEmpty ? r.out : r.err])
        }
    }
}
