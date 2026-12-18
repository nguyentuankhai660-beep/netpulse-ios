# NetPulse

iOS network diagnostics, LAN & port scanner, and BLE proximity radar built with SwiftUI, `Network.framework`, `CoreBluetooth`, and POSIX sockets.

## Features

- **Network Doctor**: Dual-path latency monitor (Gateway vs WAN), jitter & packet loss, Bufferbloat load test, and UDP/53 DNS benchmark.
- **LAN & Port Scanner**: Concurrent `/24` sweep with Bonjour/mDNS resolution, 14-port TCP scanner, and baseline diffing.
- **BLE Proximity Radar**: Real-time `CoreBluetooth` RSSI radar, distance estimation, vendor decoding, and haptic proximity pinning.
- **Toolkit & Dual UI**: HTTP/TLS timing inspector, Wake-on-LAN Magic Packet sender, CIDR calculator, and live **iPhone Native / Terminal** mode toggle.

## Build

- **Bundle ID**: `com.sidestore.netpulse` (iOS 16.0+, single-target, no paid entitlements)
- **CI**: Run **Build Unsigned IPA (NetPulse)** in GitHub Actions and install the artifact via SideStore.
