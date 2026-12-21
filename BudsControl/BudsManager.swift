import CoreBluetooth
import Foundation

struct DiscoveredDevice: Identifiable {
    let id: UUID
    var name: String
    var rssi: Int
    let peripheral: CBPeripheral
}

/// CoreBluetooth 連接與指令送出。
///
/// 重要限制：iOS 無法透過傳統藍牙 RFCOMM 讀回耳機目前的降噪狀態等設定，
/// 因此本 App 只能「送出」設定，UI 顯示的是上次送出的值，不代表耳機當下狀態。
final class BudsManager: NSObject, ObservableObject {
    // Samsung data channel service
    static let samsungServiceUUID = CBUUID(string: "A7A473E9-19C6-491B-AEA6-7EA92B8F043A")
    /// Write characteristic 只用 UUID 前綴比對，不寫死猜測的完整 UUID。
    static let writeCharacteristicPrefix = "A7A48311"

    static let batteryServiceUUID = CBUUID(string: "180F")
    static let batteryLevelUUID = CBUUID(string: "2A19")
    static let presentationFormatUUID = CBUUID(string: "2904")

    @Published var bluetoothReady = false
    @Published var isScanning = false
    @Published var devices: [DiscoveredDevice] = []
    @Published var connectedName: String?
    @Published var isConnected = false
    @Published var canSendCommands = false
    @Published var statusMessage = "等待藍牙啟動…"

    @Published var batteryLeft: Int?
    @Published var batteryRight: Int?
    @Published var batteryCase: Int?
    /// descriptor 讀不到時，無法分辨左右耳/充電盒的電量值會放在這裡。
    @Published var batteryUnknown: [Int] = []

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var manualDisconnect = false

    private let savedIdentifierKey = "buds.lastPeripheralIdentifier"

    // 電量 characteristic 以物件識別追蹤（多個 2A19 的 UUID 相同）。
    private var batteryValues: [ObjectIdentifier: Int] = [:]
    private var batteryUnits: [ObjectIdentifier: UInt16] = [:]

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - 掃描與連接

    func startScan() {
        guard bluetoothReady else {
            statusMessage = "藍牙尚未就緒，請確認藍牙已開啟並允許權限。"
            return
        }
        manualDisconnect = false
        devices.removeAll()
        // 先找系統已連接的裝置（例如已在 iPhone 設定中配對並連線的耳機）。
        let connected = central.retrieveConnectedPeripherals(
            withServices: [Self.samsungServiceUUID, Self.batteryServiceUUID, CBUUID(string: "1846"), CBUUID(string: "1844")]
        )
        for found in connected {
            addDevice(found, rssi: 0)
        }
        if let match = connected.first(where: { $0.identifier == savedIdentifier() }) ?? connected.first {
            connect(to: match)
            return
        }
        isScanning = true
        statusMessage = "掃描中…請先在 iPhone「設定 → 藍牙」配對耳機，並打開充電盒。"
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func stopScan() {
        isScanning = false
        central.stopScan()
    }

    func connect(to device: DiscoveredDevice) {
        connect(to: device.peripheral)
    }

    private func connect(to target: CBPeripheral) {
        stopScan()
        manualDisconnect = false
        peripheral = target
        target.delegate = self
        UserDefaults.standard.set(target.identifier.uuidString, forKey: savedIdentifierKey)
        statusMessage = "連接 \(target.name ?? "耳機") 中…"
        central.connect(target, options: [CBConnectPeripheralOptionNotifyOnConnectionKey: true, CBConnectPeripheralOptionEnableTransportBridgingKey: true])
        let targetID = target.identifier
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.isConnected, self.peripheral?.identifier == targetID else { return }
            self.statusMessage = "連接逾時，重新掃描中…請把耳機戴上或開盒後再點一次。"
            UserDefaults.standard.removeObject(forKey: self.savedIdentifierKey)
            self.central.cancelPeripheralConnection(target)
            self.startScan()
        }
    }

