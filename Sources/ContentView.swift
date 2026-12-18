import SwiftUI

struct ContentView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @State private var selectedTab: Int = 0
    @State private var showConsoleFeed = false

    var body: some View {
        VStack(spacing: 0) {
            if settings.isTerminal && showConsoleFeed {
                terminalConsoleDrawer
            }

            TabView(selection: $selectedTab) {
                NetDoctorView()
                    .tabItem {
                        Label("Bắt bệnh", systemImage: "waveform.path.ecg")
                    }
                    .tag(0)

                LanScannerView()
                    .tabItem {
                        Label("LAN & Port", systemImage: "network")
                    }
                    .tag(1)

                BleRadarView()
                    .tabItem {
                        Label("BLE Radar", systemImage: "dot.radiowaves.left.and.right")
                    }
                    .tag(2)

                ToolkitView()
                    .tabItem {
                        Label("Tiện ích", systemImage: "wrench.and.screwdriver")
                    }
                    .tag(3)

                SettingsView(showConsoleFeed: $showConsoleFeed)
                    .tabItem {
                        Label("Cài đặt", systemImage: "slider.horizontal.3")
                    }
                    .tag(4)
            }
            .tint(settings.accentColor)
        }
        .background(settings.canvasColor.ignoresSafeArea())
    }

    private var terminalConsoleDrawer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("LIVE TELEMETRY STREAM")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(settings.accentColor)
                Spacer()
                Button("Ẩn") { showConsoleFeed = false }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(settings.secondaryText)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(settings.terminalLogs.suffix(6), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(settings.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 74)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.92))
        .overlay(Rectangle().frame(height: 1).foregroundStyle(settings.accentColor.opacity(0.35)), alignment: .bottom)
    }
}
