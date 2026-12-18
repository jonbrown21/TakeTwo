import Foundation
import AppKit
import CryptoKit
import IOKit
import Photos
import ImageIO
import EntregaDriver
import QuickTakeCore

struct PhotoRecord: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let number: Int
    let width: Int
    let height: Int
    let original: String
    let preview: String
    let importedAt: Date
    var isJPEGOriginal: Bool { original.lowercased().hasSuffix(".jpg") }
    var originalExtension: String { isJPEGOriginal ? ".jpg" : ".qtk" }
}
struct CameraCapabilities {
    let canCapture = true
    let canCopy = true
    let canCopyAndRemove = false
    let hasLiveView = false
    let removalExplanation = "QuickTake 100/150 only has a documented erase-all command. Copy and Remove is unavailable; your originals stay on the camera."
}
enum PhotoFiles {
    static func copyVerified(from source:URL, to target:URL) throws {
        let data = try Data(contentsOf:source)
        if FileManager.default.fileExists(atPath:target.path) {
            guard try Data(contentsOf:target) == data else { throw EntregaError("A different file already exists at " + target.lastPathComponent) }
        } else { try FileManager.default.copyItem(at:source,to:target) }
        guard try Data(contentsOf:target) == data else { throw EntregaError("Copy verification failed; source preserved") }
    }

