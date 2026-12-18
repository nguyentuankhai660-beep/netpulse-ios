import SwiftUI

@main
struct NetPulseApp: App {
    @StateObject private var settings = AppSettingsStore()
    @StateObject private var doctor = NetworkDoctorService()
    @StateObject private var lan = LanScannerService()
    @StateObject private var ble = BleRadarService()
    @StateObject private var toolkit = ToolkitService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(doctor)
                .environmentObject(lan)
                .environmentObject(ble)
                .environmentObject(toolkit)
                .preferredColorScheme(settings.isTerminal ? .dark : nil)
        }
    }
}
