import Foundation

enum UIThemeMode: String, CaseIterable, Codable {
    case native
    case terminal

    var title: String {
        switch self {
        case .native: return "iPhone Native"
        case .terminal: return "Terminal Hacker"
        }
    }
}

enum TerminalAccent: String, CaseIterable, Codable {
    case emerald
    case amber
    case cyan

    var title: String {
        switch self {
        case .emerald: return "Phosphor Green"
        case .amber: return "Amber CRT"
        case .cyan: return "Ice Cyan"
        }
    }
}

struct NetworkInterfaceInfo: Equatable {
    var localIP: String = "—"
    var subnetMask: String = "255.255.255.0"
    var subnetPrefix: String = "192.168.1"
    var gatewayIP: String = "192.168.1.1"
    var interfaceName: String = "en0"
    var connectionType: String = "Đang kiểm tra..."
    var isExpensive: Bool = false
    var isConstrained: Bool = false
}

struct LatencySample: Identifiable {
    let id = UUID()
    let index: Int
    let routerMs: Double
    let internetMs: Double
}

struct DnsBenchmarkResult: Identifiable, Codable {
    let id: String
    let name: String
    let ip: String
    var latencyMs: Double?
    var resolvedIP: String?
    var errorMessage: String?

    var isReachable: Bool { latencyMs != nil }
}

struct BufferbloatResult: Codable {
    let idleLatencyMs: Double
    let loadedLatencyMs: Double
    let downloadMbps: Double
    let grade: String
    let summary: String

    var deltaMs: Double {
        max(0, loadedLatencyMs - idleLatencyMs)
    }
}

struct LanDevice: Identifiable, Codable, Equatable {
    var id: String { ip }
    let ip: String
    var hostname: String
    var vendorGuess: String
    var deviceRole: String
    var latencyMs: Double
    var openPorts: [Int]
    var bonjourServices: [String]
    var isKnownBaseline: Bool
    var lastSeen: Date
}

struct BlePeripheralNode: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var smoothedRssi: Double
    var estimatedDistanceMeters: Double
    var manufacturerName: String
    var hint: String
    var serviceUUIDs: [String]
    var lastUpdated: Date
    var isPinned: Bool = false
}

struct HttpInspectionResult {
    let url: String
    let statusCode: Int
    let dnsMs: Double
    let tcpMs: Double
    let tlsMs: Double
    let ttfbMs: Double
    let totalMs: Double
    let tlsProtocol: String
    let headers: [(String, String)]
}

struct DiagnosticHistoryEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let connectionType: String
    let gatewayMs: Double
    let internetMs: Double
    let jitterMs: Double
    let packetLossPct: Double
    let bufferbloatGrade: String
    let downloadMbps: Double
    let fastestDns: String
}