    static func jpegCaptureDate(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString:Any] else { return nil }
        return exif[kCGImagePropertyExifDateTimeOriginal] as? String
    }

    static func decode(_ original: URL, number: Int, into directory: URL) throws -> PhotoRecord {
        let data = try Data(contentsOf: original)
        if data.starts(with:[0xff,0xd8]) {
            guard data.count < 2_000_000, data.suffix(2) == Data([0xff,0xd9]),
                  let source = CGImageSourceCreateWithData(data as CFData,nil),
                  CGImageSourceGetType(source) as String? == "public.jpeg",
                  CGImageSourceGetStatus(source) == .statusComplete,
                  let image = CGImageSourceCreateImageAtIndex(source,0,nil),
                  image.width > 0, image.width <= 4096, image.height > 0, image.height <= 4096 else {
                throw EntregaError("Incomplete or invalid camera JPEG")
            }
            let id = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let jpeg = directory.appendingPathComponent(id + ".jpg")
            if FileManager.default.fileExists(atPath:jpeg.path) {
                guard try Data(contentsOf:jpeg) == data else { throw EntregaError("An existing original is damaged. Neither copy was overwritten.") }
            } else { try data.write(to:jpeg,options:.atomic) }
            return PhotoRecord(id:id,title:String(format:"Photo %02d",number),number:number,width:image.width,height:image.height,original:jpeg.lastPathComponent,preview:jpeg.lastPathComponent,importedAt:Date())
        }
        guard data.count > 736, data.count < 2_000_000,
              ["qktn", "qktk"].contains(String(data: data.prefix(4), encoding: .ascii) ?? "") else { throw EntregaError("Not a supported QuickTake original") }
        let payloadLength = Int(data[9]) << 16 | Int(data[10]) << 8 | Int(data[11])
        guard payloadLength == data.count - 736 else { throw EntregaError("Incomplete QuickTake original; original file is untouched") }
        let height = Int(data[544]) * 256 + Int(data[545]), width = Int(data[546]) * 256 + Int(data[547])
        guard [320,640].contains(width), [240,480].contains(height) else { throw EntregaError("Unsupported original dimensions") }
        let id = SHA256.hash(data: data).map { String(format:"%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let raw = directory.appendingPathComponent(id + ".qtk"), jpeg = directory.appendingPathComponent(id + ".jpg")
        if FileManager.default.fileExists(atPath: raw.path) {
            guard try Data(contentsOf:raw) == data else { throw EntregaError("An existing library original is damaged. Neither copy was overwritten.") }
        } else { try data.write(to: raw, options: .atomic) }
        if !FileManager.default.fileExists(atPath: jpeg.path) {
            let candidates = [Bundle.main.url(forResource:"quicktake-decode", withExtension:nil), ProcessInfo.processInfo.environment["QUICKTAKE_DECODER"].map { URL(fileURLWithPath:$0) }].compactMap { $0 }
            guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath:$0.path) }) else { throw EntregaError("The bundled photo decoder is missing. Rebuild the app.") }
            let tiff = directory.appendingPathComponent(UUID().uuidString + ".tiff")
            defer { try? FileManager.default.removeItem(at:tiff) }
            FileManager.default.createFile(atPath:tiff.path, contents:nil)
            let output = try FileHandle(forWritingTo:tiff); defer { try? output.close() }
            let process = Process(); process.executableURL = executable; process.arguments = ["-c","-T","-q","3",raw.path]
            process.standardOutput = output; let error = Pipe(); process.standardError = error
            try process.run()
            let deadline = Date().addingTimeInterval(20)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval:0.03) }
            if process.isRunning { process.terminate(); process.waitUntilExit(); throw EntregaError("Photo decoding timed out; original preserved") }
            guard process.terminationStatus == 0 else { throw EntregaError("Unable to decode this original: " + (String(data:error.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8) ?? "decoder error")) }
            guard let bitmap = NSBitmapImageRep(data:try Data(contentsOf:tiff)), let jpg = bitmap.representation(using:.jpeg, properties:[.compressionFactor:0.95]) else { throw EntregaError("Could not create the photo preview") }
            try jpg.write(to:jpeg,options:.atomic)
        }
        return PhotoRecord(id:id,title:String(format:"Photo %02d",number),number:number,width:width,height:height,original:raw.lastPathComponent,preview:jpeg.lastPathComponent,importedAt:Date())
    }
}
@MainActor final class PhotoLibraryModel: ObservableObject {
    @Published var completedExports: [String:String] = [:]
    @Published var cleanupOffered = false
    @Published var cameraDeletionOffered = false
    @Published var exportSuccess: String?
    private var exportBookmarks: [String:Data] = [:]
    @Published var cameraPhotosLoaded = false
    @Published var library: [PhotoRecord] = []
    @Published var cameraPhotos: [PhotoRecord] = []
    @Published var latestCapture: PhotoRecord?
    @Published var discoveryComplete = false
    @Published var usbCandidates: [String] = []
    @Published var adapterDevices: [AdapterObservation] = []
    @Published var installedDriverIDs: [String] = []
    @Published var checkingDrivers = false
    @Published var serialPorts: [SystemSerialPort] = []
    @Published var selectedPort = ""
    @Published var info: CameraInfo?
    @Published var busy = false
    @Published private(set) var capturing = false
    @Published private(set) var checkingConnection = false
    @Published private(set) var connectionIssue: String?
    var cameraEditInProgress = false
    private var lastCameraResponse = Date.distantPast
    @Published var progress = 0.0
    @Published var status = "Ready to connect a camera"
    @Published var lastError: String?
    @Published var log = ""
    @Published var baud = 57600
    @Published var expectedCount = 0
    @Published var cancelRequested = false
    let capabilities = CameraCapabilities()
    var supportsCameraControls: Bool { info?.supportsCameraControls ?? false }
    let libraryURL: URL
    let cacheURL: URL
    private let queue = DispatchQueue(label:"QuickTake.photo-work",qos:.userInitiated)
    private var timer: Timer?
    private var requestedCameraBrowse = ProcessInfo.processInfo.arguments.contains("--camera-browse")
    private var cancellation = CancellationFlag()
    init(libraryDirectory:URL? = nil, discoverDevices:Bool = true) {
        let args = ProcessInfo.processInfo.arguments
        if let libraryDirectory { libraryURL = libraryDirectory }
        else if let i = args.firstIndex(of:"--library"), args.indices.contains(i+1) { libraryURL = URL(fileURLWithPath:args[i+1],isDirectory:true) }
        else { libraryURL = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("QuickTake Transfers",isDirectory:true) }
        if let data = try? Data(contentsOf:libraryURL.appendingPathComponent("exports.json")), let saved = try? JSONDecoder().decode([String:String].self,from:data) { completedExports = saved }
        if let data = try? Data(contentsOf:libraryURL.appendingPathComponent("export-folders.json")), let saved = try? JSONDecoder().decode([String:Data].self,from:data) { exportBookmarks = saved }
        cacheURL = libraryURL.appendingPathComponent("Camera Cache",isDirectory:true)
        if let data = try? Data(contentsOf:libraryURL.appendingPathComponent("library.json")), let photos = try? JSONDecoder().decode([PhotoRecord].self,from:data) { library = photos }
        if args.contains("--setup-preview") { discoveryComplete = true }
        else if discoverDevices {
        scan()
        timer = Timer.scheduledTimer(withTimeInterval:5,repeats:true) { [weak self] _ in Task { @MainActor in if let self, !self.busy { self.scan(); self.checkCameraIfDue() } } }
        }
        if let i = args.firstIndex(of:"--import-folder"), args.indices.contains(i+1) {
            let folder = URL(fileURLWithPath:args[i+1]); let files = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []).filter{$0.pathExtension == "qtk"}.sorted{$0.lastPathComponent < $1.lastPathComponent}
            importFiles(files)
        }
    }
    var portChoices: [(String,String)] {
        serialPorts.filter { Self.isCameraCandidate($0.name) }.map { port in
            let profile = AdapterProfile.macSerialAdapters.first { profile in
                adapterDevices.contains { $0.port == port.path && profile.matches($0) }
            }
            return (port.id, profile?.name ?? port.name)
        }
    }
    var detectedAdapterProfile: AdapterProfile? {
        AdapterProfile.macSerialAdapters.first { profile in
            adapterDevices.contains { $0.port == selectedPort && profile.matches($0) }
        }
    }
    nonisolated static func isCameraCandidate(_ name:String) -> Bool {
        let value = name.lowercased()
        return !["bluetooth", "debug", "powerbeats", "airpods"].contains(where:value.contains)
    }
    nonisolated static func usbAdapterNames() -> [String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOUSBHostDevice"),&iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names = Set<String>()
        while true {
            let device = IOIteratorNext(iterator); if device == 0 { break }; defer { IOObjectRelease(device) }
            let vendor = IORegistryEntryCreateCFProperty(device,"idVendor" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber
            let product = IORegistryEntryCreateCFProperty(device,"USB Product Name" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? String ?? "USB adapter"
            if let v = vendor?.intValue, [0x1645,0x0403,0x067b,0x06cd,0x10c4,0x1a86].contains(v) { names.insert(product) }
        }
        return names.sorted()
    }
    var shouldOfferAdapterSetup: Bool { discoveryComplete && !selectedAvailable }
    var selectedAvailable: Bool { portChoices.contains{$0.0 == selectedPort} }
    func append(_ line: String) { log += line + "\n"; if log.count > 250_000 { log = String(log.suffix(200_000)) } }
    func scan() {
        guard !busy else { return }
        queue.async {
            let ports = SystemSerialPort.discover(); let usb = Self.usbAdapterNames(); let devices = AdapterDiscovery.devices()
            DispatchQueue.main.async {
                self.serialPorts = ports; self.usbCandidates = usb; self.adapterDevices = devices; self.discoveryComplete = true
                if !self.portChoices.contains(where:{$0.0 == self.selectedPort}) {
                    self.info = nil
                    self.selectedPort = self.portChoices.count == 1 ? self.portChoices[0].0 : ""
                }
                if self.requestedCameraBrowse && self.selectedAvailable && !self.busy { self.connect() }
            }
        }
    }
    func checkSelectedAdapterDriver() {
        guard !checkingDrivers else { return }
        checkingDrivers = true
        queue.async {
            let drivers = AdapterDiscovery.installedDrivers()
            DispatchQueue.main.async { self.installedDriverIDs = drivers; self.checkingDrivers = false }
        }
    }
    func cancel() { cancellation.cancel(); cancelRequested = true; status = "Finishing the current read safely…" }
    private func start(_ title:String, quiet:Bool = false, work:@escaping () throws -> Void) {
        guard !busy else { return }; busy = true; lastError = nil
        if !quiet { exportSuccess = nil; cameraDeletionOffered = false }
        progress = 0; status = title; append("— " + title)
        cancellation = CancellationFlag(); cancelRequested = false
        queue.async {
            do { try work(); DispatchQueue.main.async { self.busy = false; self.capturing = false; self.checkingConnection = false; self.cancelRequested = false; self.progress = 1; self.status = "Operation completed"; self.append("Operation completed")
                if let path = ProcessInfo.processInfo.environment["QUICKTAKE_ACCEPTANCE_REPORT"] {
                    let report: [String:Any] = ["status":"passed", "cameraPhotos":self.cameraPhotos.count, "libraryPhotos":self.library.count, "cameraCount":self.info?.pictures ?? -1]
                    try? JSONSerialization.data(withJSONObject:report,options:.prettyPrinted).write(to:URL(fileURLWithPath:path),options:.atomic)
                }
                if self.requestedCameraBrowse && self.info != nil { self.requestedCameraBrowse = false; self.browse() }
            } }
            catch { DispatchQueue.main.async { self.busy = false; self.capturing = false; self.checkingConnection = false; self.cancelRequested = false; if !quiet { self.lastError = error.localizedDescription }; self.status = error.localizedDescription; self.append("ERROR: " + error.localizedDescription)
                if let path = ProcessInfo.processInfo.environment["QUICKTAKE_ACCEPTANCE_REPORT"] {
                    print("TAKETWO_ACCEPTANCE_FAILED " + error.localizedDescription)
                    try? JSONSerialization.data(withJSONObject:["status":"failed","error":error.localizedDescription]).write(to:URL(fileURLWithPath:path),options:.atomic)
                } } }
        }
    }
    private func session(_ title:String, quiet:Bool = false, action:@escaping (QuickTakeCamera,CameraInfo,CancellationFlag) throws -> Void) {
        guard !busy else { return }
        guard selectedAvailable else { info = nil; checkingConnection = false; lastError = "No ready camera port. Install your adapter’s driver separately, then refresh devices."; return }
        let port = serialPorts.first{$0.id == selectedPort}, baud = self.baud
        let preferredModel = info?.model
        let entregaPort = adapterDevices.contains { $0.vendor == 0x1645 && $0.product == 0x0083 && $0.port == port?.path }
        checkingConnection = true
        start("Checking camera connection…",quiet:quiet) {
            let transport: SerialTransport
            var serial: SystemSerialTransport?
            defer { serial?.close() }
            if let port { let channel = try SystemSerialTransport(port:port,wakeLine:entregaPort ? .rts : .dtr); serial = channel; transport = channel }
            else { throw EntregaError("Selected port disconnected") }
            let camera = QuickTakeCamera(transport:transport,preferredModel:preferredModel,log:{ line in DispatchQueue.main.async { self.append(line) } })
            defer { camera.disconnect() }
            let info: CameraInfo
            do { info = try camera.connect(baud:baud) }
            catch { DispatchQueue.main.async { self.info = nil; self.connectionIssue = "Camera not responding. Wake it or check its batteries, then reconnect."; self.requestedCameraBrowse = false }; throw error }
            DispatchQueue.main.async { self.info = info; self.connectionIssue = nil; self.lastCameraResponse = Date(); self.expectedCount = info.pictures; self.checkingConnection = false; self.status = title }
            do { try action(camera,info,self.cancellation) }
            catch {
                if !camera.connected { DispatchQueue.main.async {
                    self.info = nil; self.connectionIssue = "Camera stopped responding. Wake it or check its batteries, then reconnect."
                } }
                throw error
            }
            DispatchQueue.main.async { self.lastCameraResponse = Date() }
        }
    }
    func checkCameraIfDue() {
        guard !busy, !cameraEditInProgress, !checkingConnection, info != nil, selectedAvailable,
              NSApp?.isActive == true, Date().timeIntervalSince(lastCameraResponse) >= 30 else { return }
        checkingConnection = true
        session("Checking camera connection…",quiet:true) { camera,_,_ in try camera.ping() }
    }
    func connect() { session("Connecting to camera") { camera,_,_ in try camera.ping() } }
    func browse() {
        guard !busy, info != nil, selectedAvailable else { return }
        cameraPhotosLoaded = false
        let directory = cacheURL
        var imported = library
        cameraPhotos = []
        session("Loading photos…") { camera,info,cancel in
            try FileManager.default.createDirectory(at:self.libraryURL,withIntermediateDirectories:true)
            for n in 1...max(1,info.pictures) where n <= info.pictures {
                if cancel.isCancelled { break }
                DispatchQueue.main.async { self.status = "Reading photo \(n) of \(info.pictures)"; self.progress = Double(n-1)/Double(max(1,info.pictures)) }
                let header = try camera.picture(n)
                let data = try camera.image(header)
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                let temporary = directory.appendingPathComponent(UUID().uuidString + ".qtk")
                try data.write(to:temporary); defer { try? FileManager.default.removeItem(at:temporary) }
                let photo = try PhotoFiles.decode(temporary,number:n,into:directory)
                for name in Set([photo.original,photo.preview]) {
                    try PhotoFiles.copyVerified(from:directory.appendingPathComponent(name),to:self.libraryURL.appendingPathComponent(name))
                }
                if !imported.contains(where:{$0.id == photo.id}) { imported.append(photo) }
                try JSONEncoder().encode(imported).write(to:self.libraryURL.appendingPathComponent("library.json"),options:.atomic)
                let snapshot = imported
                DispatchQueue.main.async { self.cameraPhotos.append(photo); self.library = snapshot }
            }
            let after = try camera.information(); try camera.ping()
            guard after.pictures == info.pictures else { throw EntregaError("Camera count changed unexpectedly. Further reads stopped; no deletion command was sent.") }
            DispatchQueue.main.async { self.cameraPhotosLoaded = !cancel.isCancelled; self.info = after; self.append("Preservation check: \(after.pictures) photos before and after; originals retained") }
        }
    }
    func copyPhotos(_ photos:[PhotoRecord]) {
        let cache = cacheURL, destination = libraryURL; var saved = library
        start("Copying \(photos.count) photos into your library") {
            try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
            for photo in photos where !saved.contains(where:{$0.id == photo.id}) {
                for name in Set([photo.original,photo.preview]) {
                    let target = destination.appendingPathComponent(name)
                    try PhotoFiles.copyVerified(from:cache.appendingPathComponent(name),to:target)
                }
                saved.append(photo)
                try JSONEncoder().encode(saved).write(to:destination.appendingPathComponent("library.json"),options:.atomic)
            }
            let snapshot = saved; DispatchQueue.main.async { self.library = snapshot }
        }
    }
    func importFiles(_ files:[URL]) {
        let destination = libraryURL; var saved = library
        start("Opening QuickTake originals") {
            for (index,file) in files.enumerated() {
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                let photo = try PhotoFiles.decode(file,number:index+1,into:destination)
                if !saved.contains(where:{$0.id == photo.id}) { saved.append(photo) }
                try JSONEncoder().encode(saved).write(to:destination.appendingPathComponent("library.json"),options:.atomic)
                let snapshot = saved; DispatchQueue.main.async { self.library = snapshot; self.progress = Double(index+1)/Double(max(1,files.count)) }
            }
        }
    }
    func change(_ change:QuickTakeCamera.Change) {
        guard !busy else { lastError = "The camera is busy. Wait for the current operation to finish, then try again."; return }
        if case .capture = change { capturing = true }
        if case .deleteAll = change { lastError = "Camera deletion is disabled. Your originals are protected."; return }
        session(capturing ? "Taking picture…" : "Updating camera") { camera,info,_ in
            if case .capture = change, info.remaining == 0 { throw EntregaError("Camera is full.") }
            let updated = try camera.change(change)
            DispatchQueue.main.async { self.info = updated }
            if case .capture = change {
                DispatchQueue.main.async { self.cameraPhotosLoaded = false; self.status = "Loading captured photo…" }
                guard updated.pictures > info.pictures else { throw EntregaError("The camera did not report a new photo.") }
                let header = try camera.picture(updated.pictures)
                let data = try camera.image(header)
                try FileManager.default.createDirectory(at:self.cacheURL,withIntermediateDirectories:true)
                let temporary = self.cacheURL.appendingPathComponent(UUID().uuidString + ".qtk")
                try data.write(to:temporary)
                defer { try? FileManager.default.removeItem(at:temporary) }
                let photo = try PhotoFiles.decode(temporary,number:updated.pictures,into:self.cacheURL)
                DispatchQueue.main.async { self.latestCapture = photo }
            }
        }
        if !busy { capturing = false }
    }
    private func retainTransferredPhotos(_ photos:[PhotoRecord], fromCamera:Bool) throws -> [PhotoRecord] {
        var saved = library
        if fromCamera {
            try FileManager.default.createDirectory(at:libraryURL,withIntermediateDirectories:true)
            for photo in photos {
                for name in Set([photo.original,photo.preview]) {
                    try PhotoFiles.copyVerified(from:cacheURL.appendingPathComponent(name),to:libraryURL.appendingPathComponent(name))
                }
                if !saved.contains(where:{$0.id == photo.id}) { saved.append(photo) }
            }
            try JSONEncoder().encode(saved).write(to:libraryURL.appendingPathComponent("library.json"),options:.atomic)
        }
        return saved
    }
    private func isCompleteCameraTransfer(_ photos:[PhotoRecord]) -> Bool {
        cameraPhotosLoaded && info != nil && !photos.isEmpty && photos.count == info?.pictures && Set(photos.map(\.id)) == Set(cameraPhotos.map(\.id))
    }
    func export(_ photos:[PhotoRecord], fromCamera:Bool, to folder:URL, originals:Bool) {
        guard !busy, !photos.isEmpty, !fromCamera || isCompleteCameraTransfer(photos) else { return }
        let offerDeletion = supportsCameraControls && isCompleteCameraTransfer(cameraPhotos) && Set(cameraPhotos.map(\.id)).isSubset(of:Set(photos.map(\.id)))
        let source = fromCamera ? cacheURL : libraryURL
        let targetRoot = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let temporaryRoot = libraryURL.resolvingSymlinksInPath().standardizedFileURL.path
        guard targetRoot != temporaryRoot && !targetRoot.hasPrefix(temporaryRoot + "/") else { lastError = "Choose an export folder outside the temporary transfer tray."; return }
        let scoped = folder.startAccessingSecurityScopedResource()
        if let bookmark = try? folder.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil) {
            exportBookmarks[folder.path] = bookmark
            try? FileManager.default.createDirectory(at:libraryURL,withIntermediateDirectories:true)
            try? JSONEncoder().encode(exportBookmarks).write(to:libraryURL.appendingPathComponent("export-folders.json"),options:.atomic)
        }
        start("Exporting photos…") {
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            var receipts = self.completedExports
            for (index,photo) in photos.enumerated() {
                let filename = photo.title + "-" + photo.id.prefix(8) + (originals ? photo.originalExtension : ".jpg")
                let target = folder.appendingPathComponent(filename)
                guard !FileManager.default.fileExists(atPath:target.path) else { throw EntregaError("\(filename) already exists. Choose another folder to preserve it.") }
                try PhotoFiles.copyVerified(from:source.appendingPathComponent(originals ? photo.original : photo.preview),to:target)
                receipts[photo.id] = target.path
                DispatchQueue.main.async { self.progress = Double(index+1)/Double(photos.count) }
            }
            let imported = try self.retainTransferredPhotos(photos,fromCamera:fromCamera)
            try JSONEncoder().encode(receipts).write(to:self.libraryURL.appendingPathComponent("exports.json"),options:.atomic)
            let saved = receipts
            DispatchQueue.main.async { self.library = imported; self.completedExports = saved; self.cleanupOffered = true; self.cameraDeletionOffered = offerDeletion; self.exportSuccess = "Saved \(photos.count) photos to \(folder.lastPathComponent)." }
        }
    }
}
final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock(); private var value = false
    var isCancelled:Bool { lock.lock(); defer{lock.unlock()}; return value }
    func cancel(){lock.lock();value = true;lock.unlock()}
}

