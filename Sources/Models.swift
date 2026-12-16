import Foundation

enum DoomBuild: String, CaseIterable, Identifiable, Codable {
    case gzdoomIOS = "GZDoom iOS (community build)"
    case deltaTouch = "Delta Touch style package"
    case customIPA = "Custom IPA"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .gzdoomIOS: return "Modern Doom source port package for iOS"
        case .deltaTouch: return "Classic touch-friendly Doom package"
        case .customIPA: return "Use a local IPA file you already have"
        }
    }

    var defaultURL: String {
        switch self {
        case .gzdoomIOS:
            return "https://example.com/gzdoom-ios.ipa" // Replace with a real signed/build URL you trust
        case .deltaTouch:
            return "https://example.com/deltatouch-doom.ipa"
        case .customIPA:
            return ""
        }
    }

    var requiresURL: Bool { self != .customIPA }
}

struct FPSOption: Identifiable, Hashable {
    let value: Int // 0 = unlimited
    var id: Int { value }
    var label: String { value == 0 ? "Unlimited" : "\(value) FPS" }
}

enum RendererOption: String, CaseIterable, Identifiable, Codable {
    case metal = "Metal"
    case opengl = "OpenGL ES"
    case software = "Software"

    var id: String { rawValue }
}

struct ModItem: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var path: String
    var enabled: Bool
    var kind: String

    init(url: URL) {
        self.id = UUID()
        self.name = url.lastPathComponent
        self.path = url.path
        self.enabled = true
        self.kind = url.pathExtension.uppercased()
    }

    var url: URL { URL(fileURLWithPath: path) }
}

struct InstallConfig {
    var build: DoomBuild = .gzdoomIOS
    var packageURL: String = DoomBuild.gzdoomIOS.defaultURL
    var localIPAPath: String = ""
    var iwadPath: String = ""
    var fpsCap: Int = 60
    var renderer: RendererOption = .metal
    var showFPS: Bool = true
    var enableSound: Bool = true
    var enableMusic: Bool = true
    var touchControls: Bool = true
    var autoLaunch: Bool = false
    var chunkCount: Int = 8
    var mods: [ModItem] = []
}

enum InstallStage: String {
    case idle = "Ready"
    case checkingDevice = "Checking device"
    case downloading = "Downloading"
    case verifying = "Verifying"
    case preparing = "Preparing payload"
    case installing = "Installing to device"
    case done = "Done"
    case failed = "Failed"
}

struct ConnectedDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let model: String
    let osVersion: String
    let connection: String

    var displayName: String {
        let parts = [name, model].filter { !$0.isEmpty && $0 != "-" }
        return parts.isEmpty ? id : parts.joined(separator: " · ")
    }
}

struct DownloadProgress {
    var bytesReceived: Int64 = 0
    var totalBytes: Int64 = 0
    var bytesPerSecond: Double = 0
    var activeChunks: Int = 0

    var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, Double(bytesReceived) / Double(totalBytes))
    }

    var percentText: String {
        String(format: "%.0f%%", fraction * 100)
    }

    var speedText: String {
        let bps = bytesPerSecond
        if bps <= 0 { return "--" }
        let kb = bps / 1024
        if kb < 1024 { return String(format: "%.0f KB/s", kb) }
        return String(format: "%.1f MB/s", kb / 1024)
    }

    var sizeText: String {
        func fmt(_ n: Int64) -> String {
            let f = ByteCountFormatter()
            f.allowedUnits = [.useMB, .useGB, .useKB]
            f.countStyle = .file
            return f.string(fromByteCount: n)
        }
        if totalBytes > 0 { return "\(fmt(bytesReceived)) / \(fmt(totalBytes))" }
        return fmt(bytesReceived)
    }
}
