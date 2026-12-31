import AVFoundation
import CoreLocation
import Darwin
import Foundation
import IDevice
import UIKit
import UserNotifications

// MARK: - Errors

enum LocationSpooferError: LocalizedError {
    case missingPairingFile
    case invalidDeviceIP(String)
    case pairingImportFailed(String)
    case remotePairingServiceNotFound
    case ffiError(stage: String, code: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .missingPairingFile:
            return "No pairing file is loaded. Pair your device or import a .mobiledevicepairing file."
        case .invalidDeviceIP(let ip):
            return "Invalid target device IP address: \(ip)"
        case .pairingImportFailed(let reason):
            return "Failed to import pairing file: \(reason)"
        case .remotePairingServiceNotFound:
            return "Could not find _remotepairing._tcp service on Wi-Fi. Make sure Wi-Fi and Developer Mode are ON."
        case .ffiError(let stage, let code, let message):
            return "\(stage) failed [\(code)]: \(message)"
        }
    }
}

// MARK: - Silent Background Keep-Alive (Keeps TCP Listener Alive While User Is In iPhone Settings)

@MainActor
private final class BackgroundPairingKeepAlive {
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var silentPlayer: AVAudioPlayer?

    func start() {
        stop()

        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "DoomGPSRemotePairing") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundTaskOnly()
            }
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let wavData = Self.makeSilentWavData()
            let player = try AVAudioPlayer(data: wavData)
            player.volume = 0.0
            player.numberOfLoops = -1
            player.prepareToPlay()
            player.play()
            silentPlayer = player
        } catch {
            // Fall back to beginBackgroundTask alone if audio session fails.
        }
    }

    func stop() {
        silentPlayer?.stop()
        silentPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        endBackgroundTaskOnly()
    }

    private func endBackgroundTaskOnly() {
        if bgTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskID)
            bgTaskID = .invalid
        }
    }

    /// Generates a 1-second silent 8kHz 16-bit mono PCM WAV in memory.
    private static func makeSilentWavData() -> Data {
        let sampleRate: UInt32 = 8000
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let dataSize: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let chunkSize: UInt32 = 36 + dataSize
        let byteRate: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = numChannels * (bitsPerSample / 8)

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(withUnsafeBytes(of: chunkSize.littleEndian) { Data($0) })
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: numChannels.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: sampleRate.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: blockAlign.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: bitsPerSample.littleEndian) { Data($0) })
        data.append(contentsOf: "data".utf8)
        data.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        data.append(Data(count: Int(dataSize)))
        return data
    }
}

// MARK: - Local Notification Helper for 6-Digit Pairing PIN

private enum PairingNotifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func sendPinNotification(formattedPin: String) {
        let isArabic = Locale.preferredLanguages.first?.hasPrefix("ar") == true
        let content = UNMutableNotificationContent()
        content.title = isArabic ? "🔐 رمز اقتران DoomGPS" : "🔐 DoomGPS Pairing Code"
        content.body = isArabic
            ? "اكتب هذا الرمز الآن في الإعدادات: \(formattedPin)"
            : "Enter this code in Settings now: \(formattedPin)"
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let req = UNNotificationRequest(identifier: "doomgps.pairing.pin", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }

    static func sendSuccessNotification() {
        let isArabic = Locale.preferredLanguages.first?.hasPrefix("ar") == true
        let content = UNMutableNotificationContent()
        content.title = isArabic ? "✅ تم اقتران DoomGPS بنجاح!" : "✅ DoomGPS Paired Successfully!"
        content.body = isArabic
            ? "ارجع الآن إلى التطبيق لتغيير موقعك فوراً."
            : "Return to DoomGPS now to spoof your location."
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let req = UNNotificationRequest(identifier: "doomgps.pairing.done", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }
}

// MARK: - Bonjour Discovery for `_remotepairing._tcp.` & `_remoted._tcp.` (with Peer-to-Peer + Loopback fallback)

private final class RemotePairingDiscovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private var browsers: [NetServiceBrowser] = []
    private var resolvingServices: [NetService] = []
    private var continuation: CheckedContinuation<[Data], Never>?
    private var resolvedAddresses: [Data] = []
    private var timeoutWorkItem: DispatchWorkItem?

