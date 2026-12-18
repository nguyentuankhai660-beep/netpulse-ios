import SwiftUI
import UIKit

struct NetDoctorView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var doctor: NetworkDoctorService
    @EnvironmentObject var toolkit: ToolkitService

    @State private var copiedDnsIP: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    interfaceOverviewCard
                    latencySparklineCard
                    bufferbloatCard
                    dnsBenchmarkCard
                    regionalPingCard
                }
                .padding(16)
            }
            .background(settings.canvasColor.ignoresSafeArea())
            .navigationTitle(settings.isTerminal ? "NET_DOCTOR" : "Bắt bệnh Wi-Fi")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        doctor.refreshInterfaceInfo()
                        settings.appendLog("IF: Refreshed \(doctor.interfaceInfo.localIP)")
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var interfaceOverviewCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doctor.interfaceInfo.connectionType)
                            .font(settings.titleFont(18, weight: .bold))
                            .foregroundStyle(settings.primaryText)
                        Text("IP: \(doctor.interfaceInfo.localIP) · Gateway: \(doctor.interfaceInfo.gatewayIP)")
                            .font(settings.bodyFont(12))
                            .foregroundStyle(settings.secondaryText)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button {
                        doctor.runFullDiagnosis(customDns: settings.customDnsIP) { msg in
                            settings.appendLog(msg)
                        } onComplete: { entry in
                            toolkit.appendHistory(entry)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if doctor.isRunningDiagnosis {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(doctor.isRunningDiagnosis ? "Đang đo..." : "Chẩn đoán")
                                .font(settings.bodyFont(13, weight: .semibold))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(settings.accentColor)
                        .foregroundStyle(settings.isTerminal ? Color.black : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: settings.isTerminal ? 6 : 12, style: .continuous))
                    }
                    .disabled(doctor.isRunningDiagnosis)
                }

                Divider().overlay(settings.borderColor)

                Text(doctor.diagnosisVerdict)
                    .font(settings.bodyFont(13))
                    .foregroundStyle(settings.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var latencySparklineCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeading("Độ trễ Router vs Internet", subtitle: "So sánh ping nội bộ và 1.1.1.1 để khoanh vùng lag")
                    Button {
                        doctor.togglePingMonitor(interval: settings.pingIntervalSec) { msg in
                            settings.appendLog(msg)
                        }
                    } label: {
                        Text(doctor.isMonitoringPing ? "Dừng đo" : "Đo liên tục")
                            .font(settings.bodyFont(12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(doctor.isMonitoringPing ? Color.red.opacity(0.16) : settings.accentColor.opacity(0.14))
                            .foregroundStyle(doctor.isMonitoringPing ? Color.red : settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                HStack(spacing: 12) {
                    metricTile(label: "Router GW", value: String(format: "%.1f ms", doctor.avgGatewayMs))
                    metricTile(label: "Internet", value: String(format: "%.1f ms", doctor.avgInternetMs))
                    metricTile(label: "Jitter", value: String(format: "%.1f ms", doctor.jitterMs))
                    metricTile(label: "Loss", value: String(format: "%.0f%%", doctor.packetLossPct))
                }

                DualLatencyChart(samples: doctor.samples, accent: settings.accentColor, gridColor: settings.borderColor)
                    .frame(height: 110)
            }
        }
    }

    private var bufferbloatCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeading("Kiểm tra Bufferbloat", subtitle: "Đo độ vọt ping khi tải băng thông tối đa")
                    Button {
                        doctor.runBufferbloatTest { settings.appendLog($0) }
                    } label: {
                        Text(doctor.isRunningBufferbloat ? "Đang tải..." : "Chạy test")
                            .font(settings.bodyFont(12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(settings.accentColor.opacity(0.14))
                            .foregroundStyle(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .disabled(doctor.isRunningBufferbloat)
                }

                if let bloat = doctor.bufferbloatResult {
                    HStack(spacing: 16) {
                        Text(bloat.grade)
                            .font(settings.metricFont(34, weight: .bold))
                            .foregroundStyle(gradeColor(bloat.grade))
                            .frame(width: 64, height: 64)
                            .background(gradeColor(bloat.grade).opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "Idle: %.0f ms -> Loaded: %.0f ms (+%.0f ms)", bloat.idleLatencyMs, bloat.loadedLatencyMs, bloat.deltaMs))
                                .font(settings.bodyFont(13, weight: .semibold))
                                .foregroundStyle(settings.primaryText)
                                .monospacedDigit()
                            Text(String(format: "Tốc độ tải đo được: %.1f Mbps", bloat.downloadMbps))
                                .font(settings.bodyFont(12))
                                .foregroundStyle(settings.secondaryText)
                                .monospacedDigit()
                            Text(bloat.summary)
                                .font(settings.bodyFont(12))
                                .foregroundStyle(settings.secondaryText)
                        }
                    }
                } else {
                    Text("Chưa có dữ liệu Bufferbloat. Nhấn Chạy test để kiểm tra xem Router có bị nghẽn hàng đợi khi tải nặng không.")
                        .font(settings.bodyFont(13))
                        .foregroundStyle(settings.secondaryText)
                }
            }
        }
    }

    private var dnsBenchmarkCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeading("Đua tốc độ DNS (UDP/53)", subtitle: "Chạm để copy IP DNS nhanh nhất vào Cài đặt Wi-Fi")
                    Button {
                        doctor.runDnsBenchmark(customDns: settings.customDnsIP) { settings.appendLog($0) }
                    } label: {
                        Text(doctor.isRunningDns ? "Đang đo..." : "Đo DNS")
                            .font(settings.bodyFont(12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(settings.accentColor.opacity(0.14))
                            .foregroundStyle(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .disabled(doctor.isRunningDns)
                }

                ForEach(Array(doctor.dnsResults.enumerated()), id: \.element.id) { index, item in
                    Button {
                        UIPasteboard.general.string = item.ip
                        copiedDnsIP = item.ip
                        settings.appendLog("CLIP: Copied DNS \(item.ip)")
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(index == 0 && item.latencyMs != nil ? "\(item.name) (Nhanh nhất)" : item.name)
                                    .font(settings.bodyFont(14, weight: .semibold))
                                    .foregroundStyle(index == 0 && item.latencyMs != nil ? settings.accentColor : settings.primaryText)
                                Text(item.ip)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(settings.secondaryText)
                            }
                            Spacer()
                            if copiedDnsIP == item.ip {
                                Text("Đã copy")
                                    .font(settings.bodyFont(11, weight: .semibold))
                                    .foregroundStyle(settings.accentColor)
                            }
                            if let ms = item.latencyMs {
                                Text(String(format: "%.1f ms", ms))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundStyle(settings.primaryText)
                            } else {
                                Text(item.errorMessage ?? "Chưa đo")
                                    .font(settings.bodyFont(12))
                                    .foregroundStyle(settings.secondaryText)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    if index < doctor.dnsResults.count - 1 {
                        Divider().overlay(settings.borderColor)
                    }
                }
            }
        }
    }

    private var regionalPingCard: some View {
        ThemedSurface {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading("Độ trễ máy chủ khu vực", subtitle: "Kiểm tra tuyến quốc tế (Singapore, Tokyo, Anycast)")
                if doctor.regionalLatencies.isEmpty {
                    Text("Chạy Chẩn đoán tổng thể để xem độ trễ tới các cụm máy chủ game & đám mây.")
                        .font(settings.bodyFont(13))
                        .foregroundStyle(settings.secondaryText)
                } else {
                    ForEach(doctor.regionalLatencies, id: \.0) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.0)
                                    .font(settings.bodyFont(13, weight: .medium))
                                    .foregroundStyle(settings.primaryText)
                                Text(row.1)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(settings.secondaryText)
                            }
                            Spacer()
                            Text(row.2 >= 0 ? String(format: "%.0f ms", row.2) : "Timeout")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(row.2 >= 0 ? settings.primaryText : Color.orange)
                        }
                    }
                }
            }
        }
    }

    private func metricTile(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(settings.bodyFont(11))
                .foregroundStyle(settings.secondaryText)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(settings.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gradeColor(_ grade: String) -> Color {
        switch grade {
        case "A+", "A": return .green
        case "B": return .orange
        default: return .red
        }
    }
}

struct DualLatencyChart: View {
    let samples: [LatencySample]
    let accent: Color
    let gridColor: Color

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Path { path in
                    for row in 0...2 {
                        let y = geo.size.height * CGFloat(row) / 2.0
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(gridColor, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                if samples.count >= 2 {
                    let maxVal = max(40.0, samples.flatMap { [$0.routerMs, $0.internetMs] }.max() ?? 40.0)
                    linePath(values: samples.map { $0.internetMs }, maxVal: maxVal, size: geo.size)
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                    linePath(values: samples.map { $0.routerMs }, maxVal: maxVal, size: geo.size)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                } else {
                    Text("Chưa có mẫu đồ thị")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func linePath(values: [Double], maxVal: Double, size: CGSize) -> Path {
        Path { path in
            guard values.count >= 2 else { return }
            let stepX = size.width / CGFloat(max(1, values.count - 1))
            for (idx, val) in values.enumerated() {
                let x = CGFloat(idx) * stepX
                let clamped = min(maxVal, max(0, val))
                let y = size.height - (CGFloat(clamped / maxVal) * (size.height - 10) + 5)
                if idx == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
    }
}
