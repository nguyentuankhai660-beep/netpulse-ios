import SwiftUI
import SafariServices

struct LanScannerView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var doctor: NetworkDoctorService
    @EnvironmentObject var lan: LanScannerService

    @State private var selectedDevice: LanDevice?
    @State private var showRouterSafari = false
    @State private var searchText = ""

    private var filteredDevices: [LanDevice] {
        guard !searchText.isEmpty else { return lan.devices }
        return lan.devices.filter {
            $0.ip.localizedCaseInsensitiveContains(searchText) ||
            $0.hostname.localizedCaseInsensitiveContains(searchText) ||
            $0.deviceRole.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    scannerHeaderCard
                    deviceListSection
                }
                .padding(16)
            }
            .background(settings.canvasColor.ignoresSafeArea())
            .navigationTitle(settings.isTerminal ? "LAN_SWEEP" : "Mạng LAN & Port")
            .searchable(text: $searchText, prompt: "Tìm IP, tên máy, loại thiết bị...")
            .sheet(item: $selectedDevice) { dev in
                PortScannerSheet(deviceIP: dev.ip)
            }
            .sheet(isPresented: $showRouterSafari) {
                if let url = URL(string: "http://\(doctor.interfaceInfo.gatewayIP)") {
                    RouterWebSheet(url: url)
                }
            }
        }
    }

    private var scannerHeaderCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dải mạng \(doctor.interfaceInfo.subnetPrefix).0/24")
                            .font(settings.titleFont(16, weight: .bold))
                            .foregroundStyle(settings.primaryText)
                            .monospacedDigit()
                        Text("\(lan.devices.count) thiết bị đang hoạt động · Baseline: \(lan.knownBaselineCount)")
                            .font(settings.bodyFont(12))
                            .foregroundStyle(settings.secondaryText)
                    }
                    Spacer()
                    Button {
                        lan.scanSubnet(
                            prefix: doctor.interfaceInfo.subnetPrefix,
                            gatewayIP: doctor.interfaceInfo.gatewayIP,
                            localIP: doctor.interfaceInfo.localIP
                        ) { settings.appendLog($0) }
                    } label: {
                        Text(lan.isScanning ? "Đang quét..." : "Quét LAN")
                            .font(settings.bodyFont(13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(settings.accentColor)
                            .foregroundStyle(settings.isTerminal ? Color.black : Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(lan.isScanning)
                }

                if lan.isScanning {
                    ProgressView(value: lan.scanProgress)
                        .tint(settings.accentColor)
                }

                HStack(spacing: 10) {
                    Button {
                        showRouterSafari = true
                    } label: {
                        Label("Mở trang Router", systemImage: "safari")
                            .font(settings.bodyFont(12, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(settings.accentColor.opacity(0.12))
                            .foregroundStyle(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    Button {
                        lan.saveCurrentAsBaseline { settings.appendLog($0) }
                    } label: {
                        Label("Lưu Baseline", systemImage: "checkmark.shield")
                            .font(settings.bodyFont(12, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.14))
                            .foregroundStyle(settings.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .disabled(lan.devices.isEmpty)
                }
            }
        }
    }

    private var deviceListSection: some View {
        ThemedSurface(padding: 0) {
            if filteredDevices.isEmpty {
                VStack(spacing: 8) {
                    Text(lan.isScanning ? "Đang dò từng địa chỉ IP trong mạng Wi-Fi..." : "Chưa có dữ liệu quét LAN")
                        .font(settings.bodyFont(14, weight: .medium))
                        .foregroundStyle(settings.primaryText)
                    Text("Nhấn Quét LAN để phát hiện thiết bị đang dùng chung Wi-Fi, tên Bonjour và cổng mở.")
                        .font(settings.bodyFont(12))
                        .foregroundStyle(settings.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredDevices.enumerated()), id: \.element.id) { idx, dev in
                        Button {
                            selectedDevice = dev
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(dev.hostname)
                                            .font(settings.bodyFont(14, weight: .semibold))
                                            .foregroundStyle(settings.primaryText)
                                            .lineLimit(1)
                                        if !dev.isKnownBaseline {
                                            Text("MỚI")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(Color.orange)
                                        }
                                    }
                                    Text("\(dev.ip) · \(dev.deviceRole) · \(dev.vendorGuess)")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(settings.secondaryText)
                                        .lineLimit(1)
                                    if !dev.openPorts.isEmpty {
                                        Text("Ports: \(dev.openPorts.map(String.init).joined(separator: ", "))")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(settings.accentColor)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(format: "%.0f ms", dev.latencyMs))
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(settings.primaryText)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11))
                                        .foregroundStyle(settings.secondaryText)
                                }
                            }
                            .padding(14)
                        }
                        if idx < filteredDevices.count - 1 {
                            Divider().overlay(settings.borderColor)
                        }
                    }
                }
            }
        }
    }
}

struct PortScannerSheet: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var lan: LanScannerService
    @Environment(\.dismiss) var dismiss
    let deviceIP: String

    private var device: LanDevice? {
        lan.devices.first(where: { $0.ip == deviceIP })
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Thông tin thiết bị") {
                    LabeledContent("Địa chỉ IP", value: deviceIP)
                    LabeledContent("Tên hiển thị", value: device?.hostname ?? "—")
                    LabeledContent("Phân loại", value: device?.deviceRole ?? "—")
                    if let services = device?.bonjourServices, !services.isEmpty {
                        LabeledContent("mDNS", value: services.joined(separator: ", "))
                    }
                }

                Section("Kiểm tra 14 cổng dịch vụ phổ biến") {
                    Button {
                        lan.scanPorts(for: deviceIP) { settings.appendLog($0) }
                    } label: {
                        HStack {
                            Text(lan.scanningPortsForIP == deviceIP ? "Đang quét cổng..." : "Quét toàn bộ 14 cổng TCP")
                            Spacer()
                            if lan.scanningPortsForIP == deviceIP { ProgressView() }
                        }
                    }

                    ForEach(LanScannerService.commonPorts, id: \.port) { item in
                        let isOpen = device?.openPorts.contains(item.port) ?? false
                        HStack {
                            Text("Port \(item.port)")
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            Text("· \(item.label)")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(isOpen ? "MỞ" : "Đóng")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(isOpen ? Color.green : Color.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Quét Port")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
}

struct RouterWebSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}