    func discoverAddresses(timeout: TimeInterval = 5.5) async -> [Data] {
        await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                self.continuation = cont
                self.resolvedAddresses = []
                self.resolvingServices = []
                self.browsers = []

                let serviceTypes = [
                    "_remotepairing._tcp.",
                    "_remotepairing-manual-pairing._tcp.",
                    "_remoted._tcp."
                ]
                for type in serviceTypes {
                    let b = NetServiceBrowser()
                    b.includesPeerToPeer = true
                    b.delegate = self
                    b.searchForServices(ofType: type, inDomain: "local.")
                    self.browsers.append(b)
                }

                let work = DispatchWorkItem { [weak self] in
                    self?.finish()
                }
                self.timeoutWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
            }
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        resolvingServices.append(service)
        service.includesPeerToPeer = true
        service.delegate = self
        service.resolve(withTimeout: 4.0)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        var collected: [Data] = []
        if let addrs = sender.addresses, !addrs.isEmpty {
            collected.append(contentsOf: addrs)
        }
        // Also synthesize localhost IPv4 & IPv6 candidates on the resolved port for reliable on-device loopback
        if sender.port > 0 {
            let portBE = UInt16(sender.port).bigEndian
            var v4 = sockaddr_in()
            v4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            v4.sin_family = sa_family_t(AF_INET)
            v4.sin_port = portBE
            _ = "127.0.0.1".withCString { inet_pton(AF_INET, $0, &v4.sin_addr) }
            collected.append(withUnsafeBytes(of: &v4) { Data($0) })

            var v6 = sockaddr_in6()
            v6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            v6.sin6_family = sa_family_t(AF_INET6)
            v6.sin6_port = portBE
            v6.sin6_addr = in6addr_loopback
            collected.append(withUnsafeBytes(of: &v6) { Data($0) })
        }

        if !collected.isEmpty {
            resolvedAddresses.append(contentsOf: collected)
            finish()
        }
    }

    private func finish() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        browsers.forEach { $0.stop() }
        browsers.removeAll()
        resolvingServices.forEach { $0.stop() }
        resolvingServices.removeAll()
        if let cont = continuation {
            continuation = nil
            cont.resume(returning: resolvedAddresses)
        }
    }
}

private final class BonjourPublishRetryDelegate: NSObject, NetServiceDelegate {
    private var retriesRemaining = 3
    private let shouldContinue: () -> Bool

    init(shouldContinue: @escaping () -> Bool) {
        self.shouldContinue = shouldContinue
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        guard retriesRemaining > 0, shouldContinue() else { return }
        retriesRemaining -= 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self, weak sender] in
            guard let self, let sender, self.shouldContinue() else { return }
            sender.publish()
        }
    }
}

// MARK: - Low-level IDevice Rust FFI Session (Supports Both RPPairing & Classic Lockdown)

private final class IDeviceLocationBridge {
    private let queue = DispatchQueue(label: "com.doom.locationvpn.idevice.ffi", qos: .userInitiated)
    private static var loggerInitialized = false

    private var adapter: OpaquePointer?
    private var handshake: OpaquePointer?
    private var remoteServer: OpaquePointer?
    private var locationSim: OpaquePointer?
    private var connectedKey: String?

    deinit {
        teardownHandlesLocked()
    }

