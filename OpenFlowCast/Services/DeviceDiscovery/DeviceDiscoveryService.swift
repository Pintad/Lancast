import Combine
import Foundation
import Network

enum DeviceDiscoveryStatus: Equatable {
    case idle
    case discovering
    case noCastDevicesFound
    case devicesFound(Int)
    case failed(String)
}

protocol DeviceDiscoveryServiceProtocol: AnyObject {
    var devicesPublisher: AnyPublisher<[PlaybackDevice], Never> { get }
    var statusPublisher: AnyPublisher<DeviceDiscoveryStatus, Never> { get }

    func start()
    func refresh()
    func stop()
}

final class HybridDeviceDiscoveryService: DeviceDiscoveryServiceProtocol {
    @Published private var devices: [PlaybackDevice] = []
    @Published private var status: DeviceDiscoveryStatus = .idle

    private let primary: DeviceDiscoveryServiceProtocol
    private let development: DeviceDiscoveryServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(primary: DeviceDiscoveryServiceProtocol, development: DeviceDiscoveryServiceProtocol) {
        self.primary = primary
        self.development = development

        primary.devicesPublisher
            .combineLatest(development.devicesPublisher)
            .map { primaryDevices, developmentDevices in
                var seen = Set<String>()
                return (primaryDevices + developmentDevices).filter { device in
                    if seen.contains(device.id) {
                        return false
                    }

                    seen.insert(device.id)
                    return true
                }
            }
            .receive(on: DispatchQueue.main)
            .assign(to: &$devices)

        primary.statusPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$status)
    }

    var devicesPublisher: AnyPublisher<[PlaybackDevice], Never> {
        $devices.eraseToAnyPublisher()
    }

    var statusPublisher: AnyPublisher<DeviceDiscoveryStatus, Never> {
        $status.eraseToAnyPublisher()
    }

    func start() {
        primary.start()
        development.start()
    }

    func refresh() {
        primary.refresh()
        development.refresh()
    }

    func stop() {
        primary.stop()
        development.stop()
    }
}

final class DevelopmentDeviceDiscoveryService: DeviceDiscoveryServiceProtocol {
    @Published private var devices: [PlaybackDevice] = []
    @Published private var status: DeviceDiscoveryStatus = .idle

    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    var devicesPublisher: AnyPublisher<[PlaybackDevice], Never> {
        $devices.eraseToAnyPublisher()
    }

    var statusPublisher: AnyPublisher<DeviceDiscoveryStatus, Never> {
        $status.eraseToAnyPublisher()
    }

    func start() {
        logger.log(.debug, category: "DeviceDiscovery", "Adding development mock receiver")
        devices = [
            PlaybackDevice(
                id: "development-mock-receiver",
                name: "Mock Receiver",
                bonjourName: nil,
                host: "127.0.0.1",
                port: nil,
                modelName: "Development",
                type: .developmentMock,
                isAvailable: true,
                discoveryState: .ready,
                lastSeen: Date(),
                lastError: nil
            )
        ]
        status = .idle
    }

    func refresh() {
        logger.log(.info, category: "DeviceDiscovery", "Refreshing development mock receiver")
        start()
    }

    func stop() {
        devices = []
        status = .idle
    }
}

final class BonjourDeviceDiscoveryService: NSObject, DeviceDiscoveryServiceProtocol {
    @Published private var devices: [PlaybackDevice] = []
    @Published private var status: DeviceDiscoveryStatus = .idle

    private let logger: LoggingServiceProtocol
    private let reachabilityProbe: DeviceReachabilityProbing
    private let browser = NetServiceBrowser()
    private var resolvingServices: [String: NetService] = [:]
    private var deviceRegistry: [String: PlaybackDevice] = [:]
    private var currentScanSeenServiceNames = Set<String>()
    private var isBrowsing = false
    private var emptyResultWorkItem: DispatchWorkItem?
    private var scanCompletionWorkItem: DispatchWorkItem?

