import Foundation
import Network
import Darwin
import Combine

final class LanScannerService: ObservableObject {
    @Published var devices: [LanDevice] = []
    @Published var isScanning = false
    @Published var scanProgress: Double = 0
    @Published var scanningPortsForIP: String?
    @Published var knownBaselineCount: Int = 0

    private var browsers: [NWBrowser] = []
    private var discoveredBonjour: [String: (name: String, services: Set<String>)] = [:]
    private let baselineStorageKey = "np.lan.baseline.ips"

    static let commonPorts: [(port: Int, label: String)] = [
        (21, "FTP"), (22, "SSH"), (23, "Telnet"), (53, "DNS"),
        (80, "HTTP"), (443, "HTTPS"), (445, "SMB"), (548, "AFP"),
        (554, "RTSP Camera"), (3389, "RDP"), (5000, "UPnP / Flask"),
        (8008, "Google Cast"), (8080, "HTTP Alt"), (62078, "Apple Lockdown")
    ]

    init() {
        knownBaselineCount = loadBaseline().count
    }

    func scanSubnet(prefix: String, gatewayIP: String, localIP: String, logger: @escaping (String) -> Void) {
        guard !isScanning else { return }
        isScanning = true
        scanProgress = 0
        devices.removeAll()
        discoveredBonjour.removeAll()
        startBonjourDiscovery()

        let baseline = loadBaseline()
        logger("LAN: Sweeping \(prefix).1-254 + mDNS services...")

        Task {
            var foundDevices: [LanDevice] = []
            let totalHosts = 254
            var completed = 0

            await withTaskGroup(of: LanDevice?.self) { group in
                let probePorts: [UInt16] = [80, 443, 62078, 22, 445]
                var nextOctet = 1

                for _ in 0..<32 {
                    if nextOctet <= totalHosts {
                        let ip = "\(prefix).\(nextOctet)"
                        nextOctet += 1
                        group.addTask {
                            await Self.probeLanHost(ip: ip, ports: probePorts, gatewayIP: gatewayIP, localIP: localIP, baseline: baseline)
                        }
                    }
                }

                for await maybeDevice in group {
                    completed += 1
                    if let dev = maybeDevice {
                        foundDevices.append(dev)
                    }
                    if nextOctet <= totalHosts {
                        let ip = "\(prefix).\(nextOctet)"
                        nextOctet += 1
                        group.addTask {
                            await Self.probeLanHost(ip: ip, ports: probePorts, gatewayIP: gatewayIP, localIP: localIP, baseline: baseline)
                        }
                    }
                    let progressVal = Double(completed) / Double(totalHosts)
                    await MainActor.run {
                        self.scanProgress = progressVal
                    }
                }
            }

            try? await Task.sleep(nanoseconds: 500_000_000)

            await MainActor.run {
                self.stopBonjourDiscovery()
                var merged = foundDevices.map { dev -> LanDevice in
                    var updated = dev
                    if let bonjour = self.discoveredBonjour[dev.ip] {
                        updated.hostname = bonjour.name
                        updated.bonjourServices = Array(bonjour.services).sorted()
                    }
                    updated.deviceRole = Self.inferRole(device: updated, gatewayIP: gatewayIP, localIP: localIP)
                    updated.vendorGuess = Self.inferVendor(device: updated, gatewayIP: gatewayIP)
                    return updated
                }
                merged.sort {
                    let a = Int($0.ip.split(separator: ".").last ?? "0") ?? 0
                    let b = Int($1.ip.split(separator: ".").last ?? "0") ?? 0
                    return a < b
                }
                self.devices = merged
                self.isScanning = false
                self.scanProgress = 1.0
                logger("LAN: Found \(merged.count) active hosts on \(prefix).0/24")
            }
        }
    }

    func scanPorts(for ip: String, logger: @escaping (String) -> Void) {
        guard scanningPortsForIP == nil else { return }
        scanningPortsForIP = ip
        logger("PORT: Probing 14 common TCP ports on \(ip)...")

        Task {
            var open: [Int] = []
            await withTaskGroup(of: Int?.self) { group in
                for item in Self.commonPorts {
                    group.addTask {
                        let result = Self.checkTcpPort(ip: ip, port: UInt16(item.port), timeoutMs: 320)
                        return result == .open ? item.port : nil
                    }
                }
                for await maybePort in group {
                    if let p = maybePort { open.append(p) }
                }
            }
            open.sort()
            await MainActor.run {
                if let idx = self.devices.firstIndex(where: { $0.ip == ip }) {
                    self.devices[idx].openPorts = open
                    self.devices[idx].deviceRole = Self.inferRole(device: self.devices[idx], gatewayIP: "", localIP: "")
                    self.devices[idx].vendorGuess = Self.inferVendor(device: self.devices[idx], gatewayIP: "")
                }
                self.scanningPortsForIP = nil
                logger("PORT: \(ip) open ports -> \(open.isEmpty ? "None" : open.map(String.init).joined(separator: ", "))")
            }
        }
    }

    func saveCurrentAsBaseline(logger: @escaping (String) -> Void) {
        let ips = Set(devices.map { $0.ip })
        UserDefaults.standard.set(Array(ips), forKey: baselineStorageKey)
        knownBaselineCount = ips.count
        devices = devices.map {
            var copy = $0
            copy.isKnownBaseline = true
            return copy
        }
        logger("LAN: Saved \(ips.count) hosts as trusted baseline")
    }

    private func loadBaseline() -> Set<String> {
        let arr = UserDefaults.standard.stringArray(forKey: baselineStorageKey) ?? []
        return Set(arr)
    }

