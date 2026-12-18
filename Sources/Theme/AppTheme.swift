import SwiftUI
import Combine

final class AppSettingsStore: ObservableObject {
    @Published var themeMode: UIThemeMode {
        didSet { UserDefaults.standard.set(themeMode.rawValue, forKey: "np.themeMode") }
    }
    @Published var terminalAccent: TerminalAccent {
        didSet { UserDefaults.standard.set(terminalAccent.rawValue, forKey: "np.terminalAccent") }
    }
    @Published var pingIntervalSec: Double {
        didSet { UserDefaults.standard.set(pingIntervalSec, forKey: "np.pingInterval") }
    }
    @Published var rssiPathLoss: Double {
        didSet { UserDefaults.standard.set(rssiPathLoss, forKey: "np.rssiPathLoss") }
    }
    @Published var rssiTxPower: Double {
        didSet { UserDefaults.standard.set(rssiTxPower, forKey: "np.rssiTxPower") }
    }
    @Published var customDnsIP: String {
        didSet { UserDefaults.standard.set(customDnsIP, forKey: "np.customDns") }
    }
    @Published var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: "np.haptics") }
    }
    @Published var terminalLogs: [String] = []

    init() {
        let savedTheme = UserDefaults.standard.string(forKey: "np.themeMode") ?? "native"
        self.themeMode = UIThemeMode(rawValue: savedTheme) ?? .native

        let savedAccent = UserDefaults.standard.string(forKey: "np.terminalAccent") ?? "emerald"
        self.terminalAccent = TerminalAccent(rawValue: savedAccent) ?? .emerald

        let savedPing = UserDefaults.standard.double(forKey: "np.pingInterval")
        self.pingIntervalSec = savedPing > 0 ? savedPing : 1.0

        let savedLoss = UserDefaults.standard.double(forKey: "np.rssiPathLoss")
        self.rssiPathLoss = savedLoss > 0 ? savedLoss : 2.4

        let savedTx = UserDefaults.standard.double(forKey: "np.rssiTxPower")
        self.rssiTxPower = savedTx != 0 ? savedTx : -59.0

        self.customDnsIP = UserDefaults.standard.string(forKey: "np.customDns") ?? "76.76.2.0"

        if UserDefaults.standard.object(forKey: "np.haptics") == nil {
            self.hapticsEnabled = true
        } else {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: "np.haptics")
        }

        appendLog("SYS: NetPulse core initialized (SideStore single-target)")
    }

    func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] \(message)"
        DispatchQueue.main.async {
            self.terminalLogs.append(line)
            if self.terminalLogs.count > 80 {
                self.terminalLogs.removeFirst(self.terminalLogs.count - 80)
            }
        }
    }

    var isTerminal: Bool { themeMode == .terminal }

    var canvasColor: Color {
        isTerminal ? Color(red: 0.03, green: 0.04, blue: 0.06) : Color(.systemGroupedBackground)
    }

    var surfaceColor: Color {
        isTerminal ? Color(red: 0.06, green: 0.09, blue: 0.12) : Color(.secondarySystemGroupedBackground)
    }

    var borderColor: Color {
        isTerminal ? accentColor.opacity(0.28) : Color.primary.opacity(0.08)
    }

    var primaryText: Color {
        isTerminal ? Color(red: 0.90, green: 0.95, blue: 0.92) : Color.primary
    }

    var secondaryText: Color {
        isTerminal ? Color(red: 0.52, green: 0.63, blue: 0.58) : Color.secondary
    }

    var accentColor: Color {
        guard isTerminal else { return Color.accentColor }
        switch terminalAccent {
        case .emerald: return Color(red: 0.06, green: 0.85, blue: 0.52)
        case .amber: return Color(red: 0.96, green: 0.65, blue: 0.14)
        case .cyan: return Color(red: 0.13, green: 0.83, blue: 0.93)
        }
    }

    var cornerRadius: CGFloat { isTerminal ? 8 : 18 }

    func titleFont(_ size: CGFloat = 17, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: isTerminal ? .monospaced : .rounded)
    }

    func bodyFont(_ size: CGFloat = 14, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: isTerminal ? .monospaced : .default)
    }

    func metricFont(_ size: CGFloat = 24, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct ThemedSurface<Content: View>: View {
    @EnvironmentObject var settings: AppSettingsStore
    let padding: CGFloat
    let content: Content

    init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(settings.surfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: settings.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: settings.cornerRadius, style: .continuous)
                    .stroke(settings.borderColor, lineWidth: 1)
            )
    }
}

struct SectionHeading: View {
    @EnvironmentObject var settings: AppSettingsStore
    let title: String
    let subtitle: String?

    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(settings.isTerminal ? title.uppercased() : title)
                .font(settings.titleFont(15, weight: .bold))
                .foregroundStyle(settings.isTerminal ? settings.accentColor : settings.primaryText)
            if let subtitle {
                Text(subtitle)
                    .font(settings.bodyFont(12))
                    .foregroundStyle(settings.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
