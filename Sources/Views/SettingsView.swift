import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var ble: BleRadarService
    @Binding var showConsoleFeed: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Giao diện ứng dụng") {
                    Picker("Chế độ hiển thị", selection: $settings.themeMode) {
                        ForEach(UIThemeMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if settings.isTerminal {
                        Picker("Màu Phosphor Terminal", selection: $settings.terminalAccent) {
                            ForEach(TerminalAccent.allCases, id: \.self) { accent in
                                Text(accent.title).tag(accent)
                            }
                        }
                        Toggle("Hiện luồng Log trực tiếp ở trên", isOn: $showConsoleFeed)
                    }
                }

                Section("Thông số đo mạng & Radar") {
                    VStack(alignment: .leading) {
                        Text("Chu kỳ ping liên tục: \(String(format: "%.1f", settings.pingIntervalSec)) giây")
                        Slider(value: $settings.pingIntervalSec, in: 0.5...5.0, step: 0.5)
                    }

                    TextField("DNS tùy chỉnh (IPv4)", text: $settings.customDnsIP)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 14, design: .monospaced))

                    VStack(alignment: .leading) {
                        Text("Hệ số suy hao RSSI (N): \(String(format: "%.1f", settings.rssiPathLoss))")
                        Slider(value: $settings.rssiPathLoss, in: 1.8...3.6, step: 0.1)
                            .onChange(of: settings.rssiPathLoss) { newVal in
                                ble.updateCalibration(pathLoss: newVal, txPower: settings.rssiTxPower, haptics: settings.hapticsEnabled)
                            }
                    }

                    Toggle("Rung phản hồi khi lại gần thiết bị BLE", isOn: $settings.hapticsEnabled)
                        .onChange(of: settings.hapticsEnabled) { newVal in
                            ble.updateCalibration(pathLoss: settings.rssiPathLoss, txPower: settings.rssiTxPower, haptics: newVal)
                        }
                }

                Section("Quyền & SideStore") {
                    Button("Mở Cài đặt quyền iOS của App") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    LabeledContent("Tương thích SideStore", value: "Single-Target · 0 Paid Entitlements")
                    LabeledContent("Phiên bản tối thiểu", value: "iOS 16.0+")
                }
            }
            .scrollContentBackground(settings.isTerminal ? .hidden : .automatic)
            .background(settings.canvasColor.ignoresSafeArea())
            .navigationTitle(settings.isTerminal ? "SYS_CONFIG" : "Cài đặt")
        }
    }
}
