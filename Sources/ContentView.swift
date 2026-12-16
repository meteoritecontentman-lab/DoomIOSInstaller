import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var vm = InstallViewModel()
    @State private var showingModPicker = false
    @State private var showingIPAPicker = false
    @State private var showingIWADPicker = false

    var body: some View {
        ZStack {
            background
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 18) {
                            deviceCard
                            buildCard
                            modsCard
                        }
                        VStack(spacing: 18) {
                            settingsCard
                            installCard
                            logCard
                        }
                    }
                }
                .padding(24)
            }
        }
        .frame(minWidth: 1180, minHeight: 760)
        .onAppear { vm.refreshDevices() }
        .fileImporter(isPresented: $showingModPicker, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { vm.addMods(urls: urls) }
        }
        .fileImporter(isPresented: $showingIPAPicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.pickLocalIPA(url) }
        }
        .fileImporter(isPresented: $showingIWADPicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { vm.pickIWAD(url) }
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.10, blue: 0.12), Color(red: 0.16, green: 0.08, blue: 0.08), Color(red: 0.06, green: 0.06, blue: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            Circle().fill(Color.red.opacity(0.22)).frame(width: 420).blur(radius: 40).offset(x: -420, y: -260)
            Circle().fill(Color.orange.opacity(0.12)).frame(width: 320).blur(radius: 30).offset(x: 420, y: -240)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let banner = loadBanner() {
                Image(nsImage: banner)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 170)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            }
            HStack(spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(red: 0.46, green: 0.14, blue: 0.12))
                        .frame(width: 68, height: 68)
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color(red: 0.96, green: 0.86, blue: 0.72))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Doom iOS Installer")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Plug in your iPhone/iPad over USB, pick a build, set FPS/mods, and install fast.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                    HStack(spacing: 10) {
                        pill(icon: "cable.connector", text: "USB required")
                        pill(icon: "arrow.down.circle.fill", text: "Parallel chunk download")
                        pill(icon: "speedometer", text: "FPS + mod setup")
                    }.padding(.top, 4)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 10) {
                    statusBadge
                    Button {
                        vm.refreshDevices()
                    } label: {
                        Label("Refresh Device", systemImage: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(vm.isBusy)
                }
            }
        }
        .padding(22)
        .background(cardBg)
        .overlay(cardStroke)
    }

    private func loadBanner() -> NSImage? {
        if let url = Bundle.main.url(forResource: "banner", withExtension: "png"), let img = NSImage(contentsOf: url) {
            return img
        }
        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Assets/banner.png")
        return NSImage(contentsOf: dev)
    }

    private var statusBadge: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(stageColor)
                .frame(width: 9, height: 9)
                .shadow(color: stageColor.opacity(0.8), radius: 6)
            Text(vm.stage.rawValue.uppercased())
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.07), in: Capsule())
    }

    private var stageColor: Color {
        switch vm.stage {
        case .idle: return .green
        case .checkingDevice, .downloading, .verifying, .preparing, .installing: return .orange
        case .done: return .green
        case .failed: return .red
        }
    }

    private func pill(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.86))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.08), in: Capsule())
    }

    private var deviceCard: some View {
        card(title: "1. Device (USB)", icon: "iphone") {
            if vm.devices.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("No iOS device detected.")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Connect your iPhone/iPad with a cable, unlock it, and tap “Trust This Computer”. Then click Refresh Device.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.68))
                    Text("Install backend: \(vm.deviceInstaller.availableBackend().rawValue)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Target device", selection: $vm.selectedDeviceID) {
                        ForEach(vm.devices) { d in
                            Text(d.displayName).tag(d.id)
                        }
                    }
                    .pickerStyle(.menu)
                    if let d = vm.selectedDevice {
                        infoRow("Model", d.model)
                        infoRow("iOS", d.osVersion)
                        infoRow("Connection", d.connection)
                        infoRow("UDID", d.id)
                    }
                }
            }
        }
    }

    private var buildCard: some View {
        card(title: "2. Game Build", icon: "shippingbox.fill") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Build", selection: $vm.config.build) {
                    ForEach(DoomBuild.allCases) { build in
                        Text(build.rawValue).tag(build)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: vm.config.build) { newValue in
                    if vm.config.packageURL.isEmpty || vm.config.packageURL.contains("example.com") {
                        vm.config.packageURL = newValue.defaultURL
                    }
                }

                Text(vm.config.build.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.68))

                if vm.config.build == .customIPA {
                    HStack(spacing: 10) {
                        Text(vm.config.localIPAPath.isEmpty ? "No IPA selected" : URL(fileURLWithPath: vm.config.localIPAPath).lastPathComponent)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                        Spacer()
                        Button("Choose IPA...") { showingIPAPicker = true }
                            .buttonStyle(.bordered)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Package URL (.ipa)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        TextField("https://.../doom.ipa", text: $vm.config.packageURL)
                            .textFieldStyle(.roundedBorder)
                        Text("Tip: use a direct HTTPS link. The downloader splits the file into parallel chunks for speed.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                HStack(spacing: 10) {
                    Text("IWAD (DOOM.WAD / DOOM2.WAD)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Button(vm.config.iwadPath.isEmpty ? "Choose..." : "Change...") { showingIWADPicker = true }
                        .buttonStyle(.bordered)
                }
                if !vm.config.iwadPath.isEmpty {
                    Text(URL(fileURLWithPath: vm.config.iwadPath).lastPathComponent)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.green.opacity(0.9))
                }
            }
        }
    }

    private var settingsCard: some View {
        card(title: "3. FPS & Game Settings", icon: "speedometer") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FPS cap")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Picker("FPS cap", selection: $vm.config.fpsCap) {
                            ForEach(vm.fpsOptions) { opt in
                                Text(opt.label).tag(opt.value)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 170)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Renderer")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Picker("Renderer", selection: $vm.config.renderer) {
                            ForEach(RendererOption.allCases) { r in
                                Text(r.rawValue).tag(r)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 170)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Download chunks")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        HStack {
                            Slider(value: Binding(get: { Double(vm.config.chunkCount) }, set: { vm.config.chunkCount = Int($0) }), in: 1...16, step: 1)
                                .frame(width: 150)
                            Text("\(vm.config.chunkCount)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .frame(width: 24)
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                    Toggle("Show FPS counter", isOn: $vm.config.showFPS)
                    Toggle("Touch controls", isOn: $vm.config.touchControls)
                    Toggle("Music", isOn: $vm.config.enableMusic)
                    Toggle("Sound effects", isOn: $vm.config.enableSound)
                    Toggle("Auto-launch after install (when supported)", isOn: $vm.config.autoLaunch)
                }
                .toggleStyle(.switch)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))

                Text("Settings are saved into a generated config/manifest alongside the staged payload. Actual in-game application depends on the Doom port you install.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.52))
            }
        }
    }

    private var modsCard: some View {
        card(title: "4. Mods", icon: "puzzlepiece.extension.fill") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Load order (top = first). Supports WAD/PK3/PK7/DEH/BEX.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer()
                    Button {
                        showingModPicker = true
                    } label: {
                        Label("Add Mods", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red.opacity(0.9))
                    .disabled(vm.isBusy)
                }

                if vm.config.mods.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up.slash")
                            .font(.system(size: 24))
                            .foregroundStyle(.white.opacity(0.35))
                        Text("No mods added")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("Add Brutal Doom, map packs, texture packs, or gameplay mods.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(vm.config.mods.enumerated()), id: \.element.id) { index, mod in
                            HStack(spacing: 10) {
                                Text(String(format: "%02d", index + 1))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.45))
                                    .frame(width: 24)
                                Toggle("", isOn: bindingForMod(mod.id))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mod.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(mod.kind).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
                                }
                                Spacer()
                                Button {
                                    moveMod(id: mod.id, direction: -1)
                                } label: { Image(systemName: "arrow.up") }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                                Button {
                                    moveMod(id: mod.id, direction: 1)
                                } label: { Image(systemName: "arrow.down") }
                                .buttonStyle(.borderless)
                                .disabled(index == vm.config.mods.count - 1)
                                Button(role: .destructive) {
                                    vm.config.mods.removeAll { $0.id == mod.id }
                                } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
    }

    private var installCard: some View {
        card(title: "5. Install", icon: "bolt.fill") {
            VStack(alignment: .leading, spacing: 14) {
                Text(vm.status)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                if let err = vm.errorDetail {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(.red.opacity(0.95))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(vm.progress.percentText)
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(vm.progress.speedText)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                        Text("·")
                            .foregroundStyle(.white.opacity(0.35))
                        Text(vm.progress.sizeText)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    ProgressView(value: vm.progress.totalBytes > 0 ? vm.progress.fraction : nil)
                        .tint(.orange)
                    Text(vm.configSummary())
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(12)
                .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 10) {
                    Button {
                        vm.install()
                    } label: {
                        HStack {
                            Image(systemName: "play.fill")
                            Text(vm.isBusy ? "Installing..." : "Install to Device")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!vm.canInstall)
                    .keyboardShortcut(.defaultAction)

                    if vm.stage == .downloading {
                        Button("Cancel") { vm.cancelDownload() }
                            .buttonStyle(.bordered)
                    }
                }

                Text("Needs a USB-connected iOS device and an install backend (Xcode devicectl / ios-deploy / ideviceinstaller).")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var logCard: some View {
        card(title: "Log", icon: "terminal") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if vm.logLines.isEmpty {
                        Text("Ready.")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.35))
                    } else {
                        ForEach(Array(vm.logLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.78))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(10)
            }
            .frame(minHeight: 180, maxHeight: 260)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func bindingForMod(_ id: UUID) -> Binding<Bool> {
        Binding(get: {
            vm.config.mods.first(where: { $0.id == id })?.enabled ?? false
        }, set: { newValue in
            if let idx = vm.config.mods.firstIndex(where: { $0.id == id }) {
                vm.config.mods[idx].enabled = newValue
            }
        })
    }

    private func moveMod(id: UUID, direction: Int) {
        guard let idx = vm.config.mods.firstIndex(where: { $0.id == id }) else { return }
        let new = idx + direction
        guard vm.config.mods.indices.contains(new) else { return }
        let item = vm.config.mods.remove(at: idx)
        vm.config.mods.insert(item, at: new)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.88))
                .textSelection(.enabled)
            Spacer()
        }
    }

    private func card<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.orange)
                    .frame(width: 28, height: 28)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBg)
        .overlay(cardStroke)
    }

    private var cardBg: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color.white.opacity(0.075))
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
    }

    private var cardStroke: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
    }
}
