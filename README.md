# DoomLocation

A dark-mode iOS (SwiftUI) application combining **jailed iOS 17+ GPS Location Simulation** via [`jkcoxson/idevice`](https://github.com/jkcoxson/idevice) (Rust FFI) and **Country/IP WireGuard VPN Switching** via [`WireGuard/wireguard-apple`](https://github.com/WireGuard/wireguard-apple) (`WireGuardKit` + `NEPacketTunnelProvider`).

## Features

- **Locanger-Inspired Dark UI**: Obsidian/slate theme with `#A3E635` lime accent, glassmorphism floating cards, animated pulsing radar pin, spring-animated draggable bottom sheet, and live **English + Arabic (RTL)** support.
- **Interactive Dark MapKit**: Tap anywhere to pick coordinates, reverse-geocode labels, save/manage favorites, or search cities and countries via `MKLocalSearch`.
- **iOS 17+ Jailed GPS Simulation**: Import your `.mobiledevicepairing` file via `fileImporter` and spoof/restore GPS coordinates over `CoreDeviceProxy -> RSD -> DVT LocationSimulation`.
- **Per-Country WireGuard VPN**: Assign a `.conf` WireGuard profile (import file or paste with real-time syntax validation) to each country preset (UK, USA, UAE, Germany, Japan, Turkey, Saudi Arabia, France, Singapore, Canada).
- **Operation Modes & Split-Tunneling**: Switch between **Combined (VPN + GPS)**, **GPS Only**, and **VPN Only**, with automatic local loopback/RSD/DVT subnet exclusions inside `PacketTunnelProvider`.
- **Windows-Friendly CI**: Zero `.xcodeproj` committed — generated automatically on `macos-latest` via **XcodeGen** and packaged into `DoomLocation-unsigned.ipa`.

## Customizing App Name & Bundle ID

Edit the top `settings.base` section in [`project.yml`](project.yml):

```yaml
settings:
  base:
    APP_DISPLAY_NAME: DoomLocation
    APP_BUNDLE_ID: com.doom.locationvpn
    TUNNEL_BUNDLE_ID: com.doom.locationvpn.tunnel
    APP_GROUP_ID: group.com.doom.locationvpn
```

`Info.plist`, entitlements, and `AppConstants.swift` all read these values automatically.

## Building via GitHub Actions

1. Push this repository to GitHub (`main` branch).
2. Open the **Actions** tab -> **Build DoomLocation iOS IPA**.
3. Wait for the `macos-latest` job to compile `idevice-ffi`, `libwg-go.a`, and `DoomLocation`.
4. Download `DoomLocation-unsigned-ipa` from the workflow **Artifacts** section and sign/sideload with your Apple Developer certificate (ensure both the main App ID and `.tunnel` Extension ID have the **Network Extensions (Packet Tunnel)** and **App Groups** capabilities).
