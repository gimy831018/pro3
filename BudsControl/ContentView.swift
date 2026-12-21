import SwiftUI

struct ContentView: View {
    @StateObject private var manager = BudsManager()

    // 上次送出的值（-1 表示尚未送出）。iOS 無法讀回耳機目前狀態，
    // 因此這裡保存的只是「上次從本 App 送出的值」。
    @AppStorage("lastNoiseMode") private var lastNoiseMode = -1
    @AppStorage("lastAncStrength") private var lastAncStrength = -1.0
    @AppStorage("lastAmbientVolume") private var lastAmbientVolume = -1.0
    @AppStorage("lastEqPreset") private var lastEqPreset = -1
    @AppStorage("lastVoiceDetect") private var lastVoiceDetect = false
    @AppStorage("lastGameMode") private var lastGameMode = false

    var body: some View {
        NavigationView {
            Form {
                connectionSection
                if manager.isConnected {
                    batterySection
                    noiseSection
                    soundSection
                    toggleSection
                    findSection
                }
                noteSection
            }
            .navigationTitle("Buds 控制")
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 連接

    private var connectionSection: some View {
        Section("連接") {
            Text(manager.statusMessage)
                .font(.footnote)
                .foregroundColor(.secondary)

            if manager.isConnected {
                HStack {
                    Text(manager.connectedName ?? "Galaxy Buds")
                    Spacer()
                    Text(manager.canSendCommands ? "可送出設定" : "設定通道未就緒")
                        .foregroundColor(.secondary)
                }
                Button("中斷連接", role: .destructive) {
                    manager.disconnect()
                }
            } else {
                if manager.devices.isEmpty {
                    Text(manager.isScanning ? "掃描中…" : "尚未找到裝置")
                        .foregroundColor(.secondary)
                }
                ForEach(manager.devices) { device in
                    Button {
                        manager.connect(to: device)
                    } label: {
                        HStack {
                            Text(device.name)
                                .foregroundColor(.primary)
                            Spacer()
                            if device.rssi != 0 {
                                Text("\(device.rssi) dBm")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                Button(manager.isScanning ? "重新掃描" : "開始掃描") {
                    manager.startScan()
                }
                .disabled(!manager.bluetoothReady)
            }
        }
    }

    // MARK: - 電量

    private var batterySection: some View {
        Section("電量") {
            batteryRow(title: "左耳", value: manager.batteryLeft)
            batteryRow(title: "右耳", value: manager.batteryRight)
            batteryRow(title: "充電盒", value: manager.batteryCase)
            if !manager.batteryUnknown.isEmpty {
                HStack {
                    Text("未知（無法分辨左右耳/充電盒）")
                    Spacer()
                    Text(manager.batteryUnknown.map { "\($0)%" }.joined(separator: "、"))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func batteryRow(title: String, value: Int?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.map { "\($0)%" } ?? "讀不到")
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 降噪

    private var noiseSection: some View {
        Section("降噪模式（上次送出）") {
            HStack {
                ForEach(NoiseMode.allCases) { mode in
                    Button(mode.title) {
                        if manager.send(BudsCommand.noiseMode(mode)) {
                            lastNoiseMode = mode.rawValue
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(lastNoiseMode == mode.rawValue ? .accentColor : .gray)
                    .disabled(!manager.canSendCommands)
                }
            }

            stepSlider(
                title: "ANC 強度",
                value: $lastAncStrength
            ) { level in
                manager.send(BudsCommand.ancStrength(level))
            }

            stepSlider(
                title: "環境音量",
                value: $lastAmbientVolume
            ) { level in
                manager.send(BudsCommand.ambientVolume(level))
            }
        }
    }

    private func stepSlider(
        title: String,
        value: Binding<Double>,
        onCommit: @escaping (Int) -> Bool
    ) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue < 0 ? "尚未送出" : "\(Int(value.wrappedValue.rounded())) / 4")
                    .foregroundColor(.secondary)
            }
            Slider(
                value: Binding(
                    get: { max(value.wrappedValue, 0) },
                    set: { value.wrappedValue = $0 }
                ),
                in: 0...4,
                step: 1
            ) { editing in
                if !editing {
                    let level = Int(value.wrappedValue.rounded())
                    if !onCommit(level) {
                        // 送出失敗時不保留假裝已生效的值。
                        value.wrappedValue = -1
                    }
                }
            }
            .disabled(!manager.canSendCommands)
        }
    }

    // MARK: - 音效

    private var soundSection: some View {
        Section("EQ（上次送出）") {
            Picker("EQ Preset", selection: $lastEqPreset) {
                Text("尚未送出").tag(-1)
                ForEach(0...5, id: \.self) { preset in
                    // 各 preset 的實際名稱需實機確認，不捏造名稱。
                    Text("Preset \(preset + 1)").tag(preset)
                }
            }
            .disabled(!manager.canSendCommands)
            .onChange(of: lastEqPreset) { newValue in
                guard newValue >= 0 else { return }
                if !manager.send(BudsCommand.eqPreset(newValue)) {
                    lastEqPreset = -1
                }
            }
            Text("Preset 1–6 的實際音效名稱需實機逐一確認。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 開關

    private var toggleSection: some View {
        Section("功能開關（上次送出）") {
            Toggle("語音偵測", isOn: Binding(
                get: { lastVoiceDetect },
                set: { newValue in
                    if manager.send(BudsCommand.voiceDetect(newValue)) {
                        lastVoiceDetect = newValue
                    }
                }
            ))
            .disabled(!manager.canSendCommands)

            Toggle("遊戲模式", isOn: Binding(
                get: { lastGameMode },
                set: { newValue in
                    if manager.send(BudsCommand.gameMode(newValue)) {
                        lastGameMode = newValue
                    }
                }
            ))
            .disabled(!manager.canSendCommands)
        }
    }

    // MARK: - 尋找耳機

    private var findSection: some View {
        Section("尋找耳機") {
            HStack {
                Button("開始尋找") {
                    manager.send(BudsCommand.findStart())
                }
                .buttonStyle(.borderedProminent)
                .disabled(!manager.canSendCommands)

                Button("停止") {
                    manager.send(BudsCommand.findStop())
                }
                .buttonStyle(.bordered)
                .disabled(!manager.canSendCommands)
            }
            Text("耳機會發出提示音，請先確認耳機不在耳內，以免音量過大。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 說明

    private var noteSection: some View {
        Section("說明") {
            Text("iOS 無法讀回耳機目前的降噪模式與設定狀態（狀態只透過傳統藍牙 RFCOMM 回報，iOS 不開放第三方 App 存取）。本 App 顯示的是上次從本 App 送出的值；若你用耳機捏合手勢或其他裝置改過設定，顯示值可能與耳機實際狀態不同。")
                .font(.footnote)
                .foregroundColor(.secondary)
            Text("第一次使用請先在 iPhone「設定 → 藍牙」完成耳機配對，再回到本 App 連接。")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }
}