extension PhotoLibraryModel {
    var photosAvailable:Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Photos") != nil }
    func sendToPhotos(_ photos:[PhotoRecord],fromCamera:Bool = false) {
        guard !busy, !photos.isEmpty, !fromCamera || isCompleteCameraTransfer(photos) else { return }
        let offerDeletion = supportsCameraControls && isCompleteCameraTransfer(cameraPhotos) && Set(cameraPhotos.map(\.id)).isSubset(of:Set(photos.map(\.id)))
        let source = fromCamera ? cacheURL : libraryURL
        busy = true; exportSuccess = nil; cameraDeletionOffered = false; lastError = nil; progress = 0; status = "Waiting for Photos permission…"
        PHPhotoLibrary.requestAuthorization(for:.addOnly) { permission in
            DispatchQueue.main.async {
                guard permission == .authorized || permission == .limited else { self.busy = false; self.lastError = "Photos access was not granted. Temporary copies are unchanged."; return }
                let urls = photos.map { source.appendingPathComponent($0.preview) }
                guard urls.allSatisfy({FileManager.default.fileExists(atPath:$0.path)}) else { self.busy = false; self.lastError = "A JPEG copy is missing; nothing was sent to Photos."; return }
                self.status = "Importing into your system Photos library…"
                PHPhotoLibrary.shared().performChanges({
                    for url in urls { PHAssetCreationRequest.forAsset().addResource(with:.photo,fileURL:url,options:nil) }
                }) { success,error in
                    DispatchQueue.main.async {
                        self.busy = false
                        guard success else { self.lastError = error?.localizedDescription ?? "Photos did not confirm the import. Copies retained."; return }
                        var receipts = self.completedExports
                        for photo in photos { receipts[photo.id] = "photos-confirmed:" + Date().ISO8601Format() }
                        do {
                            let imported = try self.retainTransferredPhotos(photos,fromCamera:fromCamera)
                            try JSONEncoder().encode(receipts).write(to:self.libraryURL.appendingPathComponent("exports.json"),options:.atomic)
                            self.library = imported; self.cameraDeletionOffered = offerDeletion
                            self.completedExports = receipts; self.cleanupOffered = true; self.status = "Photos confirmed \(photos.count) imported images"; self.exportSuccess = "Added \(photos.count) photos to Photos."
                        } catch { self.lastError = "Photos imported the images, but the receipt could not be saved. Local copies are retained." }
                    }
                }
            }
        }
    }
    // User-directed transfer cleanup; independent of camera deletion and export receipts.
    func deleteLocalPhotos(_ photos:[PhotoRecord]) {
        guard !busy else { return }
        let ids = Set(photos.map(\.id))
        let targets = library.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        let directory = libraryURL
        var remaining = library
        start("Deleting transferred photos") {
            for photo in targets {
                for name in Set([photo.original,photo.preview]) {
                    let file = directory.appendingPathComponent(name).standardizedFileURL
                    guard file.deletingLastPathComponent().resolvingSymlinksInPath() == directory.resolvingSymlinksInPath() else {
                        throw EntregaError("Invalid transfer file path")
                    }
                    if FileManager.default.fileExists(atPath:file.path) {
                        try FileManager.default.trashItem(at:file,resultingItemURL:nil)
                    }
                }
                remaining.removeAll { $0.id == photo.id }
                try JSONEncoder().encode(remaining).write(to:directory.appendingPathComponent("library.json"),options:.atomic)
                let snapshot = remaining
                DispatchQueue.main.async { self.library = snapshot }
            }
        }
    }
    func clearFinishedTransfers(_ photos:[PhotoRecord]) {
        guard !photos.isEmpty else { return }
        let receipts = completedExports, directory = libraryURL, cache = cacheURL
        let remaining = library.filter { record in !photos.contains(where:{$0.id == record.id}) }
        start("Clearing completed temporary transfers") {
            let scopes = self.openExportFolders(); defer { scopes.forEach { $0.stopAccessingSecurityScopedResource() } }
            // Check every destination before moving any temporary original.
            for photo in photos {
                guard let receipt = receipts[photo.id] else { throw EntregaError("\(photo.title) has no confirmed export. Copy retained.") }
                if !receipt.hasPrefix("photos-confirmed:") {
                    let destination = URL(fileURLWithPath:receipt)
                    let local = directory.appendingPathComponent(destination.pathExtension.lowercased() == "qtk" ? photo.original : photo.preview)
                    guard try Data(contentsOf:destination) == Data(contentsOf:local) else { throw EntregaError("An exported copy changed or disappeared. Temporary copies retained.") }
                }
            }
            for photo in photos {
                for root in [directory,cache] { for name in Set([photo.original,photo.preview]) {
                    let file = root.appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.trashItem(at:file,resultingItemURL:nil) }
                } }
            }
            try JSONEncoder().encode(remaining).write(to:directory.appendingPathComponent("library.json"),options:.atomic)
            DispatchQueue.main.async { self.library = remaining; self.cameraPhotos.removeAll{record in photos.contains(where:{$0.id == record.id})}; self.cleanupOffered = false }
        }
    }
    private func openExportFolders() -> [URL] {
        exportBookmarks.values.compactMap { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData:data,options:.withSecurityScope,relativeTo:nil,bookmarkDataIsStale:&stale), url.startAccessingSecurityScopedResource() else { return nil }
            return url
        }
    }
    // Separate explicit destructive action: no export prerequisite.
    func eraseCameraWithoutExportAfterConfirmation() {
        guard !busy, supportsCameraControls, let expected = info, expected.pictures > 0 else { return }
        session("Deleting camera photos…") { camera,current,cancel in
            guard current.model == expected.model, current.name == expected.name, current.pictures == expected.pictures else {
                throw EntregaError("The camera changed. Review it and confirm deletion again.")
            }
            guard !cancel.isCancelled else { return }
            let after = try camera.change(.deleteAll)
            guard after.pictures == 0 else { throw EntregaError("The camera did not confirm deletion. Do not retry automatically.") }
            DispatchQueue.main.async {
                self.info = after; self.cameraPhotos = []; self.cameraPhotosLoaded = false
                self.latestCapture = nil; self.cameraDeletionOffered = false
            }
        }
    }
    // Called only by the user's explicit post-transfer destructive confirmation.
    func eraseCameraAfterConfirmedTransfer() {
        guard !busy, isCompleteCameraTransfer(cameraPhotos) else { return }
        let transferred = cameraPhotos, receipts = completedExports, source = libraryURL
        guard transferred.allSatisfy({receipts[$0.id] != nil}) else { lastError = "Transfer every photo before deleting from the camera."; return }
        session("Checking transferred photos before deletion") { camera,info,cancel in
            let scopes = self.openExportFolders(); defer { scopes.forEach { $0.stopAccessingSecurityScopedResource() } }
            guard info.pictures == transferred.count else { throw EntregaError("The camera photos changed. Load and transfer them again before deleting.") }
            var verified = Set<String>()
            for n in 1...info.pictures {
                guard !cancel.isCancelled else { throw EntregaError("Cancelled. Camera photos were kept.") }
                let raw = try camera.image(camera.picture(n))
                let hash = SHA256.hash(data:raw).map{String(format:"%02x",$0)}.joined()
                guard let record = transferred.first(where:{$0.id == hash}),
                      try Data(contentsOf:source.appendingPathComponent(record.original)) == raw,
                      let receipt = receipts[hash] else { throw EntregaError("A camera photo does not match its transferred copy. Nothing was deleted.") }
                if !receipt.hasPrefix("photos-confirmed:") {
                    let destination = URL(fileURLWithPath:receipt)
                    let local = source.appendingPathComponent(destination.pathExtension.lowercased() == "qtk" ? record.original : record.preview)
                    guard try Data(contentsOf:destination) == Data(contentsOf:local) else { throw EntregaError("A downloaded photo is missing or changed. Nothing was deleted.") }
                }
                verified.insert(hash)
            }
            guard !cancel.isCancelled, verified == Set(transferred.map(\.id)), try camera.information().pictures == info.pictures else { throw EntregaError("Verification did not finish. Camera photos were kept.") }
            let after = try camera.change(.deleteAll)
            guard after.pictures == 0 else { throw EntregaError("Camera did not confirm deletion. Do not retry automatically.") }
            DispatchQueue.main.async { self.info = after; self.cameraPhotos = []; self.cameraPhotosLoaded = false; self.cameraDeletionOffered = false }
        }
    }
    func eraseCameraAfterVerifiedBackup(to directory:URL) {
        let stored = library, source = libraryURL
        let backupPath = directory.resolvingSymlinksInPath().standardizedFileURL.path
        let trayPath = source.resolvingSymlinksInPath().standardizedFileURL.path
        guard backupPath != trayPath && !backupPath.hasPrefix(trayPath + "/") else { lastError = "Choose a backup folder outside the temporary transfer tray."; return }
        session("Verifying every camera photo before Erase All") { camera,info,cancel in
            guard info.pictures > 0 else { throw EntregaError("Camera is already empty") }
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            var audit: [[String:Any]] = []
            for n in 1...info.pictures {
                guard !cancel.isCancelled else { throw EntregaError("Verification cancelled. No erase command was sent.") }
                let raw = try camera.image(camera.picture(n))
                let hash = SHA256.hash(data:raw).map{String(format:"%02x",$0)}.joined()
                guard let record = stored.first(where:{$0.id == hash}), try Data(contentsOf:source.appendingPathComponent(record.original)) == raw else { throw EntregaError("Photo \(n) does not match an imported original. Erase blocked.") }
                try PhotoFiles.copyVerified(from:source.appendingPathComponent(record.original),to:directory.appendingPathComponent(record.original))
                try PhotoFiles.copyVerified(from:source.appendingPathComponent(record.preview),to:directory.appendingPathComponent(record.preview))
                audit.append(["cameraNumber":n,"sha256":hash,"bytes":raw.count])
                DispatchQueue.main.async { self.progress = Double(n)/Double(info.pictures); self.status = "Verified backup \(n) of \(info.pictures)" }
            }
            try JSONSerialization.data(withJSONObject:audit,options:.prettyPrinted).write(to:directory.appendingPathComponent("verified-camera-backup.json"),options:.atomic)
            guard !cancel.isCancelled else { throw EntregaError("Cancelled. No erase command sent.") }
            let before = try camera.information()
            guard before.pictures == info.pictures else { throw EntregaError("Camera inventory changed. Erase blocked.") }
            let after = try camera.change(.deleteAll)
            guard after.pictures == 0 else { throw EntregaError("Camera did not confirm an empty inventory. Do not retry automatically.") }
            try "Camera confirmed zero photos after Erase All. Backup retained.\n".write(to:directory.appendingPathComponent("erase-result.txt"),atomically:true,encoding:.utf8)
            DispatchQueue.main.async { self.info = after; self.cameraPhotos = []; self.append("Erase All confirmed: 0 photos. Verified external backup: \(directory.path)") }
        }
    }
}