    func setLocation(
        latitude: Double,
        longitude: Double,
        lockdownPairingPath: String?,
        rpPairingPath: String?,
        deviceIP: String,
        discoveredRPAddresses: [Data]
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try self.ensureConnectedLocked(
                        lockdownPairingPath: lockdownPairingPath,
                        rpPairingPath: rpPairingPath,
                        deviceIP: deviceIP,
                        discoveredRPAddresses: discoveredRPAddresses
                    )
                    guard let sim = self.locationSim else {
                        throw LocationSpooferError.ffiError(
                            stage: "location_simulation_set",
                            code: -1,
                            message: "LocationSimulation handle unavailable."
                        )
                    }
                    try self.checkFFI(
                        location_simulation_set(sim, latitude, longitude),
                        stage: "location_simulation_set"
                    )
                    continuation.resume()
                } catch {
                    self.teardownHandlesLocked()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func clearLocation(
        lockdownPairingPath: String?,
        rpPairingPath: String?,
        deviceIP: String,
        discoveredRPAddresses: [Data]
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    if self.locationSim == nil {
                        try self.ensureConnectedLocked(
                            lockdownPairingPath: lockdownPairingPath,
                            rpPairingPath: rpPairingPath,
                            deviceIP: deviceIP,
                            discoveredRPAddresses: discoveredRPAddresses
                        )
                    }
                    if let sim = self.locationSim {
                        try self.checkFFI(
                            location_simulation_clear(sim),
                            stage: "location_simulation_clear"
                        )
                    }
                    self.teardownHandlesLocked()
                    continuation.resume()
                } catch {
                    self.teardownHandlesLocked()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func disconnectOnly() {
        queue.async {
            self.teardownHandlesLocked()
        }
    }

    // MARK: - Private Connection Paths

    private func ensureConnectedLocked(
        lockdownPairingPath: String?,
        rpPairingPath: String?,
        deviceIP: String,
        discoveredRPAddresses: [Data]
    ) throws {
        if !Self.loggerInitialized {
            _ = idevice_init_logger(IDevice.Info, IDevice.Disabled, nil)
            Self.loggerInitialized = true
        }

        let key = "\(lockdownPairingPath ?? "")|\(rpPairingPath ?? "")|\(deviceIP)"
        if locationSim != nil, connectedKey == key {
            return
        }

        teardownHandlesLocked()

        // Path A: Native On-Device 6-Digit Remote Pairing (`RpPairingFile` + `_remotepairing._tcp`)
        if let rpPath = rpPairingPath, !discoveredRPAddresses.isEmpty {
            if let (ad, hs) = try? connectViaRPPairingLocked(rpPath: rpPath, addresses: discoveredRPAddresses) {
                self.adapter = ad
                self.handshake = hs
                try finishDVTLocationSetupLocked(adapter: ad, handshake: hs, key: key)
                return
            }
        }

        // Path B: Classic Lockdown Pairing File (`.mobiledevicepairing` over `deviceIP:62078`)
        if let lockdownPath = lockdownPairingPath {
            let (ad, hs) = try connectViaLockdownLocked(pairingPath: lockdownPath, deviceIP: deviceIP)
            self.adapter = ad
            self.handshake = hs
            try finishDVTLocationSetupLocked(adapter: ad, handshake: hs, key: key)
            return
        }

        if rpPairingPath != nil {
            throw LocationSpooferError.remotePairingServiceNotFound
        }
        throw LocationSpooferError.missingPairingFile
    }

    private func connectViaRPPairingLocked(
        rpPath: String,
        addresses: [Data]
    ) throws -> (OpaquePointer, OpaquePointer) {
        var rpHandlePtr: OpaquePointer?
        try rpPath.withCString { cPath in
            try checkFFI(rp_pairing_file_read(cPath, &rpHandlePtr), stage: "rp_pairing_file_read")
        }
        guard let rpHandle = rpHandlePtr else {
            throw LocationSpooferError.ffiError(stage: "rp_pairing_file_read", code: -1, message: "Null RpPairingFile")
        }
        defer { rp_pairing_file_free(rpHandle) }

        var lastError: Error = LocationSpooferError.remotePairingServiceNotFound
        for addrData in addresses {
            var outAdapter: OpaquePointer?
            var outHandshake: OpaquePointer?

            let errPtr: UnsafeMutablePointer<IdeviceFfiError>? = addrData.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return nil }
                let sockPtr = base.assumingMemoryBound(to: sockaddr.self)
                return "DoomGPS".withCString { cHost in
                    tunnel_create_rppairing(
                        sockPtr,
                        socklen_t(addrData.count),
                        cHost,
                        rpHandle,
                        nil,
                        nil,
                        &outAdapter,
                        &outHandshake
                    )
                }
            }

            if let errPtr {
                lastError = consumeFFIError(errPtr, stage: "tunnel_create_rppairing")
                continue
            }

            if let ad = outAdapter, let hs = outHandshake {
                return (ad, hs)
            }
        }

        throw lastError
    }

