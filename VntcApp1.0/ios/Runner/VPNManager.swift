//
//  VPNManager.swift
//  Runner
//
//  VPN管理器 - 用于主应用与Network Extension通信
//

import Foundation
import NetworkExtension
import WidgetKit
import UIKit

class VPNManager {
    
    static let shared = VPNManager()
    
    var status: NEVPNStatus = .invalid
    var isConnected: Bool = false
    
    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var connectionCompletion: ((Error?) -> Void)?
    private var disconnectionCompletion: (() -> Void)?
    
    private init() {
        setupStatusObserver()
        loadManager()
    }
    
    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    // MARK: - Setup
    
    private func setupStatusObserver() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self else { return }
            
            if let connection = notification.object as? NEVPNConnection,
               connection === self.manager?.connection {
                self.status = connection.status
                self.isConnected = (connection.status == .connected)
                if let completion = self.connectionCompletion {
                    if connection.status == .connected {
                        self.connectionCompletion = nil
                        completion(nil)
                    } else if connection.status == .disconnected || connection.status == .invalid {
                        self.connectionCompletion = nil
                        completion(NSError(domain: "VPNManager", code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "VPN 扩展启动失败，请检查扩展日志"]))
                    }
                }
                if connection.status == .disconnected || connection.status == .invalid {
                    let completion = self.disconnectionCompletion
                    self.disconnectionCompletion = nil
                    completion?()
                }
                
                let statusText = self.statusString(connection.status)
                print("[VPN] Status changed: \(statusText)")
                
