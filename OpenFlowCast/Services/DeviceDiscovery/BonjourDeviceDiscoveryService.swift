import Foundation

final class BonjourDeviceDiscoveryService: NSObject, DeviceDiscoveryServiceProtocol {
    var onDevicesChanged: (([CastDevice]) -> Void)?

    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var devices: [CastDevice] = [] {
        didSet { onDevicesChanged?(devices.sorted { $0.name < $1.name }) }
    }

    override init() {
        super.init()
        browser.delegate = self
    }

    func startBrowsing() {
        browser.searchForServices(ofType: "_googlecast._tcp.", inDomain: "local.")
    }

    func stopBrowsing() {
        browser.stop()
        services.removeAll()
        devices.removeAll()
    }
}

extension BonjourDeviceDiscoveryService: NetServiceBrowserDelegate, NetServiceDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        services.append(service)
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        let host = sender.hostName ?? "unknown.local"
        let device = CastDevice(name: sender.name, host: host, port: sender.port)
        if !devices.contains(where: { $0.name == device.name && $0.host == device.host }) {
            devices.append(device)
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0 == service }
        devices.removeAll { $0.name == service.name }
    }
}
