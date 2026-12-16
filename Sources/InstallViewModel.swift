import Foundation
import SwiftUI

@MainActor
final class InstallViewModel: ObservableObject {
    @Published var config = InstallConfig()
    @Published var stage: InstallStage = .idle
    @Published var status: String = "Connect your iPhone/iPad over USB and pick a build."
    @Published var logLines: [String] = []
    @Published var progress = DownloadProgress()
    @Published var devices: [ConnectedDevice] = []
    @Published var selectedDeviceID: String = ""
    @Published var isBusy: Bool = false
    @Published var showAdvanced: Bool = false
    @Published var errorDetail: String? = nil

    let fpsOptions: [FPSOption] = [30, 60, 90, 120, 144, 0].map { FPSOption(value: $0) }
    let download = DownloadManager()
    let deviceInstaller = DeviceInstaller()
    let modManager = ModManager()

    var selectedDevice: ConnectedDevice? {
        devices.first(where: { $0.id == selectedDeviceID }) ?? devices.first
    }

    var canInstall: Bool {
        !isBusy && (config.build == .customIPA ? !config.localIPAPath.isEmpty : !config.packageURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func appendLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        logLines.append(trimmed)
        if logLines.count > 400 { logLines.removeFirst(logLines.count - 400) }
    }

    func refreshDevices() {
        stage = .checkingDevice
        status = "Looking for a USB-connected iOS device..."
        let found = deviceInstaller.listDevices()
        devices = found
        if selectedDeviceID.isEmpty || !found.contains(where: { $0.id == selectedDeviceID }) {
            selectedDeviceID = found.first?.id ?? ""
        }
        if found.isEmpty {
            stage = .idle
            status = "No USB device detected. Plug in your device, unlock it, and tap Trust."
            appendLog("No devices found. Backend: \(deviceInstaller.availableBackend().rawValue)")
        } else {
            stage = .idle
            status = "Found \(found.count) device(s). Ready to install."
            appendLog("Detected devices: \(found.map { $0.displayName }.joined(separator: ", "))")
        }
    }

    func addMods(urls: [URL]) {
        let imported = modManager.importMods(from: urls)
        if imported.isEmpty {
            appendLog("No supported mod files selected.")
            return
        }
        for mod in imported where !config.mods.contains(where: { $0.path == mod.path }) {
            config.mods.append(mod)
        }
        appendLog("Added \(imported.count) mod(s).")
    }

    func removeMods(at offsets: IndexSet) {
        config.mods.remove(atOffsets: offsets)
    }

    func moveMods(from source: IndexSet, to destination: Int) {
        config.mods.move(fromOffsets: source, toOffset: destination)
    }

    func pickLocalIPA(_ url: URL) {
        config.localIPAPath = url.path
        appendLog("Selected local IPA: \(url.lastPathComponent)")
    }

    func pickIWAD(_ url: URL) {
        config.iwadPath = url.path
        appendLog("Selected IWAD: \(url.lastPathComponent)")
    }

    func install() {
        guard !isBusy else { return }
        isBusy = true
        errorDetail = nil
        logLines.removeAll()
        progress = DownloadProgress()

        Task {
            do {
                try await runInstall()
                stage = .done
                status = "Install finished. If the app was installed, open it on your device."
                appendLog("Done.")
            } catch {
                stage = .failed
                status = "Install failed."
                errorDetail = error.localizedDescription
                appendLog("ERROR: \(error.localizedDescription)")
            }
            isBusy = false
        }
    }

    private func runInstall() async throws {
        stage = .checkingDevice
        status = "Checking for a connected iOS device..."
        appendLog("Backend: \(deviceInstaller.availableBackend().rawValue)")
        let devices = deviceInstaller.listDevices()
        self.devices = devices
        if selectedDeviceID.isEmpty { selectedDeviceID = devices.first?.id ?? "" }
        guard let target = selectedDevice ?? devices.first else {
            throw NSError(domain: "DoomIOSInstaller", code: 2, userInfo: [NSLocalizedDescriptionKey: "No USB iOS device found. Connect your device, unlock it, trust this Mac, then try again."])
        }
        appendLog("Target device: \(target.displayName) [\(target.id)]")

        let ipaURL: URL
        if config.build == .customIPA {
            guard !config.localIPAPath.isEmpty else {
                throw NSError(domain: "DoomIOSInstaller", code: 3, userInfo: [NSLocalizedDescriptionKey: "Choose a local IPA file first."])
            }
            ipaURL = URL(fileURLWithPath: config.localIPAPath)
            guard FileManager.default.fileExists(atPath: ipaURL.path) else {
                throw NSError(domain: "DoomIOSInstaller", code: 4, userInfo: [NSLocalizedDescriptionKey: "The selected IPA file does not exist."])
            }
            appendLog("Using local IPA: \(ipaURL.lastPathComponent)")
        } else {
            let urlString = config.packageURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlString.isEmpty, urlString != "https://example.com/gzdoom-ios.ipa", urlString != "https://example.com/deltatouch-doom.ipa" else {
                throw NSError(domain: "DoomIOSInstaller", code: 5, userInfo: [NSLocalizedDescriptionKey: "Set a real package URL for the selected build (or choose Custom IPA). The default URL is a placeholder."])
            }
            stage = .downloading
            status = "Downloading in \(config.chunkCount) parallel chunks..."
            appendLog("Starting parallel download: \(urlString)")
            let result = try await download.download(urlString: urlString, chunkCount: config.chunkCount) { [weak self] p in
                Task { @MainActor in
                    self?.progress = p
                    self?.status = "Downloading... \(p.percentText) · \(p.speedText) · \(p.activeChunks) chunks"
                }
            }
            ipaURL = result.fileURL
            appendLog("Download complete: \(ipaURL.lastPathComponent) (\(ByteCountFormatter.string(fromByteCount: result.totalBytes, countStyle: .file)))")
        }

        stage = .verifying
        status = "Verifying package..."
        try verifyPackage(url: ipaURL)
        appendLog("Package verified.")

        stage = .preparing
        status = "Preparing mods/config payload..."
        let iwadURL = config.iwadPath.isEmpty ? nil : URL(fileURLWithPath: config.iwadPath)
        if let iwadURL, !FileManager.default.fileExists(atPath: iwadURL.path) {
            throw NSError(domain: "DoomIOSInstaller", code: 6, userInfo: [NSLocalizedDescriptionKey: "Selected IWAD file was not found."])
        }
        let configText = modManager.buildModConfig(
            mods: config.mods,
            fpsCap: config.fpsCap,
            renderer: config.renderer,
            showFPS: config.showFPS,
            touchControls: config.touchControls,
            music: config.enableMusic,
            sound: config.enableSound
        )
        let stagedIPA = try modManager.stagePayload(ipaURL: ipaURL, iwadURL: iwadURL, mods: config.mods, configText: configText)
        appendLog("Staged install payload: \(stagedIPA.path)")
        appendLog("Mods enabled: \(config.mods.filter{$0.enabled}.count)")

        stage = .installing
        status = "Installing to \(target.displayName) over USB..."
        appendLog("Installing via \(deviceInstaller.availableBackend().rawValue)...")
        try deviceInstaller.install(appOrIPA: stagedIPA, device: target) { [weak self] line in
            Task { @MainActor in self?.appendLog(line) }
        }
        appendLog("Device install command completed.")
    }

    private func verifyPackage(url: URL) throws {
        let ext = url.pathExtension.lowercased()
        guard ext == "ipa" || ext == "app" else {
            throw NSError(domain: "DoomIOSInstaller", code: 7, userInfo: [NSLocalizedDescriptionKey: "Package must be an .ipa or .app (got .\(ext))."])
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 1024 * 1024 else {
            throw NSError(domain: "DoomIOSInstaller", code: 8, userInfo: [NSLocalizedDescriptionKey: "Downloaded package looks too small to be valid."])
        }
    }

    func cancelDownload() {
        download.cancel()
        appendLog("Cancel requested.")
    }

    func configSummary() -> String {
        "FPS: \(config.fpsCap == 0 ? "Unlimited" : String(config.fpsCap))) · Renderer: \(config.renderer.rawValue) · Mods: \(config.mods.filter{$0.enabled}.count)"
    }
}
