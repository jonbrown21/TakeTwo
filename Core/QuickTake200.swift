import Foundation
import EntregaDriver

// Independently implemented Fuji serial framing. Research references are in
// Documentation/QUICKTAKE_200.md; no third-party implementation is bundled.
final class QuickTake200 {
    private let transport: SerialTransport
    private let log: (String) -> Void
    private var buffer: [UInt8] = []
    private var offset = 0
    private var baud = 9600
    private(set) var connected = false
    init(transport: SerialTransport, log: @escaping (String) -> Void) {
        self.transport = transport; self.log = log
    }
    static func packet(command: UInt8, write: Bool = false, payload: [UInt8] = []) -> [UInt8] {
        let body: [UInt8] = [write ? 1 : 0, command, UInt8(payload.count & 255), UInt8(payload.count >> 8)] + payload
        var result: [UInt8] = [0x10, 2]
        for byte in body { result.append(byte); if byte == 0x10 { result.append(byte) } }
        return result + [0x10, 3, body.reduce(3, ^)]
    }
    private func send(_ bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            let n = try transport.write(Array(bytes[sent...]))
            guard n > 0, n <= bytes.count - sent else { throw EntregaError("Serial write stalled") }
            sent += n
        }
    }
    private func byte(until deadline: TimeInterval) throws -> UInt8 {
        while offset == buffer.count {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw EntregaError("Camera stopped responding during transfer") }
            buffer = try transport.read(maximum:4096, timeout:UInt32(max(1,min(remaining * 1000,1000))))
            offset = 0
        }
        let value = buffer[offset]; offset += 1; return value
    }
    func ping() throws {
        do {
            try send([5])
            guard try byte(until:ProcessInfo.processInfo.systemUptime + 3) == 6 else { throw EntregaError("Camera did not acknowledge connection") }
        } catch { connected = false; throw error }
    }
    private func response(limit: Int) throws -> [UInt8] {
        var result: [UInt8] = [], retries = 0
        let totalDeadline = ProcessInfo.processInfo.systemUptime + 300
        while true {
            let deadline = min(totalDeadline,ProcessInfo.processInfo.systemUptime + 10)
            guard try byte(until:deadline) == 0x10, try byte(until:deadline) == 2 else { throw EntregaError("Invalid camera packet header") }
            var body: [UInt8] = []
            var end: UInt8 = 0
            while end == 0 {
                let value = try byte(until:deadline)
                if value == 0x10 {
                    let escaped = try byte(until:deadline)
                    if escaped == 0x10 { body.append(escaped) }
                    else if escaped == 3 || escaped == 0x17 { end = escaped }
                    else { throw EntregaError("Invalid camera packet escape") }
                } else { body.append(value) }
                guard body.count <= 65539 else { throw EntregaError("Camera packet exceeds maximum length") }
            }
            let checksum = try byte(until:deadline)
            guard body.count >= 4 else { throw EntregaError("Incomplete camera response header") }
            let length = Int(body[2]) | Int(body[3]) << 8
            if checksum != body.reduce(end, ^) || length != body.count - 4 {
                guard retries < 2 else { throw EntregaError("Camera packet failed verification") }
                retries += 1; try send([0x15]); continue
            }
            guard result.count + length <= limit else { throw EntregaError("Camera response exceeds expected length") }
            result.append(contentsOf:body.dropFirst(4))
            try send([6]); retries = 0
            if end == 3 { return result }
        }
    }
    func command(_ command: UInt8, write: Bool = false, payload: [UInt8] = [], limit: Int = 4096) throws -> [UInt8] {
        do {
            try send(Self.packet(command:command,write:write,payload:payload))
            guard try byte(until:ProcessInfo.processInfo.systemUptime + 3) == 6 else { throw EntregaError("Camera rejected the request") }
            return try response(limit:limit)
        } catch { connected = false; throw error }
    }
    func connect(baud requested: Int) throws -> CameraInfo {
        // A failed previous transfer can leave the camera at the selected speed.
        // Probe only the initial and requested rates; never reset the adapter.
        var found = false
        for rate in (requested == 9600 ? [9600] : [9600,requested]) {
            try transport.configure(baud:rate,evenParity:true)
            buffer = []; offset = 0
            for _ in 0..<8 { if try transport.read(maximum:4096,timeout:20).isEmpty { break } }
            do { try ping(); baud = rate; found = true; break } catch { continue }
        }
        guard found else { throw EntregaError("Camera did not respond. Check its power, playback mode, and cable.") }
        connected = true
        let version = try command(9)
        let text = String(bytes:version,encoding:.ascii) ?? ""
        guard text.lowercased().contains("quicktake 200") || text.lowercased().contains("qt-200") else {
            connected = false; throw EntregaError("This serial camera is not a QuickTake 200")
        }
        if requested != baud {
            let rates = [19200:UInt8(4),38400:6,57600:7,115200:8]
            guard let value = rates[requested] else { throw EntregaError("Unsupported camera transfer speed") }
            guard try command(7,write:true,payload:[value],limit:1) == [0] else { throw EntregaError("Camera rejected transfer speed") }
            try send([4])
            try transport.configure(baud:requested,evenParity:true); baud = requested
            try ping()
        }
        log("Connected to QuickTake 200 at \(baud) baud")
        return try information()
    }
    func disconnect() {
        defer { connected = false }
        guard connected else { return }
        if baud != 9600 {
            do {
                guard try command(7,write:true,payload:[0],limit:1) == [0] else { return }
                try send([4]); try transport.configure(baud:9600,evenParity:true); baud = 9600
            } catch { log("Could not restore camera connection speed: \(error.localizedDescription)") }
        } else { try? send([4]) }
    }
    func information() throws -> CameraInfo {
        let bytes = try command(0x0b,limit:2)
        guard bytes.count == 2 else { throw EntregaError("Invalid camera photo count") }
        return CameraInfo(quickTake200Pictures:Int(bytes[0]) | Int(bytes[1]) << 8)
    }
    private func frame(_ number: Int) throws -> [UInt8] {
        guard (1...65535).contains(number) else { throw EntregaError("Invalid camera photo number") }
        return [UInt8(number & 255),UInt8(number >> 8)]
    }
    func picture(_ number: Int) throws -> PictureInfo {
        let bytes = try command(0x17,payload:frame(number),limit:4)
        guard bytes.count == 4 else { throw EntregaError("Invalid camera photo size") }
        let size = bytes.enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
        guard (4..<2_000_000).contains(size) else { throw EntregaError("Invalid camera photo size") }
        return PictureInfo(quickTake200Number:number,size:size)
    }
    func image(_ info: PictureInfo) throws -> Data {
        let bytes = try command(2,payload:frame(info.id),limit:info.size)
        guard bytes.count == info.size, bytes.starts(with:[0xff,0xd8]), bytes.suffix(2) == [0xff,0xd9] else {
            throw EntregaError("Incomplete JPEG from camera; photo was not imported")
        }
        return Data(bytes)
    }
}
