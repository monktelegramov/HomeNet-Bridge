<p align="center"><img src="docs/bridge.svg" width="100%" alt="HomeNet Bridge — your home network, wherever you go"></p>

<p align="center">
  <strong><a href="https://github.com/monktelegramov/HomeNet-Bridge/releases/download/v0.1.0-alpha.2/HomeNet-Bridge-windows-x64.zip">Download for Windows x64</a></strong> ·
  <a href="https://github.com/monktelegramov/HomeNet-Bridge/releases/tag/v0.1.0-alpha.2">Release notes</a> ·
  <a href="README.ru.md">На русском</a> ·
  <a href="LICENSE">MIT license</a>
</p>

**HomeNet Bridge** turns a Windows PC into a WireGuard gateway for your home network. Pair a second device using a one-time invitation, choose which networks to route through home, and check the last WireGuard handshake from the client. No HomeNet cloud account is required.

> [!IMPORTANT]
> **Windows alpha for testing.** The ZIP includes the client, server and installation scripts. The binaries are unsigned. An iPhone connected through a Windows gateway on a home LAN. Remote access, DNS and IPv6 leak prevention, and recovery during outages still need testing. Start on an isolated network.

<p align="center">
  <img src="docs/dashboard.png" width="71%" alt="Desktop client showing the dashboard before pairing">
  <img src="docs/welcome.png" width="24.7%" alt="Flutter welcome screen in the phone layout">
</p>

## Use an iPhone with a Windows PC

Download the **Windows x64 ZIP** above and extract the whole folder. GitHub's green Code → Download ZIP contains source files only. Install [WireGuard for Windows](https://www.wireguard.com/install/) and [WireGuard for iPhone](https://apps.apple.com/app/wireguard/id1441195209).

1. Connect the phone to the same trusted home network as the PC. Open **HomeNet.exe** in the top-level folder and select **Настроить iPhone**. Confirm the adapter and local address before approving installation.
2. The wizard installs a service, allows one UDP port from the local subnet, enables IPv4 forwarding and creates WinNAT. Cancel if the selected adapter is wrong or if 10.71.0.0/24 conflicts with an existing network.
3. In the iPhone WireGuard app, tap **+ → Create from QR code**. Scan the code on the PC, save the tunnel and turn it on. The code **contains a reusable private key**. Keep it private. The window closes after two minutes. To invalidate a key, revoke the corresponding ID on the PC.
4. Open a site on the phone and select **Проверить подключение** on the PC to check the latest handshake. If another VPN is running on the PC, check the actual exit IP on the phone. Traffic may use the regular internet connection if that VPN disconnects.

This wizard is **LAN only**. A local IP will not work over cellular away from home. See the [remote access options](relay/README.md) for a separate deployment. The desktop client is for a second PC.

## What you can do

- **Reach a home subnet.** Route only the networks you select, or send IPv4 and IPv6 default routes through your home PC.
- **Pair HomeNet clients without moving private keys.** Each native HomeNet client creates its own key. A five-minute invitation carries the server certificate fingerprint and a single-use token.
- **Control access at home.** List devices, see transfer counters and revoke a peer from the server CLI. The management API listens only on loopback.
- **Diagnose a connection.** Check HTTPS reachability separately from the WireGuard interface and handshake. External IP lookup is opt-in.
- **Use your own relay.** If your ISP uses CGNAT, deploy the optional [frp configuration](relay/README.md) on a VPS you control. Direct and relay modes are configured manually.

## Two Windows PCs and direct remote access

For the command-line setup below, use two separate Windows 10/11 x64 PCs with administrator access. Install [WireGuard for Windows](https://www.wireguard.com/install/) and the [Visual C++ x64 runtime](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist) on both. The client interface is currently in Russian.

**1. Download and verify.** Get the [Windows ZIP](https://github.com/monktelegramov/HomeNet-Bridge/releases/download/v0.1.0-alpha.2/HomeNet-Bridge-windows-x64.zip) and [checksums](https://github.com/monktelegramov/HomeNet-Bridge/releases/download/v0.1.0-alpha.2/SHA256SUMS.txt). Compare the SHA-256 value before extracting the archive on each PC. Review the [security notes](SECURITY.md) and [setup and rollback guide](docs/INSTALL.md) before running administrator scripts.

```powershell
Get-FileHash .\HomeNet-Bridge-windows-x64.zip -Algorithm SHA256
```

**2. Set up the home PC.** Open an elevated 64-bit PowerShell in the extracted folder. Replace the example hostname and uplink with your own. The gateway requires a free `10.71.0.0/24` subnet and WinNAT. Inspect existing NAT rules first, especially if you run Hyper-V or containers.

```powershell
Get-NetNat
Get-NetAdapter
.\install.ps1 -Role Server -Endpoint vpn.example.org -Name 'Home'
.\routing.ps1 -Uplink 'Ethernet' -WhatIf
```

If the preview matches your intended network, run `.\routing.ps1 -Uplink 'Ethernet'` to enable forwarding and NAT. For direct access, forward **UDP 51820** and **TCP 51821** to the home PC. The supplied firewall rules use the Private network profile. Keep **TCP 51822** local. Internet access over IPv6 requires a routed prefix.

**3. Set up the second PC.** In an elevated 64-bit PowerShell in the extracted folder, run the following.

```powershell
.\install.ps1 -Role Client
Start-Process "$env:ProgramFiles\HomeNetBridgeClient\homenet_bridge.exe" -Verb RunAs
```

**4. Pair and test.** On the home PC, issue an invitation.

```powershell
$server = "$env:ProgramFiles\HomeNetBridgeServer\home-server.exe"
& $server invite
```

Transfer the JSON line privately to the second PC. Select **Добавить сервер** (Add server), paste it, name this device and choose **Сопрячь устройство** (Pair). Select **Connect**. Check the handshake and run the [network checks](docs/TESTING.md). Use **Disconnect** before closing the client. The Windows tunnel service can keep running after the window closes.

To remove a device, run `& $server devices` on the gateway, then `& $server revoke 3` with the correct device ID. Deleting a local profile alone leaves server access in place.

## Platform status

| Component | Available today | Needs verification |
| --- | --- | --- |
| Windows x64 | Client and gateway ZIP, DPAPI, SQLite, PowerShell installers | Two Windows PCs, remote access and failover |
| Android | Flutter UI, camera pairing and native GoBackend adapter | Full APK build and VPN permission flow on a device |
| iOS | Xcode project with WireGuardKit and Packet Tunnel extension | Build, signing and on-device testing |
| Optional relay | frp profiles with mutual TLS and a TCP/UDP loopback test | Deployment behind a carrier NAT |

## Build from source

On Windows, install Go 1.27.5, Flutter 3.50.4, Visual Studio 2022 with Desktop development with C++, CMake and the Windows SDK. Run from the repository root in PowerShell 7.

```powershell
.\scripts\build.ps1
.\scripts\interop.ps1
```

The build produces `dist/`. The interoperability test starts a temporary Go HTTPS endpoint and verifies enrollment and rejection of an incorrect certificate pin from Dart.

[Architecture](docs/ARCHITECTURE.md) · [Pairing protocol](protocol/README.md) · [Test matrix](docs/TESTING.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](NOTICE.md)

Found a reproducible problem? [Open a bug report](https://github.com/monktelegramov/HomeNet-Bridge/issues/new/choose) with your OS, version and reproduction steps. Keep invitations, keys, IP addresses and packet captures private. For vulnerabilities, see [SECURITY.md](SECURITY.md).
