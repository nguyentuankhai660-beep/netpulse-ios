import SwiftUI

struct BleRadarView: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var ble: BleRadarService

    @State private var selectedNode: BlePeripheralNode?
    @State private var hideUnnamed = false
    @State private var sweepAngle: Double = 0

    private var visibleNodes: [BlePeripheralNode] {
        ble.peripherals.filter { !hideUnnamed || $0.name != "Unnamed Beacon" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    radarCanvasCard
                    deviceListCard
                }
                .padding(16)
            }
            .background(settings.canvasColor.ignoresSafeArea())
            .navigationTitle(settings.isTerminal ? "BLE_RADAR" : "Radar Bluetooth")
            .onAppear {
                ble.prepare(pathLoss: settings.rssiPathLoss, txPower: settings.rssiTxPower, haptics: settings.hapticsEnabled) {
                    settings.appendLog($0)
                }
            }
            .sheet(item: $selectedNode) { node in
                BleProximitySheet(nodeID: node.id)
            }
        }
    }

    private var radarCanvasCard: some View {
        ThemedSurface {
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ble.bluetoothStateText)
                            .font(settings.bodyFont(13, weight: .semibold))
                            .foregroundStyle(settings.primaryText)
                        Text("Tìm thấy \(visibleNodes.count) thiết bị phát BLE xung quanh")
                            .font(settings.bodyFont(12))
                            .foregroundStyle(settings.secondaryText)
                    }
                    Spacer()
                    Button {
                        ble.toggleScan()
                    } label: {
                        Text(ble.isScanning ? "Dừng quét" : "Bật Radar")
                            .font(settings.bodyFont(13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(ble.isScanning ? Color.red.opacity(0.18) : settings.accentColor)
                            .foregroundStyle(ble.isScanning ? Color.red : (settings.isTerminal ? Color.black : Color.white))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(!ble.isBluetoothReady)
                }

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !ble.isScanning)) { timeline in
                    Canvas { ctx, size in
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                        let maxR = min(size.width, size.height) / 2 - 10
                        let ringColor = settings.accentColor.opacity(0.28)

                        for factor in [0.33, 0.66, 1.0] {
                            let r = maxR * factor
                            ctx.stroke(
                                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                                with: .color(ringColor),
                                lineWidth: 1
                            )
                        }

                        var cross = Path()
                        cross.move(to: CGPoint(x: center.x - maxR, y: center.y))
                        cross.addLine(to: CGPoint(x: center.x + maxR, y: center.y))
                        cross.move(to: CGPoint(x: center.x, y: center.y - maxR))
                        cross.addLine(to: CGPoint(x: center.x, y: center.y + maxR))
                        ctx.stroke(cross, with: .color(ringColor.opacity(0.5)), lineWidth: 0.8)

                        if ble.isScanning {
                            let sec = timeline.date.timeIntervalSinceReferenceDate
                            let angle = (sec * 1.8).truncatingRemainder(dividingBy: Double.pi * 2)
                            var ray = Path()
                            ray.move(to: center)
                            ray.addLine(to: CGPoint(x: center.x + cos(angle) * maxR, y: center.y + sin(angle) * maxR))
                            ctx.stroke(ray, with: .color(settings.accentColor), lineWidth: 2)
                        }

                        for node in visibleNodes.prefix(18) {
                            let normDist = min(1.0, max(0.08, (abs(node.smoothedRssi) - 35.0) / 65.0))
                            let hashAngle = Double(abs(node.id.uuidString.hashValue % 360)) * Double.pi / 180.0
                            let x = center.x + cos(hashAngle) * maxR * normDist
                            let y = center.y + sin(hashAngle) * maxR * normDist
                            let dotRect = CGRect(x: x - 4, y: y - 4, width: 8, height: 8)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(node.isPinned ? Color.orange : settings.accentColor))
                        }
                    }
                    .frame(height: 210)
                }

                HStack {
                    Toggle("Ẩn thiết bị không tên", isOn: $hideUnnamed)
                        .font(settings.bodyFont(12))
                        .tint(settings.accentColor)
                    Spacer()
                    Button("Xoá cũ") { ble.clearNodes() }
                        .font(settings.bodyFont(12, weight: .medium))
                        .foregroundStyle(settings.secondaryText)
                }
            }
        }
    }

    private var deviceListCard: some View {
        ThemedSurface(padding: 0) {
            if visibleNodes.isEmpty {
                Text("Bật Radar để dò tai nghe, AirTag, đồng hồ và các thiết bị Bluetooth gần bạn.")
                    .font(settings.bodyFont(13))
                    .foregroundStyle(settings.secondaryText)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visibleNodes.enumerated()), id: \.element.id) { idx, node in
                        Button {
                            selectedNode = node
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(node.name)
                                            .font(settings.bodyFont(14, weight: .semibold))
                                            .foregroundStyle(settings.primaryText)
                                            .lineLimit(1)
                                        if node.isPinned {
                                            Text("GHIM")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(Color.orange)
                                        }
                                    }
                                    Text("\(node.manufacturerName)\(node.hint.isEmpty ? "" : " · " + node.hint)")
                                        .font(settings.bodyFont(12))
                                        .foregroundStyle(settings.secondaryText)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(format: "~%.1fm", node.estimatedDistanceMeters))
                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                        .foregroundStyle(settings.accentColor)
                                    Text("\(node.rssi) dBm")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(settings.secondaryText)
                                }
                            }
                            .padding(14)
                        }
                        if idx < visibleNodes.count - 1 {
                            Divider().overlay(settings.borderColor)
                        }
                    }
                }
            }
        }
    }
}

struct BleProximitySheet: View {
    @EnvironmentObject var settings: AppSettingsStore
    @EnvironmentObject var ble: BleRadarService
    @Environment(\.dismiss) var dismiss
    let nodeID: UUID

    private var node: BlePeripheralNode? {
        ble.peripherals.first(where: { $0.id == nodeID })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let node {
                    VStack(spacing: 6) {
                        Text(node.name)
                            .font(settings.titleFont(22, weight: .bold))
                        Text("\(node.manufacturerName) · \(node.hint.isEmpty ? "BLE Beacon" : node.hint)")
                            .font(settings.bodyFont(13))
                            .foregroundStyle(.secondary)
                    }

                    let strength = min(1.0, max(0.05, (100.0 + node.smoothedRssi) / 65.0))
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 14)
                        Circle()
                            .trim(from: 0, to: strength)
                            .stroke(settings.accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 4) {
                            Text(String(format: "%.1f m", node.estimatedDistanceMeters))
                                .font(.system(size: 34, weight: .bold, design: .monospaced))
                            Text("\(node.rssi) dBm")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 190, height: 190)

                    Button {
                        ble.togglePin(id: node.id)
                    } label: {
                        Label(node.isPinned ? "Bỏ ghim & tắt rung tiệm cận" : "Ghim & bật rung khi tiến gần", systemImage: node.isPinned ? "pin.slash" : "pin.fill")
                            .font(settings.bodyFont(14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(settings.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(.horizontal)

                    if !node.serviceUUIDs.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Service UUIDs")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text(node.serviceUUIDs.joined(separator: ", "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    }
                } else {
                    Text("Thiết bị đã ngắt tín hiệu.")
                }
                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Dò khoảng cách BLE")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
