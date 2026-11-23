# Aurora Location

[中文](README.md)

Aurora Location simulates the system location on a personal iPhone. Pick a fixed point on the map or follow a planned walking route. The app sends location commands through Apple Remote Pairing and DVT `LocationSimulation`.

## Quick start on Wi-Fi

1. Install Aurora Location on an iPhone with **Developer Mode** enabled, join Wi-Fi, and complete [first-time pairing](#first-time-pairing).
2. Tap the connection control at the top left of the map and pick a mode. The app takes you straight back to the map. New installations default to **Location only**, and updates preserve the saved mode.
3. Tap a point, search for a place, or use `#` to enter coordinates. Tap **Start simulation (开始模拟定位)**. If iOS prompts you to add the built-in VPN profile, allow it.
4. To change the simulated location, select another point and tap **Apply selected location (应用选中位置)**. The map distinguishes the applied point from the pending selection. To finish, tap **Restore real location (恢复真实定位)** on the location card. You can also send the restore command from Settings after reopening the app.

| Goal | Mode | What you need |
| --- | --- | --- |
| Simulate location only | **Location only (仅定位)** | The built-in tunnel handles only the developer peer at `10.7.0.1/32`. Normal traffic stays direct. |
| Keep Shadowrocket as your regular proxy | **Use with Shadowrocket (小火箭共存)** | Keep Shadowrocket connected with the [local WireGuard rule](#use-with-shadowrocket). |
| Simulate location and proxy traffic in Aurora Location | **Location + proxy (定位 + 代理)** | Use a build with the embedded proxy and a complete HTTPS Clash YAML subscription or an existing compatible configuration. Starting simulation also connects the proxy. |

Use **Connection settings & troubleshooting (连接设置与排查)** for subscriptions, developer handshakes, and manual proxy control. To switch modes during a simulation, restore your real location first.

### First-time pairing

1. Prepare the iPhone in Xcode. The current on-device pairing workflow requires iOS 27, Developer Mode, and Wi-Fi.
2. In **Aurora Location → Settings**, tap **Start pairing (开始配对)** and allow local network access and notifications when prompted.
3. In iOS, go to **Settings → Privacy & Security → Developer Mode → Pair with Host**. Select Aurora Location. Enter the iPhone passcode, followed by the six-digit PIN displayed by the app or notification.
4. Return to Aurora Location and confirm that the pairing record was saved. To check the connection, open **Connection settings & troubleshooting** and run **Check developer service (检测开发者服务)**.

Pairing waits for about three minutes. If the phone does not list Aurora Location, check Wi-Fi, the local network permission, and whether the app is still waiting for pairing.

### Use with Shadowrocket

Keep Shadowrocket connected and select **Use with Shadowrocket** if the local peer and module are already configured. For one-time setup:

1. From the top-left control, open **Connection settings & troubleshooting → Advanced & fallback (高级与备用)** and copy the Shadowrocket connection configuration.
2. Import the WireGuard node from the clipboard into Shadowrocket and name it **`AuroraLocal`** exactly.
3. Copy the local routing module from the same screen, import it into Shadowrocket, and enable it. Keep your everyday node and **Configuration** routing mode, then reconnect Shadowrocket.

```ini
[Rule]
IP-CIDR,10.7.0.1/32,AuroraLocal,no-resolve
```

The rule routes the developer peer to `AuroraLocal` and leaves existing routing policies in charge of other traffic. The exported configuration contains a device-local WireGuard private key. Import it on the same iPhone. The clipboard copy expires after two minutes. [Shadowrocket setup and validation](docs/SHADOWROCKET.md)

### Built-in proxy

If there is no usable configuration, choose **Location + proxy**, enter a complete HTTPS Clash YAML subscription URL, and tap **Sync and use (同步并使用)**. The first connection can also import a compatible configuration from the standalone Aurora VPN app. **Connection settings & troubleshooting → Manage subscription (管理订阅)** refreshes the configuration for the next connection.

iOS enables one VPN of this Packet Tunnel type at a time. Starting an Aurora tunnel switches the active VPN. Choose **Use with Shadowrocket** if you want it to remain your active VPN on Wi-Fi. [Apple Network Extension documentation](https://developer.apple.com/documentation/networkextension/netunnelprovidermanager)

Restoring real location ends the simulation session. The built-in proxy can stay connected until you tap **Disconnect built-in proxy (断开内置代理)** in connection settings. If it fails to connect, the error dialog offers **Change location mode (换一种定位方式)**.

## Cellular use

With a saved pairing record, choose **Location only**, **Location + proxy**, or **External Aurora VPN (外部 Aurora VPN)** under **Advanced & fallback**. Select your target and tap **Start simulation**. On first use, tap **Install the companion shortcut (安装配套快捷指令)**, import **Aurora 蜂窝助手 2** with that name, then tap **Installed, start (已安装, 开始自动修改)**.

The shortcut prepares the VPN while network access is available, briefly turns cellular data off to establish the location session, then turns it back on. The app also attempts recovery after cancellation or failure. If it offers **Restore cellular (恢复蜂窝)**, tap it before retrying. If the app has already closed, cellular data can also be restored from Control Center.

Starting a new Shadowrocket location session on cellular remains unverified. There are successful records for cellular positioning with external Aurora VPN and for retaining its session when switching from Wi-Fi to cellular. [Cellular test records](docs/TEST_PLAN.md)

## Walking and Shortcuts

In **Walk (步行)**, select the start and destination, then plan a route. MapKit handles routing first, with FOSSGIS / OSRM as a fallback. Choose a speed and start walking. Pausing holds the current position, arrival holds the destination, and ending the walk sends the restore command.

Apple Shortcuts can use **URL → Open URLs**:

```text
auroralocation://set?lat=40.7580&lon=-73.9855
auroralocation://clear
```

`set` accepts finite coordinates with latitude from -90 to 90 and longitude from -180 to 180. These commands use the same pairing and connection checks as in-app actions.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Developer connection fails | Verify the mode and Wi-Fi, then run **Check developer service**. With Shadowrocket, check the node name, enabled module, and active VPN. |
| The port responds but the handshake fails | Check Developer Mode, the pairing record, and device preparation in Xcode. |
| The subscription synced but sites still fail | Run the proxy egress check. The active node and routing rules determine external reachability. |
| The observed location differs from the target | Verify the system reading in Apple Maps or in the app's authorized location monitor. Recheck after extended backgrounding or termination. |
| Restore fails or the location state is uncertain | Reconnect the selected transport and retry **Settings → Restore real location**. |

**Device verification** on November 23, 2026 used version 0.1.0 (4) on a paired iPhone 17 Pro Max over Wi-Fi. Both **Location only** and **Use with Shadowrocket** completed the developer handshake, applied a demo point, and accepted the restore command. In both modes iOS reported a simulated source and 0 m to target. First-use permissions, end-to-end embedded proxy behavior, and extended background operation are separate acceptance cases. [Test plan](docs/TEST_PLAN.md)

## Build from source

Use macOS, Xcode, Apple Developer signing, and an arm64 iPhone. The deployment target is iOS 18.0. The on-device pairing flow was verified on iOS 27. The bundled native libraries target physical devices.

```sh
git clone https://github.com/AuroraNest/Aurora-Location.git
cd Aurora-Location
sh scripts/check.sh
```

Open `AuroraLocation.xcodeproj` and select the `AuroraLocation` scheme. Set your own team and bundle IDs for the app and `LocalTunnel`, with the extension ID formed by adding `.LocalTunnel` to the app ID. Enable the Packet Tunnel capability and the Personal VPN capability declared by the app. Connect and unlock the device, select it in Xcode, and run.

A standard Xcode build supports **Location only**, **Use with Shadowrocket**, and optional **External Aurora VPN**. The [integrated build script](scripts/build-integrated-release.sh) targets the private signing environment for this project and needs the sibling `Aurora-VPN` checkout at `59ab33c`, the matching `Hako.xcframework`, and App Group provisioning.

```sh
sh scripts/build-integrated-release.sh /absolute/path/to/new-output-directory
```

For native rebuilding and provenance, see [idevice](Vendor/idevice/SOURCE.md) and the [local WireGuard relay](Vendor/emproxy/README.md).

## Data and licensing

Pairing records, WireGuard keys, favorites, and recent places are stored locally. Map and search features use Apple services. Fallback walking directions send the route endpoints to FOSSGIS. You can export redacted diagnostics from Settings. Keep pairing files and subscription URLs private.

[Architecture](docs/ARCHITECTURE.md) · [Development notes](docs/JOURNEY.md) · [Test plan](docs/TEST_PLAN.md) · [MIT License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
