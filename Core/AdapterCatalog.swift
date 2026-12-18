import Foundation
import IOKit

public struct AdapterProfile: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let vendors: [Int]
    public let driverTokens: [String]
    public let driverURL: String?
    public static var macSerialAdapters: [AdapterProfile] { all.filter { ["entrega","keyspan-mac","prolific","ftdi"].contains($0.id) } }
    public var osRange: String {
        switch id {
        case "entrega": return "macOS 27"
        case "keyspan-mac": return "OS X 10.2.8–10.8"
        case "prolific": return "OS X 10.11–macOS 27"
        case "ftdi": return "OS X 10.3–macOS 27"
        default: return "Check adapter compatibility"
        }
    }
    public func supports(_ os: OperatingSystemVersion) -> Bool {
        let version = (os.majorVersion, os.minorVersion, os.patchVersion)
        switch id {
        case "entrega": return os.majorVersion == 27
        case "keyspan-mac": return version >= (10,2,8) && version < (10,9,0)
        case "prolific": return version >= (10,11,0) && os.majorVersion <= 27
        case "ftdi": return version >= (10,3,0) && os.majorVersion <= 27
        default: return false
        }
    }
    public func matches(_ device:AdapterObservation) -> Bool {
        guard vendors.contains(device.vendor) else { return false }
        switch id {
        case "entrega": return [0x8083,0x0083].contains(device.product)
        case "keyspan-mac": return [0x0101,0x0102,0x0114,0x0113,0x010f,0x0110,0x0115,0x0135].contains(device.product)
        case "belkin-mac": return (device.vendor == 0x050d && device.product == 0x0103) || (device.vendor == 0x056c && device.product == 0x8007)
        default: return true
        }
    }
    public static let all: [AdapterProfile] = [
        .init(id:"entrega",name:"Entrega",subtitle:"U1-D8 / PortGear · Mini-DIN-8",vendors:[0x1645],driverTokens:[],driverURL:nil),
        .init(id:"keyspan-mac",name:"Keyspan Twin Serial",subtitle:"USA-28 family · Mini-DIN-8",vendors:[0x06cd],driverTokens:["keyspan","usa28"],driverURL:"https://www.eaton.com/us/en-us/skuPage.USA-28XG.html"),
        .init(id:"belkin-mac",name:"Belkin Mac Serial",subtitle:"F5U103 · Mini-DIN-8",vendors:[0x050d,0x056c],driverTokens:["belkin","ubsa"],driverURL:"https://sourceforge.net/projects/ubsa-osx/files/ubsa-kext/"),
        .init(id:"prolific",name:"StarTech / Prolific",subtitle:"PL2303 · USB to DB9",vendors:[0x067b],driverTokens:["prolific","pl2303"],driverURL:"https://www.startech.com/en-us/cards-adapters/icusb232v2#downloads"),
        .init(id:"ftdi",name:"FTDI",subtitle:"US232R / FT232 · USB to DB9",vendors:[0x0403],driverTokens:["ftdi"],driverURL:"https://ftdichip.com/drivers/vcp-drivers/"),
        .init(id:"keyspan",name:"Keyspan",subtitle:"USA-19HS · USB to DB9",vendors:[0x06cd],driverTokens:["keyspan","usa19"],driverURL:"https://www.eaton.com/us/en-us/skuPage.USA-19HS-C.html"),
        .init(id:"aten",name:"ATEN",subtitle:"UC232A · USB to DB9",vendors:[0x0557,0x067b],driverTokens:["aten","prolific","pl2303"],driverURL:"https://www.aten.com/global/en/products/usb-solutions/converters/uc232a/"),
        .init(id:"wch",name:"HL-340 / WCH",subtitle:"CH340 · USB to DB9",vendors:[0x1a86],driverTokens:["wch","ch34","chcom"],driverURL:"https://www.wch-ic.com/downloads/CH341SER_MAC_ZIP.html")
    ]
}

public struct AdapterObservation: Equatable, Sendable {
    public let vendor: Int
    public let product: Int
    public let name: String
    public let port: String?
    public init(vendor:Int,product:Int,name:String,port:String? = nil) { self.vendor=vendor;self.product=product;self.name=name;self.port=port }
}
public struct AdapterCheck: Equatable, Sendable {
    public enum State: String, Sendable { case ready, unplugged, needsDriver, driverInactive, needsStartup }
    public let state: State
    public let ports: [String]
    public static func evaluate(_ profile: AdapterProfile, devices:[AdapterObservation], installedDrivers:[String]) -> AdapterCheck {
        let matching = devices.filter { profile.matches($0) }
        let discoveredPorts = Array(Set(matching.compactMap(\.port))).sorted()
        if !discoveredPorts.isEmpty { return .init(state:.ready,ports:discoveredPorts) }
        if profile.id == "entrega" {
            let installed = installedDrivers.contains("org.quicktakelab.entrega.serial")
            guard installed else { return .init(state:.needsDriver,ports:[]) }
            return .init(state:matching.isEmpty ? .unplugged : .driverInactive,ports:[])
        }
        let ports = Array(Set(matching.compactMap(\.port))).sorted()
        if !ports.isEmpty { return .init(state:.ready,ports:ports) }

        let installed = installedDrivers.contains { id in profile.driverTokens.contains { id.lowercased().contains($0) } }
        return .init(state:installed ? (matching.isEmpty ? .unplugged : .driverInactive) : .needsDriver,ports:[])
    }
}
public enum AdapterDiscovery {
    private static func property(_ entry:io_registry_entry_t,_ key:String) -> Any? {
        IORegistryEntryCreateCFProperty(entry,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
    }
    public static func devices() -> [AdapterObservation] {
        var found: [AdapterObservation] = []
        for className in ["IOUSBHostDevice","IOSerialBSDClient"] {
            var iterator:io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching(className),&iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while case let service = IOIteratorNext(iterator), service != 0 {
                let port = property(service,"IOCalloutDevice") as? String
                var current = service
                while current != 0 {
                    if let vendor = property(current,"idVendor") as? NSNumber, let product = property(current,"idProduct") as? NSNumber {
                        let name = property(current,"USB Product Name") as? String ?? "USB serial adapter"
                        found.append(.init(vendor:vendor.intValue,product:product.intValue,name:name,port:port))
                        IOObjectRelease(current);break
                    }
                    var parent:io_registry_entry_t = 0
                    let result = IORegistryEntryGetParentEntry(current,kIOServicePlane,&parent)
                    IOObjectRelease(current)
                    current = result == KERN_SUCCESS ? parent : 0
                }
            }
        }
        return found
    }
    public static func installedDrivers() -> [String] {
        var identifiers = Set<String>()
        let fm = FileManager.default
        if fm.isExecutableFile(atPath:"/Library/Application Support/EntregaDriver/entrega-driver"),
           fm.fileExists(atPath:"/Library/Application Support/EntregaDriver/OriginalU1D8.json"),
           fm.fileExists(atPath:"/Library/LaunchDaemons/org.quicktakelab.entrega-startup.plist") {
            identifiers.insert("org.quicktakelab.entrega-startup")
        }
        let roots = ["/Library/Extensions","/System/Library/Extensions","/Library/SystemExtensions","/System/Library/DriverExtensions"]
        for root in roots {
            guard let walker = fm.enumerator(at:URL(fileURLWithPath:root),includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker {
                if url.lastPathComponent == "Info.plist", let data = try? Data(contentsOf:url), let plist = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],let id = plist["CFBundleIdentifier"] as? String { identifiers.insert(id) }
            }
        }
        return identifiers.sorted()
    }
}
