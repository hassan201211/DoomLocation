import CoreLocation
import Darwin
import Foundation
import IDevice

// MARK: - Errors

enum LocationSpooferError: LocalizedError {
    case missingPairingFile
    case invalidDeviceIP(String)
    case pairingImportFailed(String)
    case ffiError(stage: String, code: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .missingPairingFile:
            return "No .mobiledevicepairing file is imported."
        case .invalidDeviceIP(let ip):
            return "Invalid target device IP address: \(ip)"
        case .pairingImportFailed(let reason):
            return "Failed to import pairing file: \(reason)"
        case .ffiError(let stage, let code, let message):
            return "\(stage) failed [\(code)]: \(message)"
        }
    }
}

// MARK: - Low-level IDevice Rust FFI Session (iOS 17+ CoreDeviceProxy -> RSD -> DVT)

/// Owns the active C/Rust FFI handles for `jkcoxson/idevice` DVT LocationSimulation.
/// All calls run on a dedicated serial background queue because `idevice` adapter/stream
/// handles are not thread-safe across concurrent callers.
private final class IDeviceLocationBridge {
    private let queue = DispatchQueue(label: "com.doom.locationvpn.idevice.ffi", qos: .userInitiated)
    private static var loggerInitialized = false

    private var adapter: OpaquePointer?
    private var handshake: OpaquePointer?
    private var remoteServer: OpaquePointer?
    private var locationSim: OpaquePointer?
    private var connectedIP: String?
    private var connectedPairingPath: String?

    deinit {
        teardownHandlesLocked()
    }