                // 更新Widget
                self.updateWidgetStatus(connected: self.isConnected, status: statusText)
            }
        }
    }
    
    private func loadManager() {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            guard let self = self else { return }
            
            if let error = error {
                print("[VPN] Failed to load managers: \(error)")
                return
            }
            
            if let manager = managers?.first {
                self.manager = manager
                self.status = manager.connection.status
                self.isConnected = (manager.connection.status == .connected)
                print("[VPN] Manager loaded, status: \(self.statusString(manager.connection.status))")
            } else {
                print("[VPN] No existing manager found")
            }
        }
    }
    
    // MARK: - VPN Control
    
    func connect(configuration: String, configName: String, configKey: String,
                 completion: @escaping (Error?) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { completion(error); return }
            let manager = managers?.first ?? NETunnelProviderManager()
            self.manager = manager
            let settings = NETunnelProviderProtocol()
            settings.providerBundleIdentifier = "top.wherewego.vntApp.tunnel"
            settings.serverAddress = configName
            settings.providerConfiguration = ["configuration": configuration, "configKey": configKey]
            manager.protocolConfiguration = settings
            manager.localizedDescription = configName
            manager.isEnabled = true
            manager.saveToPreferences { error in
                if let error = error { completion(error); return }
                manager.loadFromPreferences { error in
                    if let error = error { completion(error); return }
                    self.connectionCompletion = completion
                    do {
                        try manager.connection.startVPNTunnel()
                    } catch {
                        self.connectionCompletion = nil
                        completion(error)
                    }
                }
            }
        }
    }

    func connect(serverAddress: String, token: String, deviceName: String? = nil,
                 completion: @escaping (Error?) -> Void) {
        let configuration: [String: Any] = [
            "tap": false, "token": token, "name": deviceName ?? UIDevice.current.name,
            "device_id": UIDevice.current.identifierForVendor!.uuidString,
            "server_address_str": serverAddress, "name_servers": [], "stun_server": [],
            "in_ips": [], "out_ips": [], "password": NSNull(), "mtu": 1400, "ip": NSNull(),
            "no_proxy": false, "server_encrypt": false, "cipher_model": "xor", "finger": false,
            "punch_model": "all", "ports": NSNull(), "first_latency": false,
            "device_name": NSNull(), "use_channel_type": "all", "packet_loss_rate": NSNull(),
            "packet_delay": 0, "port_mapping_list": [], "compressor": "none",
            "allow_wire_guard": false, "local_dev": NSNull(), "disable_relay": false
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: configuration)
            connect(configuration: String(decoding: data, as: UTF8.self),
                    configName: "VNT", configKey: "legacy", completion: completion)
        } catch {
            completion(error)
        }
    }

    // MARK: - 连接默认配置
    
    func connectDefaultConfig(completion: @escaping (Error?) -> Void) {
        // 从SharedPreferences读取默认配置key
        guard let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp"),
              let defaultKey = defaults.string(forKey: "flutter.default-key"),
              !defaultKey.isEmpty else {
            let error = NSError(domain: "VPNManager", code: -1, 
                              userInfo: [NSLocalizedDescriptionKey: "未设置默认配置"])
            print("[VPN] No default config set")
            completion(error)
            return
        }
        
        print("[VPN] Loading default config with key: \(defaultKey)")
        
        // 从配置列表中查找对应的配置
        guard let configData = defaults.data(forKey: "flutter.config_\(defaultKey)") else {
            let error = NSError(domain: "VPNManager", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: "默认配置不存在"])
            print("[VPN] Default config not found: \(defaultKey)")
            completion(error)
            return
        }
        
        // 解析配置JSON
        do {
            if let config = try JSONSerialization.jsonObject(with: configData) as? [String: Any],
               let serverAddress = config["server_address"] as? String,
               let token = config["token"] as? String {
                
                let deviceName = config["device_name"] as? String
                print("[VPN] Connecting to default config: \(serverAddress)")
                
                // 使用解析出的配置连接
                connect(serverAddress: serverAddress, token: token, deviceName: deviceName, completion: completion)
            } else {
                let error = NSError(domain: "VPNManager", code: -3,
                                  userInfo: [NSLocalizedDescriptionKey: "配置格式错误"])
                completion(error)
            }
        } catch {
            print("[VPN] Failed to parse config: \(error)")
            completion(error)
        }
    }
    
    func disconnect(completion: @escaping () -> Void) {
        print("[VPN] Disconnecting...")
        
        guard let manager = manager else {
            print("[VPN] No manager available")
            completion()
            return
        }
        
        if manager.connection.status == .disconnected || manager.connection.status == .invalid {
            completion()
            return
        }
        disconnectionCompletion = completion
        manager.connection.stopVPNTunnel()
        
        // 更新Widget状态
        updateWidgetStatus(connected: false, status: "未连接")
        
    }
    
    func getNetworkStatus(completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let manager = manager,
              manager.connection.status == .connected || manager.connection.status == .reasserting,
              let session = manager.connection as? NETunnelProviderSession else {
            completion(.success(["serviceState": "running", "connectionState": "disconnected"]))
            return
        }
        do {
            let message = try JSONSerialization.data(withJSONObject: ["command": "status"])
            try session.sendProviderMessage(message) { response in
                do {
                    guard let response = response else {
                        throw NSError(domain: "VPNManager", code: -2,
                            userInfo: [NSLocalizedDescriptionKey: "VPN 扩展没有返回组网状态"])
                    }
                    var snapshot = try JSONSerialization.jsonObject(with: response) as! [String: Any]
                    snapshot["configKey"] = (manager.protocolConfiguration as? NETunnelProviderProtocol)?
                        .providerConfiguration?["configKey"]
                    completion(.success(snapshot))
                } catch { completion(.failure(error)) }
            }
        } catch { completion(.failure(error)) }
    }

    func getStatus(completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let manager = manager,
              let session = manager.connection as? NETunnelProviderSession else {
            completion(.failure(NSError(domain: "VPNManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "No active session"])))
            return
        }
        
        let message = try? JSONSerialization.data(withJSONObject: ["command": "status"])
        
        guard let messageData = message else {
            completion(.failure(NSError(domain: "VPNManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to create message"])))
            return
        }
        
        do {
            try session.sendProviderMessage(messageData) { response in
                if let response = response,
                   let json = try? JSONSerialization.jsonObject(with: response) as? [String: Any] {
                    completion(.success(json))
                } else {
                    completion(.failure(NSError(domain: "VPNManager", code: -3, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])))
                }
            }
        } catch {
            completion(.failure(error))
        }
    }
    
    // MARK: - Helpers
    
    private func statusString(_ status: NEVPNStatus) -> String {
        switch status {
        case .invalid:
            return "Invalid"
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .reasserting:
            return "Reasserting"
        case .disconnecting:
            return "Disconnecting"
        @unknown default:
            return "Unknown"
        }
    }
    
    // MARK: - Configuration Storage
    
    func saveConfiguration(serverAddress: String, token: String) {
        if let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") {
            defaults.set(serverAddress, forKey: "serverAddress")
            defaults.set(token, forKey: "token")
            defaults.set(UIDevice.current.name, forKey: "deviceName")
            defaults.synchronize()
            print("[VPN] Configuration saved to App Group")
        }
    }
    
    func loadConfiguration() -> (serverAddress: String?, token: String?) {
        if let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") {
            let serverAddress = defaults.string(forKey: "serverAddress")
            let token = defaults.string(forKey: "token")
            return (serverAddress, token)
        }
        return (nil, nil)
    }
    
    // MARK: - Widget Support
    
    private func updateWidgetStatus(connected: Bool, status: String) {
        if let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") {
            defaults.set(connected, forKey: "vpn_connected")
            defaults.set(status, forKey: "vpn_status")
            defaults.synchronize()
            
            // 通知Widget刷新
            if #available(iOS 14.0, *) {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
    
    func setUpdateAvailable(message: String) {
        if let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") {
            defaults.set(true, forKey: "has_update")
            defaults.set(message, forKey: "update_message")
            defaults.synchronize()
            
            // 刷新Widget显示更新提示
            if #available(iOS 14.0, *) {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
    
    func clearUpdateNotification() {
        if let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") {
            defaults.set(false, forKey: "has_update")
            defaults.removeObject(forKey: "update_message")
            defaults.synchronize()
            
            if #available(iOS 14.0, *) {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
    
    // MARK: - Shortcuts Support
    
    func checkShortcutRequests() {
        guard let defaults = UserDefaults(suiteName: "group.top.wherewego.vntApp") else { return }
        
        // 检查连接请求
        if defaults.bool(forKey: "shortcut_connect_request") {
            defaults.set(false, forKey: "shortcut_connect_request")
            defaults.synchronize()
            
            // 使用默认配置连接
            connectDefaultConfig { error in
                if let error = error {
                    print("[Shortcut] Connect failed: \(error)")
                }
            }
        }
        
        // 检查断开请求
        if defaults.bool(forKey: "shortcut_disconnect_request") {
            defaults.set(false, forKey: "shortcut_disconnect_request")
            defaults.synchronize()
            
            disconnect {
                print("[Shortcut] Disconnected")
            }
        }
    }
}
