import Foundation
import EntregaDriver
import QuickTakeCore

do {
    var args = Array(CommandLine.arguments.dropFirst())
    var baud = 9600
    if args.first == "--baud" {
        guard args.count >= 3, let value = Int(args[1]), [9600, 19200, 38400, 57600].contains(value) else { throw EntregaError("Usage: QuickTakeCLI --baud 9600|19200|38400|57600 ACTION") }
        baud = value; args.removeFirst(2)
    }
    var serialPath: String?
    if args.first == "--serial" {
        guard args.count >= 3 else { throw EntregaError("Usage: QuickTakeCLI [--baud RATE] --serial /dev/cu.PORT ACTION") }
        serialPath = args[1]; args.removeFirst(2)
    }
    let action = args.first ?? "probe"
    let transport: SerialTransport
    var closeTransport: () -> Void = {}
    defer { closeTransport() }
    if let path = serialPath {
        guard ["connect", "headers", "thumbnail", "download"].contains(action) else { throw EntregaError("System serial requires a read-only camera action") }
        let entrega = AdapterDiscovery.devices().contains { $0.port == path && $0.vendor == 0x1645 && $0.product == 0x0083 }
        let serial = try SystemSerialTransport(port:SystemSerialPort(path:path), wakeLine:entrega ? .rts : .dtr)
        transport = serial
        closeTransport = { serial.close() }
        print("macOS serial driver: \(path)")
    } else {
        throw EntregaError("Choose a macOS serial port with --serial /dev/cu.PORT. Install the adapter driver separately.")
    }
    if action != "probe" && action != "initialize" {
        guard ["connect", "headers", "thumbnail", "download"].contains(action) else { throw EntregaError("Unknown read-only action") }
        let camera = QuickTakeCamera(transport: transport, log: { print($0) })
        let info = try camera.connect(baud: baud)
        print(String(data: try JSONEncoder().encode(info), encoding: .utf8)!)
        if action == "headers" {
            for number in 1...max(1, info.pictures) where number <= info.pictures {
                print(String(data: try JSONEncoder().encode(camera.picture(number)), encoding: .utf8)!)
            }
        }
        if action == "thumbnail" || action == "download" {
            guard args.count == 3, let number = Int(args[1]), info.pictures > 0, (1...info.pictures).contains(number) else { throw EntregaError("Usage: QuickTakeCLI thumbnail|download NUMBER OUTPUT; camera must contain that picture") }
            let output = URL(fileURLWithPath: args[2])
            guard !FileManager.default.fileExists(atPath: output.path) else { throw EntregaError("Output already exists") }
            let bytes = try action == "thumbnail" ? camera.thumbnail(number) : camera.image(camera.picture(number))
            try bytes.write(to: output, options: .atomic)
            print("Saved \(bytes.count) bytes to \(output.path)")
        }
        try camera.ping(); print("Native Swift live test complete")
    }
} catch {
    fputs("\(error.localizedDescription)\n", stderr); exit(1)
}