    func setLocation(
        latitude: Double,
        longitude: Double,
        pairingPath: String,
        deviceIP: String
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try self.ensureConnectedLocked(pairingPath: pairingPath, deviceIP: deviceIP)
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
                    // Reset stale handles on failure so the next attempt starts clean.
                    self.teardownHandlesLocked()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func clearLocation(pairingPath: String, deviceIP: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    if self.locationSim == nil {
                        try self.ensureConnectedLocked(pairingPath: pairingPath, deviceIP: deviceIP)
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

    // MARK: - Private FFI Handshake

    private func ensureConnectedLocked(pairingPath: String, deviceIP: String) throws {
        if !Self.loggerInitialized {
            _ = idevice_init_logger(IDevice.Info, IDevice.Disabled, nil)
            Self.loggerInitialized = true
        }

        if locationSim != nil,
           connectedIP == deviceIP,
           connectedPairingPath == pairingPath {
            return
        }

        teardownHandlesLocked()

        // 1. Build sockaddr_in for lockdownd (port 62078)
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

        // 2. Read pairing file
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

        // 3. Create TCP provider (consumes `pairing` on success; free on failure)
        var providerPtr: OpaquePointer?
        let providerErr: UnsafeMutablePointer<IdeviceFfiError>? = withUnsafePointer(to: &addrIn) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                "DoomLocation".withCString { labelPtr in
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

        // 4. Connect to CoreDeviceProxy
        var coreDevicePtr: OpaquePointer?
        let cdpErr = core_device_proxy_connect(provider, &coreDevicePtr)
        idevice_provider_free(provider)
        if let err = cdpErr {
            throw consumeFFIError(err, stage: "core_device_proxy_connect")
        }
        guard let coreDevice = coreDevicePtr else {
            throw LocationSpooferError.ffiError(stage: "core_device_proxy_connect", code: -1, message: "Null CoreDeviceProxy handle")
        }

        // 5. Retrieve server RSD port
        var rsdPort: UInt16 = 0
        if let err = core_device_proxy_get_server_rsd_port(coreDevice, &rsdPort) {
            core_device_proxy_free(coreDevice)
            throw consumeFFIError(err, stage: "core_device_proxy_get_server_rsd_port")
        }

        // 6. Create software TCP adapter (consumes `coreDevice` unconditionally)
        var adapterPtr: OpaquePointer?
        try checkFFI(
            core_device_proxy_create_tcp_adapter(coreDevice, &adapterPtr),
            stage: "core_device_proxy_create_tcp_adapter"
        )
        guard let adapter = adapterPtr else {
            throw LocationSpooferError.ffiError(stage: "core_device_proxy_create_tcp_adapter", code: -1, message: "Null AdapterHandle")
        }
        self.adapter = adapter

        // 7. Connect adapter to RSD port
        var streamPtr: OpaquePointer?
        try checkFFI(
            adapter_connect(adapter, rsdPort, &streamPtr),
            stage: "adapter_connect"
        )
        guard let stream = streamPtr else {
            throw LocationSpooferError.ffiError(stage: "adapter_connect", code: -1, message: "Null RSD stream")
        }

        // 8. Perform RSD handshake (consumes `stream` unconditionally)
        var handshakePtr: OpaquePointer?
        try checkFFI(
            rsd_handshake_new(stream, &handshakePtr),
            stage: "rsd_handshake_new"
        )
        guard let handshake = handshakePtr else {
            throw LocationSpooferError.ffiError(stage: "rsd_handshake_new", code: -1, message: "Null RsdHandshakeHandle")
        }
        self.handshake = handshake

        // 9. Connect DVT RemoteServerClient over RSD
        var remoteServerPtr: OpaquePointer?
        try checkFFI(
            remote_server_connect_rsd(adapter, handshake, &remoteServerPtr),
            stage: "remote_server_connect_rsd"
        )
        guard let remoteServer = remoteServerPtr else {
            throw LocationSpooferError.ffiError(stage: "remote_server_connect_rsd", code: -1, message: "Null RemoteServerHandle")
        }
        self.remoteServer = remoteServer

        // 10. Open DVT LocationSimulationClient
        var locationSimPtr: OpaquePointer?
        try checkFFI(
            location_simulation_new(remoteServer, &locationSimPtr),
            stage: "location_simulation_new"
        )
        guard let locationSim = locationSimPtr else {
            throw LocationSpooferError.ffiError(stage: "location_simulation_new", code: -1, message: "Null LocationSimulationHandle")
        }
        self.locationSim = locationSim
        self.connectedIP = deviceIP
        self.connectedPairingPath = pairingPath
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
        connectedIP = nil
        connectedPairingPath = nil
    }

    private func checkFFI(_ err: UnsafeMutablePointer<IdeviceFfiError>?, stage: String) throws {
        if let err = err {
            throw consumeFFIError(err, stage: stage)
        }
    }

    private func consumeFFIError(_ err: UnsafeMutablePointer<IdeviceFfiError>, stage: String) -> LocationSpooferError {
        let code = err.pointee.code
        let message: String
        if let msgPtr = err.pointee.message {
            message = String(cString: msgPtr)
        } else {
            message = "Unknown FFI error"
        }
        idevice_error_free(err)
        return .ffiError(stage: stage, code: code, message: message)
    }
}

// MARK: - Observable ViewModel

/// High-level GPS Location Spoofer managing the `.mobiledevicepairing` file and `IDevice` FFI calls.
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

    private var remotePairingCancelPtr: OpaquePointer?
    private let pairingQueue = DispatchQueue(label: "com.doom.locationvpn.remotepairing", qos: .userInitiated)

    @Published var targetDeviceIP: String {
        didSet {
            AppConstants.sharedDefaults.set(targetDeviceIP, forKey: AppConstants.StorageKey.targetDeviceIP)
        }
    }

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

    /// Scans the app's public Files folder (`On My iPhone / DoomGPS`) for any
    /// `.mobiledevicepairing` or `.plist` pairing file and imports it automatically.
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
            return ext == "mobiledevicepairing" || ext == "plist"
        }

        guard let match = candidates.first else { return false }
        do {
            try importPairingFile(from: match)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Pairing File Storage

    var pairingFileURL: URL {
        let supportDir = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let folder = supportDir.appendingPathComponent("DoomLocation", isDirectory: true)
        if !fileManager.fileExists(atPath: folder.path) {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder.appendingPathComponent("device.mobiledevicepairing")
    }

    func refreshPairingFileState() {
        let url = pairingFileURL
        guard fileManager.fileExists(atPath: url.path) else {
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
            try data.write(to: pairingFileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])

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
        AppConstants.sharedDefaults.removeObject(forKey: AppConstants.StorageKey.pairingFileMetaName)
        AppConstants.sharedDefaults.removeObject(forKey: AppConstants.StorageKey.pairingFileMetaDate)
        isSpoofing = false
        spoofedCoordinate = nil
        refreshPairingFileState()
    }

    // MARK: - On-Device 6-Digit PIN Remote Pairing (idevice pairable_host_accept)

    private final class PinCallbackBox {
        let onPin: (String) -> Void
        init(onPin: @escaping (String) -> Void) { self.onPin = onPin }
    }

    func startOnDeviceRemotePairing() {
        cancelOnDeviceRemotePairing()

        isRemotePairingActive = true
        livePairingPIN = nil
        remotePairingError = nil
        remotePairingSucceeded = false

        let cancelPtr = pairable_host_cancel_new()
        remotePairingCancelPtr = cancelPtr

        let destPath = pairingFileURL.path
        let box = PinCallbackBox { [weak self] rawPin in
            let digits = rawPin.filter(\.isNumber)
            let formatted: String
            if digits.count == 6 {
                let idx = digits.index(digits.startIndex, offsetBy: 3)
                formatted = "\(digits[..<idx]) \(digits[idx...])"
            } else {
                formatted = rawPin
            }
            Task { @MainActor [weak self] in
                self?.livePairingPIN = formatted
            }
        }
        let retainedCtx = Unmanaged.passRetained(box).toOpaque()

        pairingQueue.async { [weak self] in
            defer {
                Unmanaged<PinCallbackBox>.fromOpaque(retainedCtx).release()
            }

            let pinCallback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { cPin, ctx in
                guard let cPin, let ctx else { return }
                let pinStr = String(cString: cPin)
                let cbBox = Unmanaged<PinCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                cbBox.onPin(pinStr)
            }

            var rpFilePtr: OpaquePointer?
            let errPtr: UnsafeMutablePointer<IdeviceFfiError>? = "DoomGPS".withCString { cName in
                "Mac17,7".withCString { cModel in
                    pairable_host_accept(
                        cName,
                        cModel,
                        0,
                        pinCallback,
                        retainedCtx,
                        cancelPtr,
                        nil,
                        nil,
                        &rpFilePtr
                    )
                }
            }

            if let errPtr {
                let msg = errPtr.pointee.message.map { String(cString: $0) } ?? "Remote pairing error"
                let code = errPtr.pointee.code
                idevice_error_free(errPtr)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.releaseCancelToken()
                    self.isRemotePairingActive = false
                    if !msg.localizedCaseInsensitiveContains("CanceledByUser") {
                        self.remotePairingError = "[\(code)] \(msg)"
                    }
                }
                return
            }

            if let rpFile = rpFilePtr {
                let writeErr = destPath.withCString { cPath in
                    rp_pairing_file_write(rpFile, cPath)
                }
                rp_pairing_file_free(rpFile)

                if let writeErr {
                    let msg = writeErr.pointee.message.map { String(cString: $0) } ?? "Failed to write pairing file"
                    idevice_error_free(writeErr)
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.releaseCancelToken()
                        self.isRemotePairingActive = false
                        self.remotePairingError = msg
                    }
                    return
                }

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.releaseCancelToken()
                    AppConstants.sharedDefaults.set("DoomGPS.mobiledevicepairing", forKey: AppConstants.StorageKey.pairingFileMetaName)
                    AppConstants.sharedDefaults.set(Date(), forKey: AppConstants.StorageKey.pairingFileMetaDate)
                    self.refreshPairingFileState()
                    self.isRemotePairingActive = false
                    self.remotePairingSucceeded = true
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.releaseCancelToken()
                    self?.isRemotePairingActive = false
                }
            }
        }
    }

    func cancelOnDeviceRemotePairing() {
        if let cancelPtr = remotePairingCancelPtr {
            pairable_host_cancel_signal(cancelPtr)
        }
        isRemotePairingActive = false
    }

    private func releaseCancelToken() {
        if let cancelPtr = remotePairingCancelPtr {
            pairable_host_cancel_free(cancelPtr)
            remotePairingCancelPtr = nil
        }
    }

    // MARK: - Location Simulation API

    func setLocation(lat: Double, lon: Double) async throws {
        guard hasPairingFile else {
            let err = LocationSpooferError.missingPairingFile
            lastError = err.localizedDescription
            throw err
        }

        let ip = targetDeviceIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else {
            let err = LocationSpooferError.invalidDeviceIP(ip)
            lastError = err.localizedDescription
            throw err
        }

        lastError = nil
        isBusy = true
        defer { isBusy = false }

        do {
            try await bridge.setLocation(
                latitude: lat,
                longitude: lon,
                pairingPath: pairingFileURL.path,
                deviceIP: ip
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
            bridge.disconnectOnly()
            return
        }

        let ip = targetDeviceIP.trimmingCharacters(in: .whitespacesAndNewlines)
        lastError = nil
        isBusy = true
        defer { isBusy = false }

        do {
            try await bridge.clearLocation(
                pairingPath: pairingFileURL.path,
                deviceIP: ip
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
