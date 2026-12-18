import Foundation
import CoreBluetooth
import UIKit
import Combine

final class BleRadarService: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published var peripherals: [BlePeripheralNode] = []
    @Published var isScanning = false
    @Published var bluetoothStateText: String = "Đang khởi tạo Bluetooth..."
    @Published var isBluetoothReady = false

    private var centralManager: CBCentralManager?
    private var pathLossExponent: Double = 2.4
    private var txPowerRef: Double = -59.0
    private var hapticsEnabled: Bool = true
    private var lastHapticTime: Date = .distantPast
    private let hapticGenerator = UIImpactFeedbackGenerator(style: .light)
    private var onLog: ((String) -> Void)?

    override init() {
        super.init()
    }

    func prepare(pathLoss: Double, txPower: Double, haptics: Bool, logger: @escaping (String) -> Void) {
        self.pathLossExponent = pathLoss
        self.txPowerRef = txPower
        self.hapticsEnabled = haptics
        self.onLog = logger
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: nil)
        }
    }

    func updateCalibration(pathLoss: Double, txPower: Double, haptics: Bool) {
        self.pathLossExponent = pathLoss
        self.txPowerRef = txPower
        self.hapticsEnabled = haptics
    }

    func toggleScan() {
        guard let central = centralManager else { return }
        if isScanning {
            central.stopScan()
            isScanning = false
            onLog?("BLE: Stopped radar scan")
        } else if central.state == .poweredOn {
            isScanning = true
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            onLog?("BLE: Radar sweeping 2.4GHz BLE beacons...")
        }
    }

    func clearNodes() {
        peripherals.removeAll()
    }

    func togglePin(id: UUID) {
        if let idx = peripherals.firstIndex(where: { $0.id == id }) {
            peripherals[idx].isPinned.toggle()
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DispatchQueue.main.async {
            switch central.state {
            case .poweredOn:
                self.isBluetoothReady = true
                self.bluetoothStateText = "Bluetooth Sẵn sàng"
            case .poweredOff:
                self.isBluetoothReady = false
                self.isScanning = false
                self.bluetoothStateText = "Bluetooth đang tắt — hãy bật trong Control Center"
            case .unauthorized:
                self.isBluetoothReady = false
                self.bluetoothStateText = "Chưa cấp quyền Bluetooth trong Cài đặt"
            case .unsupported:
                self.isBluetoothReady = false
                self.bluetoothStateText = "Thiết bị không hỗ trợ BLE"
            default:
                self.isBluetoothReady = false
                self.bluetoothStateText = "Đang kiểm tra trạng thái Bluetooth..."
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rawRssi = RSSI.intValue
        guard rawRssi < 0 && rawRssi > -110 else { return }

        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Unnamed Beacon"
        let txLevel = (advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber)?.doubleValue ?? txPowerRef
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let (vendor, hint) = decodeManufacturer(mfgData)

        DispatchQueue.main.async {
            let now = Date()
            if let idx = self.peripherals.firstIndex(where: { $0.id == peripheral.identifier }) {
                let prev = self.peripherals[idx]
                let smoothed = prev.smoothedRssi * 0.7 + Double(rawRssi) * 0.3
                let dist = self.estimateDistance(rssi: smoothed, txPower: txLevel)
                self.peripherals[idx].name = advName == "Unnamed Beacon" ? prev.name : advName
                self.peripherals[idx].rssi = rawRssi
                self.peripherals[idx].smoothedRssi = smoothed
                self.peripherals[idx].estimatedDistanceMeters = dist
                self.peripherals[idx].manufacturerName = vendor != "Unknown" ? vendor : prev.manufacturerName
                self.peripherals[idx].hint = hint.isEmpty ? prev.hint : hint
                self.peripherals[idx].lastUpdated = now

                if prev.isPinned && self.hapticsEnabled && Double(rawRssi) > prev.smoothedRssi + 2.0 && now.timeIntervalSince(self.lastHapticTime) > 0.6 {
                    self.hapticGenerator.impactOccurred()
                    self.lastHapticTime = now
                }
            } else {
                let dist = self.estimateDistance(rssi: Double(rawRssi), txPower: txLevel)
                let node = BlePeripheralNode(
                    id: peripheral.identifier,
                    name: advName,
                    rssi: rawRssi,
                    smoothedRssi: Double(rawRssi),
                    estimatedDistanceMeters: dist,
                    manufacturerName: vendor,
                    hint: hint,
                    serviceUUIDs: services,
                    lastUpdated: now
                )
                self.peripherals.append(node)
            }
            self.peripherals.sort {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return $0.smoothedRssi > $1.smoothedRssi
            }
        }
    }

    private func estimateDistance(rssi: Double, txPower: Double) -> Double {
        let ratio = (txPower - rssi) / (10.0 * max(1.6, pathLossExponent))
        let meters = pow(10.0, ratio)
        return min(60.0, max(0.1, meters))
    }

    private func decodeManufacturer(_ data: Data?) -> (vendor: String, hint: String) {
        guard let data, data.count >= 2 else { return ("Unknown", "") }
        let companyID = UInt16(data[0]) | (UInt16(data[1]) << 8)
        switch companyID {
        case 0x004C:
            var hint = "Apple Ecosystem"
            if data.count >= 3 {
                switch data[2] {
                case 0x07: hint = "AirPods / Beats Audio"
                case 0x12: hint = "Find My / AirTag Beacon"
                case 0x10: hint = "iPhone / Nearby Info"
                case 0x09: hint = "AirPlay Target"
                case 0x02: hint = "iBeacon"
                default: break
                }
            }
            return ("Apple Inc.", hint)
        case 0x0075: return ("Samsung Electronics", "Galaxy / SmartThings")
        case 0x00E0: return ("Google LLC", "Fast Pair / Cast")
        case 0x038F: return ("Xiaomi Inc.", "Mi Band / IoT")
        case 0x012D: return ("Sony Corp.", "Audio / Bravia")
        case 0x0006: return ("Microsoft", "Windows / Surface")
        case 0x0087: return ("Garmin", "Wearable GPS")
        case 0x0059: return ("Nordic Semi", "IoT Sensor")
        case 0x067C: return ("Tile Inc.", "Tracker Tag")
        default:
            return (String(format: "Vendor 0x%04X", companyID), "")
        }
    }
}
