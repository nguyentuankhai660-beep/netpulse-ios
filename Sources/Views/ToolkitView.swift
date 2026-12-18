import SwiftUI
import UIKit

struct ToolkitView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var doctor: NetworkDoctorService
    @EnvironmentObject var toolkit: ToolkitService

    @State private var selectedTool = 0
    @State private var inspectUrl = "https://cloudflare.com"
    @State private var wolMac = "AA:BB:CC:11:22:33"
    @State private var cidrIP = "192.168.1.0"
    @State private var cidrPrefix = 24
    @State private var copiedHistory = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Công cụ", selection: $selectedTool) {
                        Text("TLS/HTTP").tag(0)
                        Text("Wake-on-LAN").tag(1)
                        Text("Subnet").tag(2)
                        Text("Nhật ký").tag(3)
                    }
                    .pickerStyle(.segmented)

                    switch selectedTool {
                    case 0: httpInspectorCard
                    case 1: wolCard
                    case 2: subnetCard
                    default: historyCard
                    }
                }
                .padding(16)
            }
            .background(settings.canvasColor.ignoresSafeArea())
            .navigationTitle(settings.isTerminal ? "NET_TOOLKIT" : "Bộ đồ nghề")
        }
    }

    private var httpInspectorCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading("HTTP & TLS Handshake Inspector", subtitle: "Đo thời gian DNS, TCP, TLS và xem HTTP Headers")
                HStack(spacing: 8) {
                    TextField("https://example.com", text: $inspectUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .padding(10)
                        .background(settings.canvasColor)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button {
                        toolkit.inspectEndpoint(urlString: inspectUrl) { settings.appendLog($0) }
                    } label: {
                        Text(toolkit.isProbingHttp ? "..." : "Kiểm tra")
                            .font(settings.bodyFont(13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(settings.accentColor)
                            .foregroundStyle(settings.isTerminal ? Color.black : Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                if let err = toolkit.httpError {
                    Text(err).font(settings.bodyFont(12)).foregroundStyle(.red)
                }

                if let res = toolkit.httpResult {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("HTTP \(res.statusCode) · \(res.tlsProtocol)")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(settings.accentColor)
                            Spacer()
                            Text(String(format: "Tổng: %.0f ms", res.totalMs))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(settings.secondaryText)
                        }

                        HStack(spacing: 10) {
                            timingChip("DNS", res.dnsMs)
                            timingChip("TCP", res.tcpMs)
                            timingChip("TLS", res.tlsMs)
                            timingChip("TTFB", res.ttfbMs)
                        }

                        Divider().overlay(settings.borderColor)
                        ForEach(res.headers.prefix(12), id: \.0) { header in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(header.0).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(settings.secondaryText)
                                Text(header.1).font(.system(size: 11, design: .monospaced)).foregroundStyle(settings.primaryText).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
    }

    private var wolCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading("Wake-on-LAN (Magic Packet)", subtitle: "Gửi gói UDP cổng 9 đánh thức PC trong cùng mạng Wi-Fi")
                TextField("MAC Address (AA:BB:CC:11:22:33)", text: $wolMac)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(size: 14, design: .monospaced))
                    .padding(10)
                    .background(settings.canvasColor)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                let broadcast = "\(doctor.interfaceInfo.subnetPrefix).255"
                Button {
                    toolkit.sendWakeOnLan(macAddress: wolMac, broadcastIP: broadcast) { settings.appendLog($0) }
                } label: {
                    Text("Gửi Magic Packet tới \(broadcast)")
                        .font(settings.bodyFont(13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(settings.accentColor)
                        .foregroundStyle(settings.isTerminal ? Color.black : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let status = toolkit.wolStatus {
                    Text(status)
                        .font(settings.bodyFont(12))
                        .foregroundStyle(settings.primaryText)
                }
            }
        }
    }

    private var subnetCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading("CIDR / Subnet Calculator", subtitle: "Tính dải IP, Netmask và Broadcast tức thì")
                HStack {
                    TextField("192.168.1.0", text: $cidrIP)
                        .font(.system(size: 14, design: .monospaced))
                        .padding(10)
                        .background(settings.canvasColor)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Stepper("/\(cidrPrefix)", value: $cidrPrefix, in: 8...32)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }

                if let calc = toolkit.calculateSubnet(ip: cidrIP, cidr: cidrPrefix) {
                    VStack(spacing: 6) {
                        subnetRow("Network", calc.network)
                        subnetRow("Netmask", calc.netmask)
                        subnetRow("Broadcast", calc.broadcast)
                        subnetRow("Usable Hosts", "\(calc.usableHosts)")
                        subnetRow("Host Range", calc.range)
                    }
                }
            }
        }
    }

    private var historyCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeading("Lịch sử chẩn đoán", subtitle: "Lưu cục bộ trên iPhone")
                    if !toolkit.history.isEmpty {
                        Button(copiedHistory ? "Đã copy" : "Copy MD") {
                            UIPasteboard.general.string = toolkit.exportReportMarkdown()
                            copiedHistory = true
                        }
                        .font(settings.bodyFont(12, weight: .semibold))
                        .foregroundStyle(settings.accentColor)
                    }
                }

                if toolkit.history.isEmpty {
                    Text("Chưa có phiên đo nào được lưu. Hãy chạy Chẩn đoán ở tab đầu tiên.")
                        .font(settings.bodyFont(13))
                        .foregroundStyle(settings.secondaryText)
                } else {
                    ForEach(toolkit.history) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.connectionType)
                                    .font(settings.bodyFont(13, weight: .semibold))
                                    .foregroundStyle(settings.primaryText)
                                Spacer()
                                Text("Bloat: \(item.bufferbloatGrade)")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(settings.accentColor)
                            }
                            Text(String(format: "GW: %.0fms · WAN: %.0fms · %.1f Mbps · DNS: %@", item.gatewayMs, item.internetMs, item.downloadMbps, item.fastestDns))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(settings.secondaryText)
                        }
                        .padding(.vertical, 4)
                        Divider().overlay(settings.borderColor)
                    }

                    Button("Xoá toàn bộ lịch sử", role: .destructive) {
                        toolkit.clearHistory()
                    }
                    .font(settings.bodyFont(12))
                }
            }
        }
    }

    private func timingChip(_ label: String, _ ms: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, design: .monospaced)).foregroundStyle(settings.secondaryText)
            Text(String(format: "%.0fms", ms)).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(settings.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subnetRow(_ key: String, _ val: String) -> some View {
        HStack {
            Text(key).font(settings.bodyFont(13)).foregroundStyle(settings.secondaryText)
            Spacer()
            Text(val).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(settings.primaryText)
        }
    }
}