    private func connectViaLockdownLocked(
        pairingPath: String,
        deviceIP: String
    ) throws -> (OpaquePointer, OpaquePointer) {
        var addrIn = sockaddr_in()
        addrIn.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addrIn.sin_family = sa_family_t(AF_INET)
        addrIn.sin_port = AppConstants.lockdownPort.bigEndian

        let ptonResult = deviceIP.withCString { cIP in
            inet_pton(AF_INET, cIP, &addrIn.sin_addr)
        }
        guard ptonResult == 1 else {
            throw LocationSpooferError.invalidDeviceIP(deviceIP)
        }

        var pairingPtr: OpaquePointer?
        try pairingPath.withCString { cPath in
            try checkFFI(
                idevice_pairing_file_read(cPath, &pairingPtr),
                stage: "idevice_pairing_file_read"
            )
        }
        guard let pairing = pairingPtr else {
            throw LocationSpooferError.ffiError(stage: "idevice_pairing_file_read", code: -1, message: "Null pairing handle")
        }

        var providerPtr: OpaquePointer?
        let providerErr: UnsafeMutablePointer<IdeviceFfiError>? = withUnsafePointer(to: &addrIn) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                "DoomGPS".withCString { labelPtr in
                    idevice_tcp_provider_new(sockPtr, pairing, labelPtr, &providerPtr)
                }
            }
        }
        if let err = providerErr {
            idevice_pairing_file_free(pairing)
            throw consumeFFIError(err, stage: "idevice_tcp_provider_new")
        }
        guard let provider = providerPtr else {
            throw LocationSpooferError.ffiError(stage: "idevice_tcp_provider_new", code: -1, message: "Null provider handle")
        }

        var coreDevicePtr: OpaquePointer?
        let cdpErr = core_device_proxy_connect(provider, &coreDevicePtr)
        idevice_provider_free(provider)
        if let err = cdpErr {
            throw consumeFFIError(err, stage: "core_device_proxy_connect")
        }
        guard let coreDevice = coreDevicePtr else {
            throw LocationSpooferError.ffiError(stage: "core_device_proxy_connect", code: -1, message: "Null CoreDeviceProxy handle")
        }

        var rsdPort: UInt16 = 0
        if let err = core_device_proxy_get_server_rsd_port(coreDevice, &rsdPort) {
            core_device_proxy_free(coreDevice)
            throw consumeFFIError(err, stage: "core_device_proxy_get_server_rsd_port")
        }

        var adapterPtr: OpaquePointer?
        try checkFFI(
            core_device_proxy_create_tcp_adapter(coreDevice, &adapterPtr),
            stage: "core_device_proxy_create_tcp_adapter"
        )
        guard let adapter = adapterPtr else {
            throw LocationSpooferError.ffiError(stage: "core_device_proxy_create_tcp_adapter", code: -1, message: "Null AdapterHandle")
        }

        var streamPtr: OpaquePointer?
        if let err = adapter_connect(adapter, rsdPort, &streamPtr) {
            adapter_free(adapter)
            throw consumeFFIError(err, stage: "adapter_connect")
        }
        guard let stream = streamPtr else {
            adapter_free(adapter)
            throw LocationSpooferError.ffiError(stage: "adapter_connect", code: -1, message: "Null RSD stream")
        }

        var handshakePtr: OpaquePointer?
        if let err = rsd_handshake_new(stream, &handshakePtr) {
            adapter_free(adapter)
            throw consumeFFIError(err, stage: "rsd_handshake_new")
        }
        guard let handshake = handshakePtr else {
            adapter_free(adapter)
            throw LocationSpooferError.ffiError(stage: "rsd_handshake_new", code: -1, message: "Null RsdHandshakeHandle")
        }

        return (adapter, handshake)
    }

    private func finishDVTLocationSetupLocked(
        adapter: OpaquePointer,
        handshake: OpaquePointer,
        key: String
    ) throws {
        var remoteServerPtr: OpaquePointer?
        try checkFFI(
            remote_server_connect_rsd(adapter, handshake, &remoteServerPtr),
            stage: "remote_server_connect_rsd"
        )
        guard let remoteServer = remoteServerPtr else {
            throw LocationSpooferError.ffiError(stage: "remote_server_connect_rsd", code: -1, message: "Null RemoteServerHandle")
        }
        self.remoteServer = remoteServer

        var locationSimPtr: OpaquePointer?
        try checkFFI(
            location_simulation_new(remoteServer, &locationSimPtr),
            stage: "location_simulation_new"
        )
        guard let locationSim = locationSimPtr else {
            throw LocationSpooferError.ffiError(stage: "location_simulation_new", code: -1, message: "Null LocationSimulationHandle")
        }
        self.locationSim = locationSim
        self.connectedKey = key
    }

    private func teardownHandlesLocked() {
        if let sim = locationSim {
            location_simulation_free(sim)
            locationSim = nil
        }
        if let server = remoteServer {
            remote_server_free(server)
            remoteServer = nil
        }
        if let hs = handshake {
            rsd_handshake_free(hs)
            handshake = nil
        }
        if let ad = adapter {
            if let closeErr = adapter_close(ad) {
                idevice_error_free(closeErr)
            }
            adapter_free(ad)
            adapter = nil
        }
        connectedKey = nil
    }

    private func checkFFI(_ err: UnsafeMutablePointer<IdeviceFfiError>?, stage: String) throws {
        if let err = err {
            throw consumeFFIError(err, stage: stage)
        }
    }

    private func consumeFFIError(_ err: UnsafeMutablePointer<IdeviceFfiError>, stage: String) -> LocationSpooferError {
        let code = err.pointee.code
        let message = err.pointee.message.map { String(cString: $0) } ?? "Unknown FFI error"
        idevice_error_free(err)
        return .ffiError(stage: stage, code: code, message: message)
    }
}

// MARK: - Observable ViewModel

@MainActor
final class LocationSpoofer: ObservableObject {
    @Published private(set) var hasPairingFile = false
    @Published private(set) var pairingFileName: String?
    @Published private(set) var pairingImportedAt: Date?
    @Published private(set) var pairingFileSizeBytes: Int64 = 0

