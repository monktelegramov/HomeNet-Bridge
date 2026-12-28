import CryptoKit
import Flutter
import NetworkExtension

final class Bridge {
    private let provider = Bundle.main.bundleIdentifier! + ".PacketTunnel"
    private var manager: NETunnelProviderManager?
    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let fail = { result(FlutterError(code: "vpn", message: "VPN operation failed", details: nil)) }
        if call.method == "directory" {
            result(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path)
            return
        }
        guard let args = call.arguments as? [String: Any], let id = args["id"] as? String else { fail(); return }
        if call.method == "create" {
            let key = Curve25519.KeyAgreement.PrivateKey()
            guard Vault.save(id, key.rawRepresentation) else { fail(); return }
            result(["key": key.publicKey.rawRepresentation.base64EncodedString()])
            return
        }
        NETunnelProviderManager.loadAllFromPreferences { [self] list, error in
            guard error == nil else { fail(); return }
            let m = list?.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == self.provider
            }) ?? NETunnelProviderManager()
            self.manager = m
            let active = [.connecting, .connected, .reasserting, .disconnecting].contains(m.connection.status)
            switch call.method {
            case "delete":
                guard !active, Vault.remove(id) else { fail(); return }
                if (m.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["id"] as? String == id {
                    m.removeFromPreferences { error in if error != nil { fail() } else { result([:]) } }
                } else { result([:]) }
            case "start":
                guard !active, let config = args["config"] as? String, Vault.read(id) != nil else { fail(); return }
                let proto = NETunnelProviderProtocol()
                proto.providerBundleIdentifier = self.provider
                proto.serverAddress = "HomeNet Bridge"
                proto.providerConfiguration = ["id":id, "config":config]
                proto.includeAllNetworks = config.contains("0.0.0.0/0") && config.contains("::/0")
                m.localizedDescription = "HomeNet Bridge"
                m.protocolConfiguration = proto
                m.isEnabled = true
                m.saveToPreferences { err in
                    guard err == nil else { fail(); return }
                    m.loadFromPreferences { err in
                        guard err == nil else { fail(); return }
                        do { try m.connection.startVPNTunnel(); result([:]) } catch { fail() }
                    }
                }
            case "stop":
                m.connection.stopVPNTunnel()
                result([:])
            case "status":
                guard m.connection.status == .connected, let session = m.connection as? NETunnelProviderSession else {
                    result(["up":active]); return
                }
                do {
                    try session.sendProviderMessage(Data([1])) { data in
                        let info = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                        DispatchQueue.main.async { result(info ?? ["up":true]) }
                    }
                } catch { fail() }
            default: result(FlutterMethodNotImplemented)
            }
        }
    }
}
