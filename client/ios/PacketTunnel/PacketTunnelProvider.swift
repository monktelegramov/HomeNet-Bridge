import NetworkExtension
import WireGuardKit

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private lazy var adapter = WireGuardAdapter(with: self) { _, _ in }
    private func parse() -> TunnelConfiguration? {
        guard let args = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration,
              let id = args["id"] as? String, let data = Vault.read(id),
              let secret = PrivateKey(rawValue: data), let text = args["config"] as? String else { return nil }
        var values = [String:String]()
        for line in text.components(separatedBy: "\n") {
            let pair = line.components(separatedBy: " = ")
            if pair.count == 2 { values[pair[0]] = pair[1] }
        }
        guard let key = PublicKey(base64Key: values["PublicKey"] ?? ""),
              let endpoint = Endpoint(from: values["Endpoint"] ?? ""),
              let dns = DNSServer(from: values["DNS"] ?? ""),
              let routes = values["AllowedIPs"]?.components(separatedBy: ", "),
              let addresses = values["Address"]?.components(separatedBy: ", ") else { return nil }
        var local = InterfaceConfiguration(privateKey: secret)
        local.addresses = addresses.compactMap { IPAddressRange(from: $0) }
        local.dns = [dns]
        var remote = PeerConfiguration(publicKey: key)
        remote.allowedIPs = routes.compactMap { IPAddressRange(from: $0) }
        guard remote.allowedIPs.count == routes.count, local.addresses.count == addresses.count else { return nil }
        remote.endpoint = endpoint
        remote.persistentKeepAlive = 25
        return TunnelConfiguration(name: "HomeNet", interface: local, peers: [remote])
    }
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let profile = parse() else { completionHandler(NSError(domain: "HomeNet", code: 1)); return }
        adapter.start(tunnelConfiguration: profile) { completionHandler($0) }
    }
    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        adapter.stop { _ in completionHandler() }
    }
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        guard messageData == Data([1]) else { completionHandler?(nil); return }
        adapter.getRuntimeConfiguration { text in
            var stats: [String:Any] = ["up":true]
            let allowed = ["rx_bytes":"rx", "tx_bytes":"tx", "last_handshake_time_sec":"handshake"]
            for line in (text ?? "").components(separatedBy: "\n") {
                let kv = line.components(separatedBy: "=")
                if kv.count == 2, let key = allowed[kv[0]], let value = Int64(kv[1]) { stats[key] = value }
            }
            completionHandler?(try? JSONSerialization.data(withJSONObject: stats))
        }
    }
}
