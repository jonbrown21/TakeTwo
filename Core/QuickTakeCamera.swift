import Foundation
import EntregaDriver

public struct CameraInfo: Codable, Sendable {
    public let model: String
    public let name: String
    public let pictures: Int
    public let remaining: Int
    public let batteryRaw: Int
    // a2tools qt1x0-serial.c decodes values above 100 at twice the level.
    public var batteryPercent: Int { min(100, max(0, batteryRaw > 100 ? batteryRaw / 2 : batteryRaw)) }
    public let flash: Int
    public let quality: Int
    public let dateRaw: [UInt8]
    public let raw: [UInt8]
    public var supportsCameraControls: Bool { model != "200" }
    public init(quickTake200Pictures: Int) {
        model = "200"; name = "QuickTake 200"; pictures = quickTake200Pictures
        remaining = -1; batteryRaw = -1; flash = -1; quality = -1; dateRaw = []; raw = []
    }
    public init(model: String, raw: [UInt8]) throws {
        guard raw.count == 128 else { throw EntregaError("Camera information is not 128 bytes") }
        self.model = model; self.raw = raw
        name = String(bytes: raw[47..<79], encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) ?? "Unknown"
        pictures = Int(raw[4]); remaining = Int(raw[6]); batteryRaw = Int(raw[2])
        flash = Int(raw[22]); quality = Int(raw[27]); dateRaw = Array(raw[16..<22])
    }
}
public struct PictureInfo: Identifiable, Codable, Sendable {
    public let id: Int
    public let size: Int
    public let width: Int
    public let height: Int
    public let raw: [UInt8]
    public init(quickTake200Number: Int, size: Int) {
        id = quickTake200Number; self.size = size; width = 640; height = 480; raw = []
    }
    public init(number: Int, raw: [UInt8]) throws {
        guard raw.count == 64 else { throw EntregaError("Picture header is not 64 bytes") }
        id = number; self.raw = raw
        size = Int(raw[5]) << 16 | Int(raw[6]) << 8 | Int(raw[7])
        width = Int(raw[8]) << 8 | Int(raw[9]); height = Int(raw[10]) << 8 | Int(raw[11])
    }
}
public final class QuickTakeCamera {
    public let transport: SerialTransport
    private let log: (String) -> Void
    private let sleep: (Double) -> Void
    private var fuji: QuickTake200?
    public func disconnect() { fuji?.disconnect(); fuji = nil; connected = false }
    public private(set) var model = "150"
    private var legacyConnected = false
    public private(set) var connected: Bool {
        get { fuji?.connected ?? legacyConnected }
        set { legacyConnected = newValue }
    }
    private let preferredModel: String?
    public static let pingBytes: [UInt8] = [0x16, 0, 0, 0, 0, 0, 0]
    public init(transport: SerialTransport, preferredModel: String? = nil, log: @escaping (String) -> Void = { _ in }, sleep: @escaping (Double) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.transport = transport; self.preferredModel = preferredModel; self.log = log; self.sleep = sleep
    }
    private func hex(_ bytes: [UInt8]) -> String { bytes.prefix(32).map { String(format: "%02x", $0) }.joined(separator: " ") + (bytes.count > 32 ? " … (\(bytes.count) bytes)" : "") }
    public func send(_ bytes: [UInt8]) throws {
        var offset = 0
        while offset < bytes.count {
            let count = try transport.write(Array(bytes[offset...]))
            guard count > 0 && count <= bytes.count - offset else { throw EntregaError("Short/stalled serial write") }
            offset += count
        }
        log("TX " + hex(bytes))
    }
    public func receive(_ count: Int, timeout: Double = 3) throws -> [UInt8] {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var result: [UInt8] = []
        while result.count < count {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { connected = false; throw EntregaError("Camera did not respond: received \(result.count)/\(count) bytes. Check that it is awake, has power, and is connected.") }
            let block = try transport.read(maximum: count - result.count, timeout: UInt32(max(1, min(left * 1000, 1000))))
            guard block.count <= count - result.count else { throw EntregaError("Transport returned excess bytes") }
            result += block
        }
        log("RX " + hex(result)); return result
    }
    private func ack(timeout: Double = 3) throws {
        let result = try receive(1, timeout: timeout)
        guard result == [0] else { throw EntregaError("Camera rejected command: " + hex(result)) }
    }
    public func connect(baud: Int = 9600) throws -> CameraInfo {
        guard [9600, 19200, 38400, 57600].contains(baud) else { throw EntregaError("Unsupported camera baud rate") }
        connected = false
        if preferredModel == "200" { try transport.prepare(); return try connect200(baud:baud) }
        try transport.prepare(); try transport.configure(baud: 9600, evenParity: false); try transport.wake()
        let hello: [UInt8]
        do { hello = try receive(7, timeout: 10) }
        catch {
            return try connect200(baud:baud)
        }
        guard hello[0...1] == [0xa5, 0x5a] else { throw EntregaError("Unexpected camera greeting") }
        model = hello[3] == 0xc8 ? "150" : "100"
        var opening: [UInt8] = [0x5a,0xa5,0x55,0x05,0,0,UInt8(baud >> 8),UInt8(baud & 255),0,0x80,2,0]
        opening.append(UInt8(opening.reduce(0) { $0 + Int($1) } & 255))
        try send(opening); _ = try receive(10)
        try transport.configure(baud: 9600, evenParity: true); sleep(1)
        try ping()
        try send([0x16,0x2a,0,3,0,0,0,0,0,5,0,3,3,UInt8(baud / 1200),4,0]); try ack(); try send([6]); sleep(0.1)
        try transport.configure(baud: baud, evenParity: true); _ = try receive(1024); try send([6]); try ack(); sleep(0.1)
        connected = true
        return try information()
    }
    private func connect200(baud: Int) throws -> CameraInfo {
        let camera = QuickTake200(transport:transport,log:log)
        do {
            let info = try camera.connect(baud:baud)
            fuji = camera; model = "200"; connected = true; return info
        } catch { camera.disconnect(); throw error }
    }
    public func ping() throws {
        if let fuji { do { try fuji.ping() } catch { connected = false; throw error }; return }
        try send(Self.pingBytes); try ack()
    }
    public static func queryBytes(kind: UInt8, number: Int, size: Int) throws -> [UInt8] {
        guard [UInt8(0), 0x10, 0x21, 0x30].contains(kind), (0...255).contains(number), (1...0xffffff).contains(size),
              kind == 0x30 ? (number == 0 && size == 128) : number > 0 else { throw EntregaError("Invalid query parameters") }
        if (kind == 0 && size != 2400) || (kind == 0x21 && size != 64) { throw EntregaError("Invalid fixed query length") }
        return [0x16,0x28,0,kind,0,0,UInt8(number),UInt8((size >> 16) & 255),UInt8((size >> 8) & 255),UInt8(size & 255),0]
    }
    public func query(kind: UInt8, number: Int, size: Int) throws -> [UInt8] {
        guard connected else { throw EntregaError("Connect the camera first") }
        guard fuji == nil else { throw EntregaError("This query belongs to QuickTake 100/150") }
        let bytes = try Self.queryBytes(kind: kind, number: number, size: size)
        try ping(); try send(bytes); try ack(); try send([6])
        var result: [UInt8] = []
        while result.count < size {
            let count = min(512, size - result.count)
            result += try receive(count)
            if count == 512 { try send([6]) }
            if size > 2400 { log("Download \(result.count)/\(size) bytes") }
        }
        return result
    }
    public func information() throws -> CameraInfo { if let fuji { return try fuji.information() }; return try CameraInfo(model: model, raw: query(kind: 0x30, number: 0, size: 128)) }
    public func picture(_ number: Int) throws -> PictureInfo { if let fuji { return try fuji.picture(number) }; return try PictureInfo(number: number, raw: query(kind: 0x21, number: number, size: 64)) }
    public func thumbnail(_ number: Int) throws -> Data {
        if let fuji { return try fuji.image(fuji.picture(number)) }
        return Data(try query(kind: 0, number: number, size: 2400))
    }
    public func image(_ info: PictureInfo) throws -> Data {
        if let fuji { return try fuji.image(info) }
        let payload = try query(kind: 0x10, number: info.id, size: info.size)
        var header = [UInt8](repeating: 0, count: 736)
        header.replaceSubrange(0..<4, with: Array((model == "150" ? "qktn" : "qktk").utf8))
        header[7] = model == "100" && info.raw[24] == 0x10 ? 8 : 4
        header.replaceSubrange(9..<12, with: info.raw[5..<8]); header[13] = info.raw[19]
        header.replaceSubrange(14..<74, with: info.raw[4..<64])
        header.replaceSubrange(544..<546, with: info.raw[10..<12]); header.replaceSubrange(546..<548, with: info.raw[8..<10])
        return Data(header + payload)
    }
    public enum Change {
        case flash(UInt8), quality(UInt8), name(String), clock(Date), capture, deleteAll
    }
    public static func changeBytes(_ change: Change) throws -> [UInt8] {
        switch change {
        case .flash(let value):
            guard value <= 2 else { throw EntregaError("Invalid flash mode") }
            return [0x16,0x2a,0,7,0,0,0,0,0,3,0,7,1,value]
        case .quality(let value):
            guard value == 0x10 || value == 0x20 else { throw EntregaError("Invalid quality mode") }
            return [0x16,0x2a,0,6,0,0,0,0,0,4,0,6,2,value,0]
        case .name(let name):
            guard !name.isEmpty, name.utf8.count <= 31, name.utf8.allSatisfy({ (32...126).contains($0) }) else { throw EntregaError("Name must be 1–31 printable ASCII characters") }
            return [0x16,0x2a,0,2,0,0,0,0,0,0x22,0,2,0x20] + Array(name.utf8) + Array(repeating: 0x20, count: 32 - name.utf8.count)
        case .clock(let date):
            let c = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date)
            return [0x16,0x2a,0,1,0,0,0,0,0,8,0,1,6] + [c.month!, c.day!, c.year! % 100, c.hour!, c.minute!, c.second!].map(UInt8.init)
        case .capture: return [0x16,0x1b,0,0,0,0,0]
        case .deleteAll: return [0x16,0x29,0,0,0,0,0,0,0,0,0]
        }
    }
    public func change(_ change: Change) throws -> CameraInfo {
        guard connected else { throw EntregaError("Connect the camera first") }
        guard fuji == nil else { throw EntregaError("Use the controls on the QuickTake 200 for this action.") }
        let bytes = try Self.changeBytes(change)
        try ping(); try send(bytes); try ack(timeout: 15)
        sleep(0.2)
        var updated = try information()
        if case .name(let requested) = change {
            let expected = requested.trimmingCharacters(in:.whitespacesAndNewlines)
            // Re-read delayed camera state; never resend the mutation automatically.
            for _ in 0..<2 where updated.name != expected {
                sleep(0.3)
                updated = try information()
            }
            guard updated.name == expected else {
                throw EntregaError("The camera did not confirm its new name. It still reports “\(updated.name)”.")
            }
        }
        return updated
    }
}
