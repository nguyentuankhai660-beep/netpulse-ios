import Foundation
import Network
import Darwin
import Combine

final class NetworkDoctorService: ObservableObject {
    @Published var interfaceInfo = NetworkInterfaceInfo()
    @Published var samples: [LatencySample] = []
    @Published var isMonitoringPing = false
    @Published var isRunningDiagnosis = false
    @Published var isRunningDns = false
    @Published var isRunningBufferbloat = false

    @Published var avgGatewayMs: Double = 0
    @Published var avgInternetMs: Double = 0
    @Published var jitterMs: Double = 0
    @Published var packetLossPct: Double = 0

    @Published var dnsResults: [DnsBenchmarkResult] = [
        DnsBenchmarkResult(id: "cloudflare", name: "Cloudflare", ip: "1.1.1.1"),
        DnsBenchmarkResult(id: "google", name: "Google DNS", ip: "8.8.8.8"),
        DnsBenchmarkResult(id: "quad9", name: "Quad9", ip: "9.9.9.9"),
        DnsBenchmarkResult(id: "adguard", name: "AdGuard DNS", ip: "94.140.14.14"),
        DnsBenchmarkResult(id: "opendns", name: "OpenDNS", ip: "208.67.222.222")
    ]
    @Published var bufferbloatResult: BufferbloatResult?
    @Published var regionalLatencies: [(String, String, Double)] = []
    @Published var diagnosisVerdict: String = "Bấm \"Chẩn đoán toàn diện\" để kiểm tra Wi-Fi, Bufferbloat và DNS."

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "np.path.monitor")
    private var pingTimer: Timer?
    private var totalProbes = 0
    private var lostProbes = 0
    private var sampleCounter = 0

    init() {
        startPathObserver()
        refreshInterfaceInfo()
    }

    deinit {
        pathMonitor.cancel()
        pingTimer?.invalidate()
    }

    private func startPathObserver() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                if path.usesInterfaceType(.wifi) {
                    self.interfaceInfo.connectionType = "Wi-Fi"
                } else if path.usesInterfaceType(.cellular) {
                    self.interfaceInfo.connectionType = "Cellular (4G/5G)"
                } else if path.usesInterfaceType(.wiredEthernet) {
                    self.interfaceInfo.connectionType = "Ethernet"
                } else {
                    self.interfaceInfo.connectionType = path.status == .satisfied ? "Khác" : "Mất kết nối"
                }
                self.interfaceInfo.isExpensive = path.isExpensive
                self.interfaceInfo.isConstrained = path.isConstrained
                self.refreshInterfaceInfo()
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func refreshInterfaceInfo() {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return }
        defer { freeifaddrs(firstAddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                if name == "en0" || name == "en1" || interfaceInfo.localIP == "—" {
                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostBuffer)
                        var mask = "255.255.255.0"
                        if let netmask = current.pointee.ifa_netmask {
                            var maskBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                            if getnameinfo(netmask, socklen_t(netmask.pointee.sa_len), &maskBuffer, socklen_t(maskBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                                mask = String(cString: maskBuffer)
                            }
                        }
                        let parts = ip.split(separator: ".")
                        let prefix = parts.count == 4 ? "\(parts[0]).\(parts[1]).\(parts[2])" : "192.168.1"
                        let gw = "\(prefix).1"
                        DispatchQueue.main.async {
                            self.interfaceInfo.interfaceName = name
                            self.interfaceInfo.localIP = ip
                            self.interfaceInfo.subnetMask = mask
                            self.interfaceInfo.subnetPrefix = prefix
                            self.interfaceInfo.gatewayIP = gw
                        }
                        if name == "en0" { break }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
    }

    func togglePingMonitor(interval: Double, logger: ((String) -> Void)? = nil) {
        if isMonitoringPing {
            pingTimer?.invalidate()
            pingTimer = nil
            isMonitoringPing = false
            logger?("PING: Stopped dual-path latency monitor")
        } else {
            isMonitoringPing = true
            logger?("PING: Started dual-path monitor (GW \(interfaceInfo.gatewayIP) vs 1.1.1.1)")
            runSinglePingCycle()
            pingTimer = Timer.scheduledTimer(withTimeInterval: max(0.5, interval), repeats: true) { [weak self] _ in
                self?.runSinglePingCycle()
            }
        }
    }

    private func runSinglePingCycle() {
        let gw = interfaceInfo.gatewayIP
        Task {
            async let gwLatency = Self.measureTcpConnect(host: gw, ports: [80, 443, 53, 8080], timeout: 1.2)
            async let wanLatency = Self.measureTcpConnect(host: "1.1.1.1", ports: [443, 80], timeout: 1.5)
            let (rMs, iMs) = await (gwLatency, wanLatency)

            await MainActor.run {
                self.totalProbes += 1
                if iMs == nil { self.lostProbes += 1 }

                let routerVal = rMs ?? 0
                let internetVal = iMs ?? 0
                self.sampleCounter += 1
                self.samples.append(LatencySample(index: self.sampleCounter, routerMs: routerVal, internetMs: internetVal))
                if self.samples.count > 40 {
                    self.samples.removeFirst(self.samples.count - 40)
                }

                let validGw = self.samples.map { $0.routerMs }.filter { $0 > 0 }
                let validWan = self.samples.map { $0.internetMs }.filter { $0 > 0 }
                self.avgGatewayMs = validGw.isEmpty ? 0 : validGw.reduce(0, +) / Double(validGw.count)
                self.avgInternetMs = validWan.isEmpty ? 0 : validWan.reduce(0, +) / Double(validWan.count)
                self.packetLossPct = self.totalProbes > 0 ? (Double(self.lostProbes) / Double(self.totalProbes)) * 100.0 : 0

                if validWan.count >= 2 {
                    var diffs: [Double] = []
                    for idx in 1..<validWan.count {
                        diffs.append(abs(validWan[idx] - validWan[idx - 1]))
                    }
                    self.jitterMs = diffs.reduce(0, +) / Double(diffs.count)
                }
            }
        }
    }

    func runFullDiagnosis(customDns: String, logger: @escaping (String) -> Void, onComplete: @escaping (DiagnosticHistoryEntry) -> Void) {
        guard !isRunningDiagnosis else { return }
        isRunningDiagnosis = true
        refreshInterfaceInfo()
        samples.removeAll()
        totalProbes = 0
        lostProbes = 0
        logger("DIAG: Starting full network diagnostic suite...")

        Task {
            for _ in 0..<8 {
                let gw = interfaceInfo.gatewayIP
                async let r = Self.measureTcpConnect(host: gw, ports: [80, 443, 53], timeout: 1.0)
                async let w = Self.measureTcpConnect(host: "1.1.1.1", ports: [443], timeout: 1.5)
                let (rMs, wMs) = await (r, w)
                await MainActor.run {
                    self.totalProbes += 1
                    if wMs == nil { self.lostProbes += 1 }
                    self.sampleCounter += 1
                    self.samples.append(LatencySample(index: self.sampleCounter, routerMs: rMs ?? 0, internetMs: wMs ?? 0))
                    let validGw = self.samples.map { $0.routerMs }.filter { $0 > 0 }
                    let validWan = self.samples.map { $0.internetMs }.filter { $0 > 0 }
                    self.avgGatewayMs = validGw.isEmpty ? 0 : validGw.reduce(0, +) / Double(validGw.count)
                    self.avgInternetMs = validWan.isEmpty ? 0 : validWan.reduce(0, +) / Double(validWan.count)
                    self.packetLossPct = (Double(self.lostProbes) / Double(max(1, self.totalProbes))) * 100
                    if validWan.count >= 2 {
                        let diffs = (1..<validWan.count).map { abs(validWan[$0] - validWan[$0 - 1]) }
                        self.jitterMs = diffs.reduce(0, +) / Double(diffs.count)
                    }
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }

            await runDnsBenchmarkInternal(customDns: customDns, logger: logger)
            await runBufferbloatInternal(logger: logger)
            await runRegionalChecks()

            await MainActor.run {
                self.updateVerdict()
                self.isRunningDiagnosis = false
                let fastest = self.dnsResults.filter { $0.latencyMs != nil }.min(by: { ($0.latencyMs ?? 9999) < ($1.latencyMs ?? 9999) })
                let entry = DiagnosticHistoryEntry(
                    id: UUID(),
                    timestamp: Date(),
                    connectionType: self.interfaceInfo.connectionType,
                    gatewayMs: self.avgGatewayMs,
                    internetMs: self.avgInternetMs,
                    jitterMs: self.jitterMs,
                    packetLossPct: self.packetLossPct,
                    bufferbloatGrade: self.bufferbloatResult?.grade ?? "—",
                    downloadMbps: self.bufferbloatResult?.downloadMbps ?? 0,
                    fastestDns: fastest.map { "\($0.name) (\($0.ip))" } ?? "—"
                )
                logger("DIAG: Complete — Grade \(entry.bufferbloatGrade), DNS \(entry.fastestDns)")
                onComplete(entry)
            }
        }
    }

    func runDnsBenchmark(customDns: String, logger: @escaping (String) -> Void) {
        guard !isRunningDns else { return }
        Task {
            await runDnsBenchmarkInternal(customDns: customDns, logger: logger)
        }
    }

    private func runDnsBenchmarkInternal(customDns: String, logger: @escaping (String) -> Void) async {
        await MainActor.run { isRunningDns = true }
        logger("DNS: Querying UDP/53 resolvers for apple.com...")

        var targets: [DnsBenchmarkResult] = [
            DnsBenchmarkResult(id: "cloudflare", name: "Cloudflare", ip: "1.1.1.1"),
            DnsBenchmarkResult(id: "google", name: "Google DNS", ip: "8.8.8.8"),
            DnsBenchmarkResult(id: "quad9", name: "Quad9", ip: "9.9.9.9"),
            DnsBenchmarkResult(id: "adguard", name: "AdGuard DNS", ip: "94.140.14.14"),
            DnsBenchmarkResult(id: "opendns", name: "OpenDNS", ip: "208.67.222.222")
        ]
        let trimmed = customDns.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            targets.append(DnsBenchmarkResult(id: "custom", name: "Custom DNS", ip: trimmed))
        }

        var updated: [DnsBenchmarkResult] = []
        for var item in targets {
            let result = await Self.queryUdpDns(serverIP: item.ip, domain: "apple.com")
            item.latencyMs = result.latencyMs
            item.resolvedIP = result.resolvedIP
            item.errorMessage = result.error
            updated.append(item)
        }

        updated.sort { ($0.latencyMs ?? 99999) < ($1.latencyMs ?? 99999) }

        await MainActor.run {
            self.dnsResults = updated
            self.isRunningDns = false
            if let best = updated.first, let ms = best.latencyMs {
                logger("DNS: Fastest = \(best.name) (\(best.ip)) @ \(String(format: "%.1f", ms)) ms")
            }
        }
    }

    func runBufferbloatTest(logger: @escaping (String) -> Void) {
        guard !isRunningBufferbloat else { return }
        Task {
            await runBufferbloatInternal(logger: logger)
        }
    }

    private func runBufferbloatInternal(logger: @escaping (String) -> Void) async {
        await MainActor.run { isRunningBufferbloat = true }
        logger("BLOAT: Measuring idle baseline RTT...")

        var idleSamples: [Double] = []
        for _ in 0..<5 {
            if let rtt = await Self.measureTcpConnect(host: "1.1.1.1", ports: [443], timeout: 1.5) {
                idleSamples.append(rtt)
            }
        }
        let idleAvg = idleSamples.isEmpty ? 25.0 : idleSamples.reduce(0, +) / Double(idleSamples.count)

        logger("BLOAT: Saturating downlink & sampling loaded RTT...")
        let downloadStart = DispatchTime.now()
        var totalBytes: Int64 = 0
        var loadedSamples: [Double] = []

        await withTaskGroup(of: (Int64, [Double]).self) { group in
            group.addTask {
                let bytes = await Self.downloadPayloadBytes(urlString: "https://speed.cloudflare.com/__down?bytes=12000000")
                return (bytes, [])
            }
            group.addTask {
                let bytes = await Self.downloadPayloadBytes(urlString: "https://speed.cloudflare.com/__down?bytes=12000000")
                return (bytes, [])
            }
            group.addTask {
                var rtts: [Double] = []
                for _ in 0..<10 {
                    if let ms = await Self.measureTcpConnect(host: "1.1.1.1", ports: [443], timeout: 2.0) {
                        rtts.append(ms)
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
                return (0, rtts)
            }
            for await (bytes, rtts) in group {
                totalBytes += bytes
                loadedSamples.append(contentsOf: rtts)
            }
        }

        let elapsed = max(0.5, Double(DispatchTime.now().uptimeNanoseconds - downloadStart.uptimeNanoseconds) / 1_000_000_000.0)
        let mbps = (Double(totalBytes) * 8.0) / elapsed / 1_000_000.0
        let loadedAvg = loadedSamples.isEmpty ? idleAvg : loadedSamples.reduce(0, +) / Double(loadedSamples.count)
        let delta = max(0, loadedAvg - idleAvg)

        let grade: String
        let summary: String
        switch delta {
        case ..<8:
            grade = "A+"
            summary = "Xuất sắc: Router kiểm soát hàng đợi cực tốt, gần như không nghẽn khi tải nặng."
        case ..<25:
            grade = "A"
            summary = "Rất tốt: Độ trễ tăng nhẹ khi kéo băng thông tối đa, chơi game ổn định."
        case ..<60:
            grade = "B"
            summary = "Khá: Có dấu hiệu xếp hàng gói tin; nếu vừa tải file vừa chơi game sẽ hơi giật."
        case ..<150:
            grade = "C"
            summary = "Trung bình yếu: Bị Bufferbloat rõ. Nên bật SQM / QoS trên trang cài đặt Router."
        default:
            grade = "D"
            summary = "Nghẽn cổ chai nặng: Ping vọt +\(Int(delta))ms khi tải nặng. Cần giới hạn băng thông hoặc bật QoS."
        }

        await MainActor.run {
            self.bufferbloatResult = BufferbloatResult(
                idleLatencyMs: idleAvg,
                loadedLatencyMs: loadedAvg,
                downloadMbps: mbps,
                grade: grade,
                summary: summary
            )
            self.isRunningBufferbloat = false
            logger("BLOAT: Grade \(grade) | Idle \(Int(idleAvg))ms -> Loaded \(Int(loadedAvg))ms | \(String(format: "%.1f", mbps)) Mbps")
        }
    }

    private func runRegionalChecks() async {
        let targets = [
            ("Cloudflare Edge", "1.1.1.1"),
            ("Google Anycast", "8.8.8.8"),
            ("Singapore Valve/POP", "103.10.124.1"),
            ("Tokyo Cloud", "13.112.63.251")
        ]
        var rows: [(String, String, Double)] = []
        for (label, host) in targets {
            let ms = await Self.measureTcpConnect(host: host, ports: [443, 80], timeout: 1.5) ?? -1
            rows.append((label, host, ms))
        }
        await MainActor.run {
            self.regionalLatencies = rows
        }
    }

    private func updateVerdict() {
        var issues: [String] = []
        if avgGatewayMs > 18 {
            issues.append("Ping tới Router cao (\(Int(avgGatewayMs))ms) — sóng Wi-Fi yếu/nhiễu kênh hoặc ngồi quá xa.")
        }
        if jitterMs > 12 {
            issues.append("Jitter dao động mạnh (\(String(format: "%.1f", jitterMs))ms) — dễ gặp hiện tượng giật khựng khi chơi game.")
        }
        if packetLossPct > 1.0 {
            issues.append("Có rớt gói tin (\(String(format: "%.1f", packetLossPct))%).")
        }
        if let bloat = bufferbloatResult, bloat.deltaMs > 55 {
            issues.append("Phát hiện Bufferbloat (+\(Int(bloat.deltaMs))ms khi tải nặng) — nên bật QoS/SQM trên Router.")
        }
        if issues.isEmpty {
            diagnosisVerdict = "Mạng ổn định: Độ trễ Router thấp, Jitter mượt và ít rớt gói. Bạn có thể đổi sang DNS nhanh nhất bên dưới để cải thiện tốc độ mở web."
        } else {
            diagnosisVerdict = issues.joined(separator: " ")
        }
    }

    static func measureTcpConnect(host: String, ports: [UInt16], timeout: TimeInterval) async -> Double? {
        for port in ports {
            if let ms = await singleTcpProbe(host: host, port: port, timeout: timeout) {
                return ms
            }
        }
        return nil
    }

    private static func singleTcpProbe(host: String, port: UInt16, timeout: TimeInterval) async -> Double? {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "np.probe.\(host).\(port)")
        let start = DispatchTime.now()

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var resumed = false

            func finish(_ value: Double?) {
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                connection.cancel()
                continuation.resume(returning: value)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ns = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
                    finish(Double(ns) / 1_000_000.0)
                case .failed(_), .cancelled:
                    finish(nil)
                default:
                    break
                }
            }

            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                finish(nil)
            }
        }
    }

    private static func queryUdpDns(serverIP: String, domain: String) async -> (latencyMs: Double?, resolvedIP: String?, error: String?) {
        guard let port = NWEndpoint.Port(rawValue: 53) else {
            return (nil, nil, "Invalid port")
        }
        let connection = NWConnection(host: NWEndpoint.Host(serverIP), port: port, using: .udp)
        let queue = DispatchQueue(label: "np.dns.\(serverIP)")
        let packet = buildDnsQueryPacket(domain: domain)
        let start = DispatchTime.now()

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var resumed = false

            func finish(_ ms: Double?, _ ip: String?, _ err: String?) {
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                connection.cancel()
                continuation.resume(returning: (ms, ip, err))
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: packet, completion: .contentProcessed { sendErr in
                        if let sendErr {
                            finish(nil, nil, sendErr.localizedDescription)
                            return
                        }
                        connection.receiveMessage { data, _, _, recvErr in
                            if let data, data.count >= 12 {
                                let ns = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
                                let ip = parseFirstIPv4(from: data)
                                finish(Double(ns) / 1_000_000.0, ip ?? "OK", nil)
                            } else {
                                finish(nil, nil, recvErr?.localizedDescription ?? "No reply")
                            }
                        }
                    })
                case .failed(let err):
                    finish(nil, nil, err.localizedDescription)
                default:
                    break
                }
            }

            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2.0) {
                finish(nil, nil, "Timeout")
            }
        }
    }

    private static func buildDnsQueryPacket(domain: String) -> Data {
        var data = Data()
        let txID = UInt16.random(in: 1...65000)
        data.append(UInt8(txID >> 8))
        data.append(UInt8(txID & 0xFF))
        data.append(contentsOf: [0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        for label in domain.split(separator: ".") {
            let utf8 = Data(label.utf8)
            data.append(UInt8(utf8.count))
            data.append(utf8)
        }
        data.append(0x00)
        data.append(contentsOf: [0x00, 0x01, 0x00, 0x01])
        return data
    }

    private static func parseFirstIPv4(from data: Data) -> String? {
        guard data.count > 16 else { return nil }
        for i in stride(from: data.count - 4, through: 12, by: -1) {
            if i >= 6 && data[i - 2] == 0x00 && data[i - 1] == 0x04 {
                return "\(data[i]).\(data[i+1]).\(data[i+2]).\(data[i+3])"
            }
        }
        return nil
    }

    private static func downloadPayloadBytes(urlString: String) async -> Int64 {
        guard let url = URL(string: urlString) else { return 0 }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 7
        let session = URLSession(configuration: config)
        do {
            let (data, _) = try await session.data(from: url)
            return Int64(data.count)
        } catch {
            return 0
        }
    }
}