    init(
        logger: LoggingServiceProtocol,
        reachabilityProbe: DeviceReachabilityProbing? = nil
    ) {
        self.logger = logger
        self.reachabilityProbe = reachabilityProbe ?? TCPDeviceReachabilityProbe(logger: logger)
        super.init()
        browser.delegate = self
    }

    var devicesPublisher: AnyPublisher<[PlaybackDevice], Never> {
        $devices.eraseToAnyPublisher()
    }

    var statusPublisher: AnyPublisher<DeviceDiscoveryStatus, Never> {
        $status.eraseToAnyPublisher()
    }

    func start() {
        browser.stop()
        resetScanState()
        isBrowsing = true
        status = .discovering
        logger.log(.info, category: "DeviceDiscovery", "Starting Cast device scan")
        logger.log(.info, category: "DeviceDiscovery", "Browsing _googlecast._tcp")
        browser.searchForServices(ofType: "_googlecast._tcp.", inDomain: "local.")
        scheduleEmptyResultLog()
        scheduleScanCompletionLog()
    }

    func refresh() {
        logger.log(.info, category: "DeviceDiscovery", "Refreshing Cast device scan")
        browser.stop()
        start()
    }

    func stop() {
        browser.stop()
        resetScanState()
        deviceRegistry.removeAll()
        devices.removeAll()
        status = .idle
    }

    private func resetScanState() {
        emptyResultWorkItem?.cancel()
        scanCompletionWorkItem?.cancel()
        emptyResultWorkItem = nil
        scanCompletionWorkItem = nil
        isBrowsing = false
        currentScanSeenServiceNames.removeAll()
        resolvingServices.removeAll()
    }

    private func scheduleEmptyResultLog() {
        emptyResultWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isBrowsing, self.devices.isEmpty else { return }
            self.status = .noCastDevicesFound
            self.logger.log(.warning, category: "DeviceDiscovery", "No Cast devices found")
        }

        emptyResultWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: workItem)
    }

    private func scheduleScanCompletionLog() {
        scanCompletionWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.finalizeScan()
            let count = self.availableRealDeviceCount
            if count > 0 {
                self.status = .devicesFound(count)
                self.logger.log(.info, category: "DeviceDiscovery", "Scan finished with \(count) Cast device(s)")
            } else {
                self.status = .noCastDevicesFound
                self.logger.log(.warning, category: "DeviceDiscovery", "Scan finished with no reachable Cast devices")
            }
        }

        scanCompletionWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: workItem)
    }

    private var activeRealDeviceCount: Int {
        deviceRegistry.values.filter { !$0.isMock && !$0.isInactiveLike }.count
    }

    private var availableRealDeviceCount: Int {
        deviceRegistry.values.filter { !$0.isMock && $0.isReachableForValidation }.count
    }

    private func publishDevices() {
        devices = deviceRegistry.values.sorted { lhs, rhs in
            switch (lhs.isMock, rhs.isMock) {
            case (true, false):
                return false
            case (false, true):
                return true
            default:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    private func updateResolvedStatus() {
        let count = availableRealDeviceCount
        if count == 0 {
            status = isBrowsing ? .discovering : .idle
        } else {
            status = .devicesFound(count)
        }
    }

    private func addOrUpdateDevice(_ device: PlaybackDevice) {
        let action = deviceRegistry[device.id] == nil ? "added" : "updated"
        deviceRegistry[device.id] = device
        publishDevices()
        logger.log(.info, category: "DeviceDiscovery", "Device \(action): \(device.name) [\(device.discoveryState.rawValue)]")
    }

    private func markDeviceOffline(for serviceName: String) {
        guard let existing = deviceRegistry[serviceName] else {
            return
        }

        let updated = PlaybackDevice(
            id: existing.id,
            name: existing.name,
            bonjourName: existing.bonjourName,
            host: existing.host,
            port: existing.port,
            modelName: existing.modelName,
            type: existing.type,
            isAvailable: false,
            discoveryState: .unavailable,
            lastSeen: existing.lastSeen,
            lastError: "Service disappeared from Bonjour"
        )
        deviceRegistry[serviceName] = updated
        publishDevices()
        logger.log(.warning, category: "DeviceDiscovery", "Device lost: \(existing.name)")
    }

    private func finalizeScan() {
        var updatedRegistry = deviceRegistry

        for (id, device) in deviceRegistry where !device.isMock {
            guard !currentScanSeenServiceNames.contains(id) else {
                continue
            }

            if device.discoveryState == .unavailable || device.discoveryState == .failed {
                updatedRegistry.removeValue(forKey: id)
                logger.log(.warning, category: "DeviceDiscovery", "Device removed \(device.name)")
            } else {
                updatedRegistry[id] = PlaybackDevice(
                    id: device.id,
                    name: device.name,
                    bonjourName: device.bonjourName,
                    host: device.host,
                    port: device.port,
                    modelName: device.modelName,
                    type: device.type,
                    isAvailable: false,
                    discoveryState: .unavailable,
                    lastSeen: device.lastSeen,
                    lastError: "Not seen in latest scan"
                )
                logger.log(.warning, category: "DeviceDiscovery", "Device marked unavailable \(device.name)")
            }
        }

        deviceRegistry = updatedRegistry
        publishDevices()
    }
}

extension BonjourDeviceDiscoveryService: NetServiceBrowserDelegate {
    func netServiceBrowserWillSearch(_ browser: NetServiceBrowser) {
        logger.log(.debug, category: "DeviceDiscovery", "Bonjour browser started")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        logger.log(.info, category: "DeviceDiscovery", "Found service \(service.name) (\(service.type))")
        logger.log(.info, category: "DeviceDiscovery", "Device detected via Bonjour: \(service.name)")
        currentScanSeenServiceNames.insert(service.name)
        service.delegate = self
        resolvingServices[service.name] = service
        addOrUpdateDevice(
            PlaybackDevice(
                id: service.name,
                name: service.name,
                bonjourName: service.name,
                host: nil,
                port: nil,
                modelName: nil,
                type: .googleCast,
                isAvailable: false,
                discoveryState: .detected,
                lastSeen: deviceRegistry[service.name]?.lastSeen,
                lastError: nil
            )
        )
        logger.log(.debug, category: "DeviceDiscovery", "Resolving service \(service.name)")
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        let removedName = service.name
        logger.log(.info, category: "DeviceDiscovery", "Service disappeared \(removedName)")
        DispatchQueue.main.async {
            self.resolvingServices.removeValue(forKey: removedName)
            self.markDeviceOffline(for: removedName)
            if self.activeRealDeviceCount == 0 {
                self.status = .noCastDevicesFound
                self.logger.log(.warning, category: "DeviceDiscovery", "No Cast devices found")
            } else {
                self.status = .devicesFound(self.availableRealDeviceCount)
            }
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        status = .failed("Bonjour search failed")
        logger.log(.error, category: "DeviceDiscovery", "Bonjour search failed: \(errorDict)")
    }

    func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
        logger.log(.debug, category: "DeviceDiscovery", "Bonjour browser stopped")
    }
}

extension BonjourDeviceDiscoveryService: NetServiceDelegate {
    func netServiceDidResolveAddress(_ sender: NetService) {
        let host = sender.hostName
        let port = sender.port > 0 ? sender.port : nil
        let attributes = sender.txtRecordData().map(NetService.dictionary(fromTXTRecord:)) ?? [:]
        let senderName = sender.name
        let modelName = attributes["md"].flatMap { String(data: $0, encoding: .utf8) }
        let friendlyName = attributes["fn"].flatMap { String(data: $0, encoding: .utf8) } ?? senderName
        let deviceID = senderName
        logger.log(.info, category: "DeviceDiscovery", "Resolved device \(friendlyName) at \((host ?? "unknown")):\(port ?? 0)")
        logger.log(.info, category: "Reachability", "Reachability check started for \(friendlyName)")

        guard let host, let port else {
            DispatchQueue.main.async {
                self.resolvingServices.removeValue(forKey: sender.name)
                self.addOrUpdateDevice(
                    PlaybackDevice(
                        id: deviceID,
                        name: friendlyName,
                        bonjourName: senderName,
                        host: nil,
                        port: nil,
                        modelName: modelName,
                        type: .googleCast,
                        isAvailable: false,
                        discoveryState: .failed,
                        lastSeen: self.deviceRegistry[deviceID]?.lastSeen,
                        lastError: "Resolved service has no host/port"
                    )
                )
            }
            return
        }

        Task {
            let reachable = await self.reachabilityProbe.probe(host: host, port: port)

            await MainActor.run {
                self.resolvingServices.removeValue(forKey: senderName)
                self.emptyResultWorkItem?.cancel()

                let device = PlaybackDevice(
                    id: deviceID,
                    name: friendlyName,
                    bonjourName: senderName,
                    host: host,
                    port: port,
                    modelName: modelName,
                    type: .googleCast,
                    isAvailable: reachable,
                    discoveryState: reachable ? .reachable : .unavailable,
                    lastSeen: Date(),
                    lastError: reachable ? nil : "Chromecast detected but not ready. Turn on the device or TV and retry."
                )

                if reachable {
                    self.logger.log(.info, category: "Reachability", "Device reachable: \(friendlyName)")
                } else {
                    self.logger.log(.warning, category: "Reachability", "Device not ready for casting: \(friendlyName)")
                }
                self.addOrUpdateDevice(device)
                self.updateResolvedStatus()
            }
        }
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        logger.log(.warning, category: "DeviceDiscovery", "Resolution failed \(sender.name): \(errorDict)")
        DispatchQueue.main.async {
            self.resolvingServices.removeValue(forKey: sender.name)
            self.addOrUpdateDevice(
                PlaybackDevice(
                    id: sender.name,
                    name: sender.name,
                    bonjourName: sender.name,
                    host: nil,
                    port: nil,
                    modelName: nil,
                    type: .googleCast,
                    isAvailable: false,
                    discoveryState: .failed,
                    lastSeen: self.deviceRegistry[sender.name]?.lastSeen,
                    lastError: "\(errorDict)"
                )
            )
            if self.activeRealDeviceCount == 0 {
                self.status = .noCastDevicesFound
            }
        }
    }
}

protocol DeviceReachabilityProbing {
    func probe(host: String, port: Int) async -> Bool
}

private final class TCPDeviceReachabilityProbe: DeviceReachabilityProbing {
    private let logger: LoggingServiceProtocol
    private let queue = DispatchQueue(label: "OpenFlowCast.DeviceReachability")

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func probe(host: String, port: Int) async -> Bool {
        logger.log(.debug, category: "Reachability", "Probing \(host):\(port)")

        let success = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await self.attemptConnection(host: host, port: port)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                return false
            }

            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }

        logger.log(
            success ? .info : .warning,
            category: "Reachability",
            success ? "Connection succeeded \(host):\(port)" : "Connection failed \(host):\(port)"
        )
        return success
    }

    private func attemptConnection(host: String, port: Int) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return false
        }

        return await withCheckedContinuation { continuation in
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let gate = ResumeBoolGate()

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.resume(with: true, continuation: continuation)
                    connection.cancel()
                case .failed, .cancelled:
                    gate.resume(with: false, continuation: continuation)
                default:
                    break
                }
            }

            connection.start(queue: queue)
        }
    }
}

private final class ResumeBoolGate: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false

    func resume(with value: Bool, continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        guard !didResume else {
            lock.unlock()
            return
        }

        didResume = true
        lock.unlock()
        continuation.resume(returning: value)
    }
}

private extension PlaybackDevice {
    var isInactiveLike: Bool {
        discoveryState == .unavailable || discoveryState == .failed
    }
}
