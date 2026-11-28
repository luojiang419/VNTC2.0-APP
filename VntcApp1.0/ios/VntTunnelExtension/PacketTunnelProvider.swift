import Foundation
import NetworkExtension
import os.log

class PacketTunnelProvider: NEPacketTunnelProvider {
    private let worker = DispatchQueue(label: "top.wherewego.vntApp.tunnel.worker")
    private let logger = OSLog(subsystem: "top.wherewego.vntApp.tunnel", category: "Tunnel")

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        do {
            guard let protocolConfiguration = protocolConfiguration as? NETunnelProviderProtocol,
                  let configuration = protocolConfiguration.providerConfiguration?["configuration"] as? String else {
                throw tunnelError("VPN 缺少组网配置")
            }
            let logDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("vnt-logs", isDirectory: true)
            try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
            _ = logDirectory.path.withCString { vnt_ios_init_log($0) }

            // 先让系统创建 utun，注册成功后使用服务器实际分配的地址和路由。
            let bootstrap = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
            let bootstrapIPv4 = NEIPv4Settings(addresses: ["169.254.254.1"], subnetMasks: ["255.255.255.255"])
            bootstrapIPv4.includedRoutes = []
            bootstrap.ipv4Settings = bootstrapIPv4
            setTunnelNetworkSettings(bootstrap) { error in
                if let error = error {
                    completionHandler(error)
                    return
                }
                self.worker.async {
                    do {
                        let fd = vnt_ios_find_tunnel_fd()
                        guard fd >= 0 else { throw self.tunnelError("未找到系统 VPN 虚拟网卡") }
                        let result = configuration.withCString { vnt_ios_start_tunnel_json(fd, $0) }
                        guard result == 0 else { throw self.tunnelError("VNT 服务器注册失败：\(result)") }
                        let snapshot = try self.snapshot()
                        guard let tun = snapshot["tun"] as? [String: Any],
                              let ip = tun["virtualIp"] as? String,
                              let mask = tun["virtualNetmask"] as? String,
                              let network = tun["virtualNetwork"] as? String,
                              let routes = tun["externalRoute"] as? [[String]] else {
                            throw self.tunnelError("VNT 没有返回已分配的虚拟网络")
                        }
                        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
                        let ipv4 = NEIPv4Settings(addresses: [ip], subnetMasks: [mask])
                        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: network, subnetMask: mask)]
                            + routes.map { NEIPv4Route(destinationAddress: $0[0], subnetMask: $0[1]) }
                        settings.ipv4Settings = ipv4
                        let config = try JSONSerialization.jsonObject(with: Data(configuration.utf8)) as! [String: Any]
                        settings.mtu = (config["mtu"] as? NSNumber) ?? 1410
                        if let dns = config["name_servers"] as? [String], !dns.isEmpty {
                            let dnsSettings = NEDNSSettings(servers: dns)
                            dnsSettings.matchDomains = [""]
                            settings.dnsSettings = dnsSettings
                        }
                        self.setTunnelNetworkSettings(settings) { error in
                            if error != nil { vnt_ios_stop_tunnel() }
                            completionHandler(error)
                        }
                    } catch {
                        vnt_ios_stop_tunnel()
                        os_log(.error, log: self.logger, "启动失败：%{public}@", error.localizedDescription)
                        completionHandler(error)
                    }
                }
            }
        } catch {
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        vnt_ios_stop_tunnel()
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        do {
            let request = try JSONSerialization.jsonObject(with: messageData) as! [String: String]
            switch request["command"] {
            case "status":
                completionHandler?(try JSONSerialization.data(withJSONObject: snapshot()))
            case "ping":
                completionHandler?(try JSONSerialization.data(withJSONObject: ["result": "pong"]))
            default:
                completionHandler?(nil)
            }
        } catch {
            completionHandler?(nil)
        }
    }

    private func snapshot() throws -> [String: Any] {
        let pointer = vnt_ios_copy_snapshot()!
        defer { vnt_ios_free_string(pointer) }
        return try JSONSerialization.jsonObject(with: Data(String(cString: pointer).utf8)) as! [String: Any]
    }

    private func tunnelError(_ message: String) -> NSError {
        NSError(domain: "top.wherewego.vntApp.tunnel", code: -1,
                userInfo: [NSLocalizedDescriptionKey: message])
    }
}