    func disconnect() {
        manualDisconnect = true
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    private func savedIdentifier() -> UUID? {
        guard let string = UserDefaults.standard.string(forKey: savedIdentifierKey) else { return nil }
        return UUID(uuidString: string)
    }

    private func addDevice(_ found: CBPeripheral, rssi: Int) {
        let name = found.name ?? "未知裝置"
        if let index = devices.firstIndex(where: { $0.id == found.identifier }) {
            devices[index].name = name
            devices[index].rssi = rssi
        } else {
            devices.append(DiscoveredDevice(id: found.identifier, name: name, rssi: rssi, peripheral: found))
        }
    }

    // MARK: - 送出指令

    @discardableResult
    func send(_ data: Data) -> Bool {
        guard let peripheral, let characteristic = writeCharacteristic else {
            statusMessage = "尚未連接到耳機的設定通道，指令未送出。"
            return false
        }
        if characteristic.properties.contains(.writeWithoutResponse) {
            peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
        } else if characteristic.properties.contains(.write) {
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        } else {
            statusMessage = "設定通道不支援寫入，指令未送出。"
            return false
        }
        return true
    }

    // MARK: - 電量對應

    private func refreshBattery() {
        var left: Int?
        var right: Int?
        var chargingCase: Int?
        var unknown: [Int] = []
        for (key, value) in batteryValues {
            switch batteryUnits[key] {
            case 0x010D: left = value
            case 0x010E: right = value
            case 0x0110: chargingCase = value
            default: unknown.append(value)
            }
        }
        batteryLeft = left
        batteryRight = right
        batteryCase = chargingCase
        batteryUnknown = unknown.sorted()
    }
}

// MARK: - CBCentralManagerDelegate

extension BudsManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bluetoothReady = true
            statusMessage = "藍牙已開啟。"
            startScan()
        case .poweredOff:
            bluetoothReady = false
            statusMessage = "藍牙已關閉，請先開啟藍牙。"
        case .unauthorized:
            bluetoothReady = false
            statusMessage = "未取得藍牙權限，請到「設定 → 隱私權與安全性 → 藍牙」允許本 App。"
        case .unsupported:
            bluetoothReady = false
            statusMessage = "此裝置不支援藍牙 LE。"
        default:
            bluetoothReady = false
            statusMessage = "藍牙狀態確認中…"
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        guard advertisedName.localizedCaseInsensitiveContains("buds")
            || advertisedName.localizedCaseInsensitiveContains("galaxy")
            || services.contains(Self.samsungServiceUUID)
            || peripheral.identifier == savedIdentifier() else { return }
        addDevice(peripheral, rssi: RSSI.intValue)
        // 不自動連掃描到的身分：左右耳各有 LE 身分，掃到的可能是未綁定那隻。
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        connectedName = peripheral.name ?? "Galaxy Buds"
        statusMessage = "已連接，正在尋找設定通道…"
        peripheral.discoverServices(nil)
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        isConnected = false
        canSendCommands = false
        statusMessage = "連接失敗：\(error?.localizedDescription ?? "未知錯誤")"
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        isConnected = false
        canSendCommands = false
        connectedName = nil
        writeCharacteristic = nil
        batteryValues.removeAll()
        batteryUnits.removeAll()
        refreshBattery()
        if manualDisconnect {
            statusMessage = "已中斷連接。"
        } else {
            statusMessage = "連接已中斷，重新掃描中…"
            startScan()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BudsManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            statusMessage = "尋找服務失敗：\(error.localizedDescription)"
            return
        }
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            statusMessage = "尋找 characteristic 失敗：\(error.localizedDescription)"
            return
        }
        let characteristics = service.characteristics ?? []

        if service.uuid == Self.samsungServiceUUID {
            // 以 UUID 前綴比對，並要求支援 writeWithoutResponse 或 write。
            let candidate = characteristics.first { characteristic in
                characteristic.uuid.uuidString.uppercased().hasPrefix(Self.writeCharacteristicPrefix)
                    && (characteristic.properties.contains(.writeWithoutResponse)
                        || characteristic.properties.contains(.write))
            }
            if let candidate {
                writeCharacteristic = candidate
                canSendCommands = true
                statusMessage = "已連接，可以送出設定。"
            } else {
                canSendCommands = false
                statusMessage = "找不到設定寫入通道。已找到服務：\((peripheral.services ?? []).map { $0.uuid.uuidString }.joined(separator: ", "))"
            }
        }

        if service.uuid == Self.batteryServiceUUID {
            for characteristic in characteristics where characteristic.uuid == Self.batteryLevelUUID {
                peripheral.readValue(for: characteristic)
                peripheral.discoverDescriptors(for: characteristic)
                if characteristic.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverDescriptorsFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil else { return }
        for descriptor in characteristic.descriptors ?? []
        where descriptor.uuid == Self.presentationFormatUUID {
            peripheral.readValue(for: descriptor)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil,
              characteristic.uuid == Self.batteryLevelUUID,
              let value = characteristic.value?.first else {
            return
        }
        batteryValues[ObjectIdentifier(characteristic)] = Int(value)
        refreshBattery()
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor descriptor: CBDescriptor,
        error: Error?
    ) {
        guard error == nil,
              descriptor.uuid == Self.presentationFormatUUID,
              let characteristic = descriptor.characteristic,
              let data = descriptor.value as? Data,
              data.count >= 4 else {
            // descriptor 讀不到時，電量會以「未知」顯示，不猜左右耳。
            return
        }
        // Presentation Format：format(1) + exponent(1) + unit(2, little-endian) + ...
        let unit = UInt16(data[2]) | (UInt16(data[3]) << 8)
        batteryUnits[ObjectIdentifier(characteristic)] = unit
        refreshBattery()
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            statusMessage = "指令送出失敗：\(error.localizedDescription)"
        }
    }
}
