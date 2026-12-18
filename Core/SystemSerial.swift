import Foundation
import EntregaDriver
import CSerial

public struct SystemSerialPort: Identifiable, Hashable, Sendable {
    public let path: String
    public init(path:String) { self.path = path }
    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent.replacingOccurrences(of: "cu.", with: "") }
    public static func discover() -> [SystemSerialPort] {
        ((try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? [])
            .filter { $0.hasPrefix("cu.") }.sorted().map { SystemSerialPort(path: "/dev/" + $0) }
    }
}
public final class SystemSerialTransport: SerialTransport {
    public enum WakeLine: Sendable { case dtr, rts }
    private var fd: Int32
    private let wakeLine: WakeLine
    public init(port: SystemSerialPort, wakeLine: WakeLine = .dtr) throws {
        self.wakeLine = wakeLine
        fd = qt_serial_open(port.path)
        if fd < 0 { throw EntregaError("Cannot open \(port.name): \(String(cString: strerror(-fd)))") }
    }
    deinit { close() }
    public func close() { if fd >= 0 { qt_serial_close(fd); fd = -1 } }
    private func check(_ result: Int32) throws { if result < 0 { throw EntregaError("Serial port: " + String(cString: strerror(-result))) } }
    public func configure(baud: Int, evenParity: Bool) throws { try check(qt_serial_configure(fd, Int32(baud), evenParity ? 1 : 0)) }
    public func prepare() throws { try check(qt_serial_lines(fd, 1, 1)) }
    public func wake() throws { try check(qt_serial_lines(fd, wakeLine == .rts ? 1 : 0, wakeLine == .rts ? 0 : 1)) }
    public func write(_ bytes: [UInt8]) throws -> Int { let n = qt_serial_write(fd, bytes, Int32(bytes.count)); try check(n); return Int(n) }
    public func read(maximum: Int, timeout: UInt32) throws -> [UInt8] {
        guard maximum > 0 && maximum <= 0x100000 else { throw EntregaError("Invalid serial read length") }
        var bytes = [UInt8](repeating: 0, count: maximum)
        let n = qt_serial_read(fd, &bytes, Int32(maximum), Int32(min(timeout, 30000)))
        try check(n); return Array(bytes.prefix(Int(n)))
    }
}
