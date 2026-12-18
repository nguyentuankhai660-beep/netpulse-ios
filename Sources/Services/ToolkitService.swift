import Foundation
import Combine

final class ToolkitService: NSObject, ObservableObject, URLSessionTaskDelegate {
    @Published var isProbingHttp = false
    @Published var httpResult: HttpInspectionResult?
    @Published var httpError: String?
    @Published var wolStatus: String?
    @Published var history: [DiagnosticHistoryEntry] = []

    private let historyKey = "np.diagnostic.history.v1"
    private var lastMetrics: URLSessionTaskTransactionMetrics?

    override init() {
        super.init()
        loadHistory()
    }

    func inspectEndpoint(urlString: String, logger: @escaping (String) -> Void) {
        var normalized = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.lowercased().hasPrefix("http://") && !normalized.lowercased().hasPrefix("https://") {
            normalized = "https://" + normalized
        }
        guard let url = URL(string: normalized) else {
            httpError = "URL không hợp lệ."
            return
        }

        isProbingHttp = true
        httpError = nil
        lastMetrics = nil
        logger("HTTP: Inspecting TLS & headers for \(url.absoluteString)...")

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)

        Task {
            do {
                let start = DispatchTime.now()
                let (_, response) = try await session.data(from: url)
                let totalMs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
                let httpResp = response as? HTTPURLResponse
                let headers = (httpResp?.allHeaderFields ?? [:]).map { ("\($0.key)", "\($0.value)") }.sorted { $0.0 < $1.0 }

                let m = self.lastMetrics
                let dnsMs = Self.msInterval(m?.domainLookupStartDate, m?.domainLookupEndDate)
                let tcpMs = Self.msInterval(m?.connectStartDate, m?.secureConnectionStartDate ?? m?.connectEndDate)
                let tlsMs = Self.msInterval(m?.secureConnectionStartDate, m?.secureConnectionEndDate)
                let ttfbMs = Self.msInterval(m?.requestStartDate, m?.responseStartDate)
                let tlsProto = Self.formatTlsVersion(m?.negotiatedTLSProtocolVersion)

                await MainActor.run {
                    self.httpResult = HttpInspectionResult(
                        url: url.absoluteString,
                        statusCode: httpResp?.statusCode ?? 0,
                        dnsMs: dnsMs,
                        tcpMs: tcpMs,
                        tlsMs: tlsMs,
                        ttfbMs: ttfbMs,
                        totalMs: totalMs,
                        tlsProtocol: tlsProto,
                        headers: headers
                    )
                    self.isProbingHttp = false
                    logger("HTTP: \(httpResp?.statusCode ?? 0) | \(tlsProto) | TTFB \(Int(ttfbMs))ms")
                }
            } catch {
                await MainActor.run {
                    self.httpError = error.localizedDescription
                    self.isProbingHttp = false
                    logger("HTTP: Error — \(error.localizedDescription)")
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        self.lastMetrics = metrics.transactionMetrics.last
    }

    func sendWakeOnLan(macAddress: String, broadcastIP: String, logger: @escaping (String) -> Void) {
        let hex = macAddress.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "").uppercased()
        guard hex.count == 12 else {
            wolStatus = "MAC phải đủ 12 ký tự hex (ví dụ AA:BB:CC:11:22:33)"
            return
        }
        var macBytes: [UInt8] = []
        for idx in stride(from: 0, to: 12, by: 2) {
            let start = hex.index(hex.startIndex, offsetBy: idx)
            let end = hex.index(start, offsetBy: 2)
            guard let byte = UInt8(hex[start..<end], radix: 16) else {
                wolStatus = "MAC chứa ký tự không hợp lệ."
                return
            }
            macBytes.append(byte)
        }

        var packet = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet.append(contentsOf: macBytes) }

        let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else {
            wolStatus = "Không thể mở UDP socket."
            return
        }
        defer { Darwin.close(sock) }

        var broadcastEnable: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &broadcastEnable, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(9).bigEndian
        _ = inet_pton(AF_INET, broadcastIP, &addr.sin_addr)

        let sent = packet.withUnsafeBytes { rawPtr in
            withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddr in
                    Darwin.sendto(sock, rawPtr.baseAddress, packet.count, 0, sockAddr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if sent > 0 {
            wolStatus = "Đã phát Magic Packet (102 bytes) tới \(broadcastIP):9"
            logger("WOL: Sent Magic Packet for \(macAddress) via \(broadcastIP)")
        } else {
            wolStatus = "Gửi thất bại (mã lỗi \(errno)). Hãy kiểm tra quyền Mạng cục bộ."
        }
    }

    func calculateSubnet(ip: String, cidr: Int) -> (network: String, broadcast: String, netmask: String, usableHosts: Int, range: String)? {
        let parts = ip.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 <= 255 }), cidr >= 1 && cidr <= 32 else { return nil }
        let ipInt = (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
        let mask: UInt32 = cidr == 32 ? 0xFFFFFFFF : (~UInt32(0) << (32 - cidr))
        let network = ipInt & mask
        let broadcast = network | ~mask
        let hosts = cidr >= 31 ? 0 : Int(broadcast - network - 1)
        let first = cidr >= 31 ? network : network + 1
        let last = cidr >= 31 ? broadcast : broadcast - 1
        return (
            network: formatIP(network),
            broadcast: formatIP(broadcast),
            netmask: formatIP(mask),
            usableHosts: hosts,
            range: "\(formatIP(first)) — \(formatIP(last))"
        )
    }

    func appendHistory(_ entry: DiagnosticHistoryEntry) {
        history.insert(entry, at: 0)
        if history.count > 30 { history = Array(history.prefix(30)) }
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: historyKey)
        }
    }

    func clearHistory() {
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    func exportReportMarkdown() -> String {
        var lines = ["# NetPulse Diagnostic Report", ""]
        for item in history.prefix(10) {
            lines.append("- [\(item.timestamp.formatted(date: .numeric, time: .shortened))] \(item.connectionType) | GW: \(Int(item.gatewayMs))ms | WAN: \(Int(item.internetMs))ms | Jitter: \(String(format: "%.1f", item.jitterMs))ms | Bloat: \(item.bufferbloatGrade) | Speed: \(String(format: "%.1f", item.downloadMbps)) Mbps | Best DNS: \(item.fastestDns)")
        }
        return lines.joined(separator: "\n")
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([DiagnosticHistoryEntry].self, from: data) else { return }
        history = decoded
    }

    private func formatIP(_ val: UInt32) -> String {
        "\((val >> 24) & 255).\((val >> 16) & 255).\((val >> 8) & 255).\(val & 255)"
    }

    private static func msInterval(_ start: Date?, _ end: Date?) -> Double {
        guard let start, let end else { return 0 }
        return max(0, end.timeIntervalSince(start) * 1000.0)
    }

    private static func formatTlsVersion(_ version: tls_protocol_version_t?) -> String {
        guard let version else { return "Plaintext / N/A" }
        switch version {
        case .TLSv13: return "TLS 1.3"
        case .TLSv12: return "TLS 1.2"
        default: return "Legacy TLS"
        }
    }
}
