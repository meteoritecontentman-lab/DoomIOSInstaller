import Foundation

final class ModManager {
    static let supportedExtensions: Set<String> = ["wad", "iwad", "pwad", "pk3", "pk7", "zip", "deh", "bex"]

    func importMods(from urls: [URL]) -> [ModItem] {
        urls.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard Self.supportedExtensions.contains(ext) else { return nil }
            return ModItem(url: url)
        }
    }

    func validateIWAD(path: String) -> String? {
        guard !path.isEmpty else { return "No IWAD selected (you can still install, but the game will need one)." }
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return "IWAD path does not exist."
        }
        let ext = url.pathExtension.lowercased()
        guard ext == "wad" || ext == "iwad" else { return "IWAD should be a .wad/.iwad file." }
        return nil
    }

    func buildModConfig(mods: [ModItem], fpsCap: Int, renderer: RendererOption, showFPS: Bool, touchControls: Bool, music: Bool, sound: Bool) -> String {
        var lines: [String] = []
        lines.append("# Doom iOS Installer generated config")
        lines.append("fps_cap=\(fpsCap)")
        lines.append("renderer=\(renderer.rawValue)")
        lines.append("show_fps=\(showFPS ? 1 : 0)")
        lines.append("touch_controls=\(touchControls ? 1 : 0)")
        lines.append("music=\(music ? 1 : 0)")
        lines.append("sound=\(sound ? 1 : 0)")
        lines.append("")
        lines.append("[mods]")
        for (idx, mod) in mods.enumerated() where mod.enabled {
            lines.append("mod\(idx + 1)=\(mod.name)")
        }
        lines.append("")
        lines.append("[load_order]")
        for mod in mods where mod.enabled {
            lines.append(mod.name)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func stagePayload(ipaURL: URL, iwadURL: URL?, mods: [ModItem], configText: String) throws -> URL {
        // We keep the original IPA as the install payload (installing on device expects .ipa/.app).
        // We also stage a sidecar folder containing mods/config for the user or for manual import.
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("doom-install-payload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let stagedIPA = work.appendingPathComponent(ipaURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: stagedIPA.path) { try FileManager.default.removeItem(at: stagedIPA) }
        try FileManager.default.copyItem(at: ipaURL, to: stagedIPA)

        let sidecar = work.appendingPathComponent("DoomPayload", isDirectory: true)
        try FileManager.default.createDirectory(at: sidecar, withIntermediateDirectories: true)
        try configText.data(using: .utf8)?.write(to: sidecar.appendingPathComponent("doom-installer-config.ini"))

        if let iwadURL {
            let dest = sidecar.appendingPathComponent(iwadURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) { try? FileManager.default.removeItem(at: dest) }
            try? FileManager.default.copyItem(at: iwadURL, to: dest)
        }
        let modsDir = sidecar.appendingPathComponent("mods", isDirectory: true)
        try FileManager.default.createDirectory(at: modsDir, withIntermediateDirectories: true)
        for mod in mods where mod.enabled {
            let dest = modsDir.appendingPathComponent(mod.url.lastPathComponent)
            if !FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.copyItem(at: mod.url, to: dest)
            }
        }

        // Write a manifest for transparency.
        let manifest: [String: Any] = [
            "ipa": stagedIPA.lastPathComponent,
            "iwad": iwadURL?.lastPathComponent as Any,
            "mods": mods.filter { $0.enabled }.map { $0.name },
            "created_at": ISO8601DateFormatter().string(from: Date())
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try manifestData.write(to: sidecar.appendingPathComponent("manifest.json"))

        return stagedIPA
    }
}