    @Published private(set) var isSpoofing = false
    @Published private(set) var isBusy = false
    @Published private(set) var spoofedCoordinate: CLLocationCoordinate2D?
    @Published private(set) var spoofStartedAt: Date?
    @Published private(set) var totalSpoofCount: Int = 0
    @Published private(set) var lastError: String?

    // On-device 6-digit Remote Pairing state (iOS Developer Mode pairing)
    @Published private(set) var isRemotePairingActive = false
    @Published private(set) var livePairingPIN: String?
    @Published private(set) var remotePairingError: String?
    @Published private(set) var remotePairingSucceeded = false

    @Published var targetDeviceIP: String {
        didSet {
            AppConstants.sharedDefaults.set(targetDeviceIP, forKey: AppConstants.StorageKey.targetDeviceIP)
        }
    }

    private final class AtomicCancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var canceled = false
        var isCanceled: Bool {
            lock.lock(); defer { lock.unlock() }
            return canceled
        }
        func set(_ value: Bool) {
            lock.lock(); canceled = value; lock.unlock()
        }
    }

    private var activeNetService: NetService?
    private var publishDelegate: BonjourPublishRetryDelegate?
    private var activeListenFd: Int32 = -1
    private let cancelFlag = AtomicCancelFlag()
    private let pairingQueue = DispatchQueue(label: "com.doom.locationvpn.remotepairing", qos: .userInitiated)
    private let keepAlive = BackgroundPairingKeepAlive()
    private let bridge = IDeviceLocationBridge()
    private let fileManager = FileManager.default

    init() {
        let savedIP = AppConstants.sharedDefaults.string(forKey: AppConstants.StorageKey.targetDeviceIP)
        self.targetDeviceIP = (savedIP?.isEmpty == false) ? savedIP! : AppConstants.defaultLockdownIP
        self.totalSpoofCount = AppConstants.sharedDefaults.integer(forKey: "doom.stats.spoofCount.v1")
        refreshPairingFileState()
        if !hasPairingFile {
            _ = scanDocumentsFolderForPairingFile()
        }
    }

    // MARK: - Pairing File Storage (Both Lockdown & On-Device RPPairing)

    private var storageFolderURL: URL {
        let supportDir = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let folder = supportDir.appendingPathComponent("DoomLocation", isDirectory: true)
        if !fileManager.fileExists(atPath: folder.path) {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }

    var pairingFileURL: URL {
        storageFolderURL.appendingPathComponent("device.mobiledevicepairing")
    }

    var rpPairingFileURL: URL {
        storageFolderURL.appendingPathComponent("device.rppairing")
    }

    var hasLockdownPairingFile: Bool {
        fileManager.fileExists(atPath: pairingFileURL.path)
    }

    var hasRPPairingFile: Bool {
        fileManager.fileExists(atPath: rpPairingFileURL.path)
    }

    func refreshPairingFileState() {
        let activeURL: URL? = hasRPPairingFile ? rpPairingFileURL : (hasLockdownPairingFile ? pairingFileURL : nil)
        guard let url = activeURL else {
            hasPairingFile = false
            pairingFileName = nil
            pairingImportedAt = nil
            pairingFileSizeBytes = 0
            return
        }

        hasPairingFile = true
        pairingFileName = AppConstants.sharedDefaults.string(forKey: AppConstants.StorageKey.pairingFileMetaName) ?? url.lastPathComponent
        pairingImportedAt = AppConstants.sharedDefaults.object(forKey: AppConstants.StorageKey.pairingFileMetaDate) as? Date
        if let attrs = try? fileManager.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int64 {
            pairingFileSizeBytes = size
        }
    }

    @discardableResult
    func scanDocumentsFolderForPairingFile() -> Bool {
        guard let docsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first,
              let files = try? fileManager.contentsOfDirectory(
                at: docsURL,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return false
        }

        let candidates = files.filter { url in
            let ext = url.pathExtension.lowercased()
            return ext == "mobiledevicepairing" || ext == "plist" || ext == "rppairing"
        }

        guard let match = candidates.first else { return false }
        do {
            try importPairingFile(from: match)
            return true
        } catch {
            return false
        }
    }

    func importPairingFile(from sourceURL: URL) throws {
        lastError = nil
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let data = try Data(contentsOf: sourceURL)
            guard !data.isEmpty else {
                throw LocationSpooferError.pairingImportFailed("Selected file is empty.")
            }

            let target = sourceURL.pathExtension.lowercased() == "rppairing" ? rpPairingFileURL : pairingFileURL
            try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])

            AppConstants.sharedDefaults.set(sourceURL.lastPathComponent, forKey: AppConstants.StorageKey.pairingFileMetaName)
            AppConstants.sharedDefaults.set(Date(), forKey: AppConstants.StorageKey.pairingFileMetaDate)
            bridge.disconnectOnly()
            refreshPairingFileState()
        } catch let spooferError as LocationSpooferError {
            lastError = spooferError.localizedDescription
            throw spooferError
        } catch {
            let wrapped = LocationSpooferError.pairingImportFailed(error.localizedDescription)
            lastError = wrapped.localizedDescription
            throw wrapped
        }
    }

    func deletePairingFile() {
        bridge.disconnectOnly()
        try? fileManager.removeItem(at: pairingFileURL)
        try? fileManager.removeItem(at: rpPairingFileURL)
        AppConstants.sharedDefaults.removeObject(forKey: AppConstants.StorageKey.pairingFileMetaName)
        AppConstants.sharedDefaults.removeObject(forKey: AppConstants.StorageKey.pairingFileMetaDate)
        isSpoofing = false
        spoofedCoordinate = nil
        spoofStartedAt = nil
        refreshPairingFileState()
    }

    // MARK: - Native iOS Bonjour (NetService) + Dual-Stack TCP + pairable_host_accept_fd

    private final class HostHandleBox: @unchecked Sendable {
        let ptr: OpaquePointer
        init(_ ptr: OpaquePointer) { self.ptr = ptr }
        deinit { pairable_host_free(ptr) }
    }

    private final class PinCallbackBox: @unchecked Sendable {
        let onPin: (String) -> Void
        init(onPin: @escaping (String) -> Void) { self.onPin = onPin }
    }

    func requestNotificationPermission() {
        PairingNotifier.requestPermission()
    }

    func startOnDeviceRemotePairing() {
        cancelOnDeviceRemotePairing()
        PairingNotifier.requestPermission()

        cancelFlag.set(false)
        let localCancelFlag = cancelFlag
        isRemotePairingActive = true
        livePairingPIN = nil
        remotePairingError = nil
        remotePairingSucceeded = false

        // Keep process & TCP socket alive while user is inside iPhone Settings
        keepAlive.start()

        // 1. Prepare host identity & Bonjour TXT records via Rust FFI
        var hostHandlePtr: OpaquePointer?
        var serviceIdPtr: UnsafeMutablePointer<CChar>?
        var txtDataPtr: UnsafeMutablePointer<UInt8>?
        var txtLen: Int = 0
        var hostAltIrk = [UInt8](repeating: 0, count: 16)

        let prepErr: UnsafeMutablePointer<IdeviceFfiError>? = "DoomGPS".withCString { cName in
            "Mac17,7".withCString { cModel in
                hostAltIrk.withUnsafeMutableBufferPointer { irkBuf in
                    pairable_host_prepare(
                        cName,
                        cModel,
                        false,
                        &hostHandlePtr,
                        &serviceIdPtr,
                        &txtDataPtr,
                        &txtLen,
                        irkBuf.baseAddress
                    )
                }
            }
        }

        if let prepErr {
            let msg = prepErr.pointee.message.map { String(cString: $0) } ?? "pairable_host_prepare failed"
            idevice_error_free(prepErr)
            keepAlive.stop()
            isRemotePairingActive = false
            remotePairingError = msg
            return
        }

        guard let hostHandle = hostHandlePtr,
              let cServiceId = serviceIdPtr,
              let cTxtPtr = txtDataPtr else {
            keepAlive.stop()
            isRemotePairingActive = false
            remotePairingError = "Failed to initialize pairable host."
            return
        }

        let hostBox = HostHandleBox(hostHandle)
        let serviceId = String(cString: cServiceId)
        let txtPlistData = Data(bytes: cTxtPtr, count: txtLen)
        idevice_string_free(cServiceId)
        idevice_data_free(cTxtPtr, UInt(txtLen))

        var txtDict: [String: Data] = [:]
        if let parsed = try? PropertyListSerialization.propertyList(from: txtPlistData, format: nil) as? [String: String] {
            for (k, v) in parsed {
                txtDict[k] = Data(v.utf8)
            }
        }

        // 2. Bind a dual-stack IPv6+IPv4 TCP listening socket
        let listenFd = Darwin.socket(AF_INET6, SOCK_STREAM, 0)
        guard listenFd >= 0 else {
            keepAlive.stop()
            isRemotePairingActive = false
            remotePairingError = "Failed to create TCP listener socket."
            return
        }

        var yes: Int32 = 1
        setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(listenFd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var v6Only: Int32 = 0
        setsockopt(listenFd, IPPROTO_IPV6, IPV6_V6ONLY, &v6Only, socklen_t(MemoryLayout<Int32>.size))

        var bindAddr = sockaddr_in6()
        bindAddr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        bindAddr.sin6_family = sa_family_t(AF_INET6)
        bindAddr.sin6_port = 0
        bindAddr.sin6_addr = in6addr_any

        let bindRes = withUnsafePointer(to: &bindAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(listenFd, sockPtr, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard bindRes == 0, Darwin.listen(listenFd, 8) == 0 else {
            Darwin.close(listenFd)
            keepAlive.stop()
            isRemotePairingActive = false
            remotePairingError = "Failed to bind/listen on local port."
            return
        }

        var boundAddr = sockaddr_in6()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in6>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(listenFd, sockPtr, &boundLen)
            }
        }
        let assignedPort = Int32(UInt16(bigEndian: boundAddr.sin6_port))
        activeListenFd = listenFd

        // 3. Publish cleanly once via Apple's native Bonjour (never mutate TXT mid-handshake!)
        let netService = NetService(
            domain: "local.",
            type: "_remotepairing-pairable-host._tcp.",
            name: serviceId,
            port: assignedPort
        )
        let retryDelegate = BonjourPublishRetryDelegate { !localCancelFlag.isCanceled }
        publishDelegate = retryDelegate
        netService.delegate = retryDelegate
        netService.includesPeerToPeer = true
        netService.setTXTRecord(NetService.data(fromTXTRecord: txtDict))
        netService.schedule(in: .main, forMode: .common)
        netService.publish()
        activeNetService = netService

        let destPath = rpPairingFileURL.path
        let pinBox = PinCallbackBox { [weak self] rawPin in
            let digits = rawPin.filter(\.isNumber)
            let formatted: String
            if digits.count == 6 {
                let idx = digits.index(digits.startIndex, offsetBy: 3)
                formatted = "\(digits[..<idx]) \(digits[idx...])"
            } else {
                formatted = rawPin
            }

            PairingNotifier.sendPinNotification(formattedPin: formatted)

            Task { @MainActor [weak self] in
                self?.livePairingPIN = formatted
                UIPasteboard.general.string = digits.isEmpty ? rawPin : digits
            }
        }

        // 4. Accept connections without blocking: each clientFd runs concurrently so speculative
        // probes never invalidate or block the real iOS SRP pair-setup connection.
        pairingQueue.async { [weak self] in
            defer {
                Darwin.close(listenFd)
            }

            while !localCancelFlag.isCanceled {
                var pfd = pollfd(fd: listenFd, events: Int16(POLLIN), revents: 0)
                let ready = Darwin.poll(&pfd, 1, 250)
                if ready <= 0 { continue }
                if (pfd.revents & Int16(POLLIN)) == 0 { continue }

                var peerStorage = sockaddr_storage()
                var peerLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let clientFd = withUnsafeMutablePointer(to: &peerStorage) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                        Darwin.accept(listenFd, sockPtr, &peerLen)
                    }
                }
                if clientFd < 0 { continue }

                var optOne: Int32 = 1
                setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &optOne, socklen_t(MemoryLayout<Int32>.size))
                setsockopt(clientFd, SOL_SOCKET, SO_KEEPALIVE, &optOne, socklen_t(MemoryLayout<Int32>.size))
                setsockopt(clientFd, IPPROTO_TCP, TCP_NODELAY, &optOne, socklen_t(MemoryLayout<Int32>.size))

                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let retainedCtx = Unmanaged.passRetained(pinBox).toOpaque()
                    defer {
                        Unmanaged<PinCallbackBox>.fromOpaque(retainedCtx).release()
                        Darwin.close(clientFd)
                    }

                    let pinCallback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { cPin, ctx in
                        guard let cPin, let ctx else { return }
                        let pinStr = String(cString: cPin)
                        let cbBox = Unmanaged<PinCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                        cbBox.onPin(pinStr)
                    }

                    var rpFilePtr: OpaquePointer?
                    let acceptErr = pairable_host_accept_fd(
                        hostBox.ptr,
                        clientFd,
                        pinCallback,
                        retainedCtx,
                        nil,
                        &rpFilePtr
                    )

                    if let acceptErr {
                        let msg = acceptErr.pointee.message.map { String(cString: $0) } ?? "Pairing handshake error"
                        idevice_error_free(acceptErr)
                        Task { @MainActor [weak self] in
                            if !localCancelFlag.isCanceled {
                                self?.remotePairingError = msg
                            }
                        }
                        return
                    }

                    if let rpFile = rpFilePtr {
                        localCancelFlag.set(true)
                        let writeErr = destPath.withCString { cPath in
                            rp_pairing_file_write(rpFile, cPath)
                        }
                        rp_pairing_file_free(rpFile)

                        if let writeErr {
                            let msg = writeErr.pointee.message.map { String(cString: $0) } ?? "Failed to write pairing file"
                            idevice_error_free(writeErr)
                            Task { @MainActor [weak self] in
                                self?.finishPairingUI(success: false, error: msg)
                            }
                            return
                        }

                        // Wait for iOS to finish verifying M6 & saving the pairing record
                        // and close its own end of the TCP connection before we close `clientFd`
                        // or stop Bonjour (prevents "Internal logic error: Connection was invalidated").
                        let deadline = Date().addingTimeInterval(4.0)
                        var drainBuf = [UInt8](repeating: 0, count: 256)
                        while Date() < deadline {
                            var dpfd = pollfd(fd: clientFd, events: Int16(POLLIN), revents: 0)
                            let pr = Darwin.poll(&dpfd, 1, 200)
                            if pr > 0 {
                                let n = Darwin.recv(clientFd, &drainBuf, drainBuf.count, 0)
                                if n <= 0 {
                                    // Peer (iOS) cleanly closed the socket after saving pairing!
                                    break
                                }
                            } else if pr < 0 {
                                break
                            }
                        }

                        PairingNotifier.sendSuccessNotification()
                        Task { @MainActor [weak self] in
                            self?.finishPairingUI(success: true, error: nil)
                        }
                    }
                }
            }
        }
    }

    private func finishPairingUI(success: Bool, error: String?) {
        stopBonjourAndSocket()
        keepAlive.stop()
        isRemotePairingActive = false
        if success {
            AppConstants.sharedDefaults.set("DoomGPS.rppairing", forKey: AppConstants.StorageKey.pairingFileMetaName)
            AppConstants.sharedDefaults.set(Date(), forKey: AppConstants.StorageKey.pairingFileMetaDate)
            refreshPairingFileState()
            remotePairingError = nil
            remotePairingSucceeded = true
        } else if let error {
            remotePairingError = error
        }
    }

    private func stopBonjourAndSocket() {
        if let service = activeNetService {
            service.stop()
            service.remove(from: .main, forMode: .common)
            activeNetService = nil
        }
        publishDelegate = nil
        activeListenFd = -1
    }

    func cancelOnDeviceRemotePairing() {
        cancelFlag.set(true)
        stopBonjourAndSocket()
        keepAlive.stop()
        isRemotePairingActive = false
    }

    // MARK: - Location Simulation API

    func setLocation(lat: Double, lon: Double) async throws {
        guard hasPairingFile else {
            let err = LocationSpooferError.missingPairingFile
            lastError = err.localizedDescription
            throw err
        }

        let ip = targetDeviceIP.trimmingCharacters(in: .whitespacesAndNewlines)
        lastError = nil
        isBusy = true
        defer { isBusy = false }

        var rpAddresses: [Data] = []
        if hasRPPairingFile {
            let discovery = RemotePairingDiscovery()
            rpAddresses = await discovery.discoverAddresses(timeout: 5.5)
        }

        do {
            try await bridge.setLocation(
                latitude: lat,
                longitude: lon,
                lockdownPairingPath: hasLockdownPairingFile ? pairingFileURL.path : nil,
                rpPairingPath: hasRPPairingFile ? rpPairingFileURL.path : nil,
                deviceIP: ip,
                discoveredRPAddresses: rpAddresses
            )
            isSpoofing = true
            if spoofStartedAt == nil {
                spoofStartedAt = Date()
            }
            spoofedCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            totalSpoofCount += 1
            AppConstants.sharedDefaults.set(totalSpoofCount, forKey: "doom.stats.spoofCount.v1")
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    func clearLocation() async throws {
        guard hasPairingFile else {
            isSpoofing = false
            spoofedCoordinate = nil
            spoofStartedAt = nil
            bridge.disconnectOnly()
            return
        }

        let ip = targetDeviceIP.trimmingCharacters(in: .whitespacesAndNewlines)
        lastError = nil
        isBusy = true
        defer { isBusy = false }

        var rpAddresses: [Data] = []
        if hasRPPairingFile {
            let discovery = RemotePairingDiscovery()
            rpAddresses = await discovery.discoverAddresses(timeout: 2.5)
        }

        do {
            try await bridge.clearLocation(
                lockdownPairingPath: hasLockdownPairingFile ? pairingFileURL.path : nil,
                rpPairingPath: hasRPPairingFile ? rpPairingFileURL.path : nil,
                deviceIP: ip,
                discoveredRPAddresses: rpAddresses
            )
            isSpoofing = false
            spoofedCoordinate = nil
            spoofStartedAt = nil
        } catch {
            lastError = error.localizedDescription
            isSpoofing = false
            spoofedCoordinate = nil
            spoofStartedAt = nil
            throw error
        }
    }
}