    private func startBonjourDiscovery() {
        let types = ["_http._tcp", "_airplay._tcp", "_smb._tcp", "_ssh._tcp", "_googlecast._tcp", "_printer._tcp", "_hap._tcp", "_companion-link._tcp"]
        for type in types {
            let params = NWParameters()
            params.includePeerToPeer = true
            let browser = NWBrowser(for: .bonjour(type: type, domain: "local."), using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                for result in results {
                    if case let .service(name, serviceType, _, _) = result.endpoint {
                        let conn = NWConnection(to: result.endpoint, using: .tcp)
                        conn.stateUpdateHandler = { state in
                            if case .ready = state,
                               let remote = conn.currentPath?.remoteEndpoint,
                               case let .hostPort(host, _) = remote {
                                let rawHost = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                                DispatchQueue.main.async {
                                    var entry = self?.discoveredBonjour[rawHost] ?? (name: name, services: [])
                                    entry.name = name
                                    entry.services.insert(serviceType)
                                    self?.discoveredBonjour[rawHost] = entry
                                }
                                conn.cancel()
                            } else if case .failed(_) = state {
                                conn.cancel()
                            }
                        }
                        conn.start(queue: DispatchQueue.global(qos: .utility))
                        DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) {
                            conn.cancel()
                        }
                    }
                }
            }
            browser.start(queue: DispatchQueue.global(qos: .utility))
            browsers.append(browser)
        }
    }

    private func stopBonjourDiscovery() {
        for b in browsers { b.cancel() }
        browsers.removeAll()
    }

    private enum PortProbeStatus {
        case open
        case refusedAlive
        case timeout
    }

    private static func probeLanHost(ip: String, ports: [UInt16], gatewayIP: String, localIP: String, baseline: Set<String>) async -> LanDevice? {
        let start = DispatchTime.now()
        var alive = false
        var openPorts: [Int] = []

        for port in ports {
            let status = checkTcpPort(ip: ip, port: port, timeoutMs: 220)
            switch status {
            case .open:
                alive = true
                openPorts.append(Int(port))
            case .refusedAlive:
                alive = true
            case .timeout:
                break
            }
            if alive && port == ports.first { break }
        }

        guard alive || ip == localIP else { return nil }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        let hostname = reverseDns(ip: ip) ?? (ip == gatewayIP ? "Router Gateway" : (ip == localIP ? "iPhone này" : "Thiết bị LAN"))
        let isKnown = baseline.isEmpty || baseline.contains(ip) || ip == localIP || ip == gatewayIP

        var dev = LanDevice(
            ip: ip,
            hostname: hostname,
            vendorGuess: "Đang nhận diện",
            deviceRole: "LAN Host",
            latencyMs: ms,
            openPorts: openPorts,
            bonjourServices: [],
            isKnownBaseline: isKnown,
            lastSeen: Date()
        )
        dev.deviceRole = inferRole(device: dev, gatewayIP: gatewayIP, localIP: localIP)
        dev.vendorGuess = inferVendor(device: dev, gatewayIP: gatewayIP)
        return dev
    }

    private static func checkTcpPort(ip: String, port: UInt16, timeoutMs: Int32) -> PortProbeStatus {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return .timeout }
        defer { Darwin.close(sock) }

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return .timeout }

        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if res == 0 { return .open }
        if errno == ECONNREFUSED { return .refusedAlive }
        if errno != EINPROGRESS { return .timeout }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let pollRes = Darwin.poll(&pfd, 1, timeoutMs)
        guard pollRes > 0 else { return .timeout }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len)
        if soError == 0 { return .open }
        if soError == ECONNREFUSED { return .refusedAlive }
        return .timeout
    }

    private static func reverseDns(ip: String) -> String? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return nil }
        var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NAMEREQD)
            }
        }
        return res == 0 ? String(cString: hostBuffer) : nil
    }

    private static func inferRole(device: LanDevice, gatewayIP: String, localIP: String) -> String {
        if device.ip == gatewayIP || device.ip.hasSuffix(".1") { return "Router / Gateway" }
        if device.ip == localIP { return "This iPhone" }
        if device.openPorts.contains(62078) || device.bonjourServices.contains(where: { $0.contains("airplay") || $0.contains("companion") }) {
            return "Apple Device"
        }
        if device.openPorts.contains(554) { return "IP Camera (RTSP)" }
        if device.openPorts.contains(8008) || device.bonjourServices.contains(where: { $0.contains("googlecast") }) {
            return "Smart TV / Cast"
        }
        if device.openPorts.contains(445) || device.openPorts.contains(548) || device.bonjourServices.contains(where: { $0.contains("smb") }) {
            return "NAS / PC Share"
        }
        if device.openPorts.contains(22) { return "Linux / Server" }
        return "LAN Endpoint"
    }

    private static func inferVendor(device: LanDevice, gatewayIP: String) -> String {
        let lower = device.hostname.lowercased()
        if lower.contains("iphone") || lower.contains("ipad") || lower.contains("mac") || device.openPorts.contains(62078) {
            return "Apple Inc."
        }
        if lower.contains("samsung") || lower.contains("galaxy") { return "Samsung" }
        if lower.contains("xiaomi") || lower.contains("redmi") { return "Xiaomi" }
        if device.openPorts.contains(8008) { return "Google / Android TV" }
        if device.ip == gatewayIP || device.ip.hasSuffix(".1") { return "ISP / Router" }
        return "Generic Network"
    }
}
