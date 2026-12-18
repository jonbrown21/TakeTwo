import SwiftUI
import AppKit
import UniformTypeIdentifiers
import QuickTakeCore

struct PhotoLibraryView: View {
    @EnvironmentObject var model: PhotoLibraryModel
    @State private var section = "camera"
    @State private var setup = false
    @State private var chooseAdapter = false
    @State private var initialScanHandled = false
    @State private var selection = Set<String>()
    @State private var selectionAnchor: String?
    @State private var confirmDeleteLocal = false
    @FocusState private var gridFocused: Bool
    @State private var search = ""
    @State private var tileSize = 200.0
    @State private var inspector = true
    @State private var viewing: PhotoRecord?
    @State private var pending: QuickTakeCamera.Change?
    @State private var confirmation = false
    @State private var confirmEraseWithoutExport = false
    @State private var confirmEraseAfterExport = false
    @State private var cameraName = ""
    @State private var editingCameraName = false
    @FocusState private var cameraNameFocused: Bool
    @State private var flash = 0
    @State private var quality = 16
    private var onCamera: Bool { section == "camera" }
    private var photos: [PhotoRecord] { model.library.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) } }
    private var selected: [PhotoRecord] { photos.filter { selection.contains($0.id) } }
    private var base: URL { model.libraryURL }
    var body: some View {
        NavigationSplitView {
            VStack(alignment:.leading,spacing:20) {
                Label("TakeTwo",systemImage:"camera.aperture").font(.title2.weight(.semibold)).padding(.top,16)
                VStack(alignment:.leading,spacing:6) {
                    Text("PHOTOS").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    sidebar("Camera",icon:"camera",id:"camera",count:model.info?.pictures)
                    sidebar("Imported Photos",icon:"photo.stack",id:"library",count:model.library.count)
                }
                Spacer()
                if let camera = model.info {
                    VStack(spacing:2) {
                        CameraDeviceImage(model:camera.model)
                            .frame(height:130)
                            .padding(.bottom,-14)
                            .accessibilityHidden(true)
                        Text("QuickTake \(camera.model)")
                            .font(.system(size:14,weight:.semibold))
                            .multilineTextAlignment(.center)
                    }.frame(maxWidth:.infinity)
                }
            }.padding(.horizontal,16).padding(.bottom,16).navigationSplitViewColumnWidth(min:210,ideal:230,max:280)
        } detail: {
            HStack(spacing:0) {
                VStack(spacing:0) {
                    if !onCamera && (!photos.isEmpty || (model.info?.pictures ?? 0) > 0) {
                        HStack {
                            if model.supportsCameraControls {
                                Button("Clear Camera",role:.destructive) { confirmEraseWithoutExport = true }
                                    .buttonStyle(.bordered).tint(.red)
                                    .disabled(model.busy || (model.info?.pictures ?? 0) == 0)
                            }
                            Spacer()
                            Button(selected.isEmpty ? "Save All to Folder…" : "Save \(selected.count) to Folder…") { export(selected.isEmpty ? model.library : selected,originals:false) }
                                .disabled(model.busy || photos.isEmpty)
                            Button(selected.isEmpty ? "Export All to Photos" : "Export \(selected.count) to Photos") { model.sendToPhotos(selected.isEmpty ? model.library : selected) }
                                .disabled(model.busy || photos.isEmpty || !model.photosAvailable)
                        }.padding(16)
                        Divider()
                    }
                    if !onCamera, let message = model.exportSuccess {
                        HStack(spacing:12) {
                            Label(message,systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                            Spacer()
                            if model.cameraDeletionOffered {
                                Button("Clear Camera…",role:.destructive) { confirmEraseAfterExport = true }
                            }
                            Button { model.exportSuccess = nil; model.cameraDeletionOffered = false } label: { Image(systemName:"xmark") }
                                .buttonStyle(.plain).accessibilityLabel("Dismiss export confirmation")
                        }.padding(16).background(Color.green.opacity(0.06))
                    }
                    if model.busy && !setup && !model.capturing && !model.checkingConnection {
                        VStack(alignment:.leading,spacing:6) {
                            Text(model.status).font(.caption).foregroundStyle(.secondary)
                            HStack(spacing:10) {
                                ProgressView(value:model.progress)
                                Button(action:model.cancel) {
                                    Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                                }.buttonStyle(.plain)
                                    .accessibilityLabel("Cancel loading")
                                    .help("Cancel")
                                    .disabled(model.cancelRequested)
                            }
                        }.padding(16)
                    }
                    if !onCamera && !model.cameraPhotos.isEmpty && !model.cameraPhotosLoaded && !model.busy {
                        HStack {
                            Text("Photo loading did not finish.").foregroundStyle(.secondary)
                            Spacer()
                            Button(model.info == nil ? "Reconnect Camera…" : "Load Photos") { if model.info == nil { setup = true } else { model.browse() } }
                        }.padding(16)
                    }
                    if onCamera {
                        cameraWorkspace
                    } else if photos.isEmpty {
                        VStack(spacing:16) {
                            Image(systemName:onCamera ? "camera" : "photo.on.rectangle.angled")
                                .font(.system(size:32,weight:.light)).foregroundStyle(.secondary)
                            Text("No imported photos yet.").foregroundStyle(.secondary)
                            Button("Go to Camera") { section = "camera" }
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:tileSize),spacing:18)],spacing:22) {
                                ForEach(photos) { photo in
                                    VStack(alignment:.leading,spacing:9) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius:6).fill(Color.black.opacity(0.06))
                                            if let image = NSImage(contentsOf:base.appendingPathComponent(photo.preview)) {
                                                Image(nsImage:image).resizable().aspectRatio(contentMode:.fit).padding(6)
                                            }
                                            if selection.contains(photo.id) { RoundedRectangle(cornerRadius:6).stroke(Color.accentColor,lineWidth:3) }
                                        }.aspectRatio(4/3,contentMode:.fit)
                                        HStack {
                                            Text(photo.title).font(.subheadline.weight(.medium))
                                            Spacer()
                                            if model.library.contains(where:{$0.id == photo.id}) { Image(systemName:"checkmark.circle.fill").foregroundStyle(.secondary).help("Imported") }
                                        }
                                        Text("\(photo.width) × \(photo.height)").font(.caption).foregroundStyle(.secondary)
                                    }.contentShape(Rectangle())
                                    .onTapGesture(count:2) { viewing = photo }
                                    .onTapGesture { selectPhoto(photo) }
                                    .contextMenu { Button("View Photo") { viewing = photo } }
                                    .accessibilityElement(children:.combine).accessibilityLabel("\(photo.title), \(photo.width) by \(photo.height)").accessibilityAddTraits(.isButton)
                                }
                            }.padding(24)
                        }.background(Color(nsColor:.underPageBackgroundColor).opacity(0.45))
                        .focusable().modifier(PhotoGridFocusAppearance()).focused($gridFocused)
                        .focusedValue(\.selectTransferPhotos, { selection = Set(photos.map(\.id)) })
                        .onCommand(#selector(NSText.selectAll(_:))) { selection = Set(photos.map(\.id)) }
                        .onDeleteCommand { if !selected.isEmpty && !model.busy { confirmDeleteLocal = true } }
                    }
                    if !onCamera {
                    Divider()
                    HStack {
                        Text("\(photos.count) photos" + (selection.isEmpty ? "" : " · \(selection.count) selected")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if !selection.isEmpty { Button("View Photo") { viewing = selected.first } }
                        Image(systemName:"square.grid.3x3").foregroundStyle(.secondary)
                        Slider(value:$tileSize,in:140...320).frame(width:110).help("Photo size")
                    }.padding(12)
                    }
                }
                if inspector { Divider(); Group { if onCamera { cameraInspector } else if let photo = selected.first { PhotoDetailsView(photo:photo,base:base,selectionCount:selected.count,canDelete:!model.busy,deleteAction:{ confirmDeleteLocal = true }) } else { Text("Select a photo to see its details.").foregroundStyle(.secondary).padding(20) } }.frame(width:280) }
            }.background(Color(nsColor:.windowBackgroundColor)).navigationTitle("")
            .toolbar {
                ToolbarItem { Button { inspector.toggle() } label:{Image(systemName:"sidebar.right")}.help("Show camera inspector") }
            }
            .searchable(text:$search,prompt:"Find a photo")
        }
        .alert(selected.count == 1 ? "Delete this transferred photo?" : "Delete \(selected.count) transferred photos?",isPresented:$confirmDeleteLocal) {
            Button("Cancel",role:.cancel) {}
            Button("Delete",role:.destructive) { model.deleteLocalPhotos(selected); selection = [] }
        } message: { Text("The selected originals and previews will move to Trash, whether or not you exported them. Photos on your camera and exported copies are unchanged.") }
        .frame(minWidth:1000,minHeight:680)
        .onAppear {
            handleInitialScan()
            if let path = ProcessInfo.processInfo.environment["QUICKTAKE_SNAPSHOT"] {
                DispatchQueue.main.asyncAfter(deadline:.now()+4) {
                    guard let view = (NSApp.windows.first(where:{$0.isSheet}) ?? NSApp.windows.first(where:{$0.isVisible && $0.contentView != nil}))?.contentView,
                          let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { return }
                    view.cacheDisplay(in:view.bounds,to:bitmap)
                    if let png = bitmap.representation(using:.png,properties:[:]) { try? png.write(to:URL(fileURLWithPath:path)) }
                    if ProcessInfo.processInfo.arguments.contains("--snapshot-exit") { exit(0) }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("ShowAdapterSetup"))) { _ in
            chooseAdapter = true; setup = true
        }
        .onChange(of:editingCameraName) { _ in model.cameraEditInProgress = editingCameraName || confirmation }
        .onChange(of:confirmation) { _ in model.cameraEditInProgress = editingCameraName || confirmation }
        .onChange(of:setup) { visible in if !visible { chooseAdapter = false; if model.info != nil { section = "camera" } } }
        .sheet(isPresented:$setup) { ConnectionSetupView(forceAdapterSelection:chooseAdapter).environmentObject(model) }
        .sheet(item:$viewing) { photo in
            VStack(spacing:0) {
                HStack { Text(photo.title).font(.headline); Spacer(); Button("Done") { viewing = nil }.keyboardShortcut(.cancelAction) }.padding(16)
                if let image = NSImage(contentsOf:base.appendingPathComponent(photo.preview)) { Image(nsImage:image).resizable().aspectRatio(contentMode:.fit).frame(width:760) }
                HStack { Text("\(photo.width) × \(photo.height)").foregroundStyle(.secondary); Spacer() }.padding(16)
            }.frame(width:760)
        }
        .alert("Clear camera?",isPresented:$confirmEraseAfterExport) {
            Button("Keep on Camera",role:.cancel) {}
            Button("Clear Camera",role:.destructive) { model.eraseCameraAfterConfirmedTransfer() }
        } message: { Text("All camera photos were transferred successfully. Delete them from the camera to make room for new pictures? Your imported copies will remain.") }
        .alert("Clear camera?",isPresented:$confirmEraseWithoutExport) {
            Button("Cancel",role:.cancel) {}
            Button("Clear Camera",role:.destructive) { model.eraseCameraWithoutExportAfterConfirmation() }
        } message: { Text("This permanently deletes all \(model.info?.pictures ?? 0) photos on the camera, even if you haven’t downloaded them. Photos already imported into TakeTwo are kept.") }
        .alert("Camera command",isPresented:$confirmation) {
            Button("Cancel",role:.cancel) { pending = nil }
            Button("Apply") { if let pending { model.change(pending) }; pending = nil }
        } message: { Text("This changes the selected camera setting.") }
        .alert("Unable to finish",isPresented:Binding(get:{model.lastError != nil},set:{if !$0 {model.lastError = nil}})) { Button("OK") { model.lastError = nil } } message:{Text(model.lastError ?? "")}
        .onChange(of:model.discoveryComplete) { _ in handleInitialScan() }
        .onChange(of:model.selectedPort) { _ in model.info = nil; model.cameraPhotos = []; model.latestCapture = nil; selection = [] }
        .onChange(of:selection) { value in if !value.isEmpty { inspector = true } }
        .onChange(of:section) { _ in selection = [] }
        .onChange(of:model.info?.name) { v in cameraName = v ?? "" }
        .onChange(of:model.info?.flash) { v in flash = v ?? 0 }
        .onChange(of:model.info?.quality) { v in quality = v ?? 16 }
    }
    private func handleInitialScan() {
        guard model.discoveryComplete, !initialScanHandled else { return }
        initialScanHandled = true
        if model.shouldOfferAdapterSetup { setup = true } else { section = "camera" }
    }
    private func sidebar(_ title:String,icon:String,id:String,count:Int?) -> some View {
        Button { section = id } label: { HStack { Label(title,systemImage:icon); Spacer(); if let count { Text(String(count)).foregroundStyle(.secondary) } }.padding(9).background(section == id ? Color.accentColor.opacity(0.14) : Color.clear,in:RoundedRectangle(cornerRadius:7)) }.buttonStyle(.plain)
    }
    private func selectPhoto(_ photo:PhotoRecord) {
        gridFocused = true
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift), let anchor = selectionAnchor,
           let first = photos.firstIndex(where:{$0.id == anchor}), let last = photos.firstIndex(where:{$0.id == photo.id}) {
            let range = Set(photos[min(first,last)...max(first,last)].map(\.id))
            selection = flags.contains(.command) ? selection.union(range) : range
        } else if flags.contains(.command) {
            if selection.contains(photo.id) { selection.remove(photo.id) } else { selection.insert(photo.id) }
            selectionAnchor = photo.id
        } else { selection = [photo.id]; selectionAnchor = photo.id }
    }
    private func loadCameraPhotos() {
        selection = []
        section = "library"
        model.browse()
    }
    private var cameraTransferActions: some View {
        HStack(spacing:10) {
            Button("Load Photos",action:loadCameraPhotos).buttonStyle(.borderedProminent)
            if model.supportsCameraControls {
                Button("Clear Camera",role:.destructive) { confirmEraseWithoutExport = true }
                    .buttonStyle(.bordered).tint(.red)
            }
        }.disabled(model.busy || (model.info?.pictures ?? 0) == 0)
    }
    private var cameraWorkspace: some View {
        VStack(spacing:20) {
            if model.info == nil {
                Image(systemName:"camera").font(.system(size:40,weight:.light)).foregroundStyle(.secondary)
                if let issue = model.connectionIssue {
                    Text(issue).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Reconnect Camera",action:model.connect).disabled(model.busy)
                } else {
                    Button("Set Up Camera…") { setup = true }.disabled(model.busy)
                }
            } else if model.info?.remaining == 0 && !model.capturing {
                Image(systemName:"camera").font(.system(size:40,weight:.light)).foregroundStyle(.secondary)
                cameraTransferActions
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius:16).fill(Color(nsColor:.underPageBackgroundColor))
                    if let photo = model.latestCapture,
                       let image = NSImage(contentsOf:model.cacheURL.appendingPathComponent(photo.preview)) {
                        GeometryReader { geometry in
                            Image(nsImage:image).resizable().scaledToFill()
                                .frame(width:geometry.size.width,height:geometry.size.height).clipped()
                        }
                    } else {
                        VStack(spacing:14) {
                            Image(systemName:"camera").font(.system(size:48,weight:.light))
                            Text(model.info?.model == "200" ? "Load photos from your camera." : "Your next picture appears here.").font(.callout)
                        }.foregroundStyle(.secondary)
                    }
                    if model.capturing {
                        Color.black.opacity(0.16)
                        ProgressView().controlSize(.large).padding(18)
                            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
                            .accessibilityLabel("Loading captured photo")
                    }
                }.aspectRatio(1,contentMode:.fit).frame(maxWidth:520).clipShape(RoundedRectangle(cornerRadius:16))
                if (model.info?.pictures ?? 0) > 0 {
                    cameraTransferActions
                }
            }
        }.padding(32).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var cameraInspector: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack(spacing:8) {
                    Spacer(minLength:0)
                    if editingCameraName {
                        TextField("Camera name",text:$cameraName)
                            .textFieldStyle(.plain).font(.system(size:22,weight:.bold)).multilineTextAlignment(.center)
                            .focused($cameraNameFocused)
                            .onSubmit {
                                let name = cameraName.trimmingCharacters(in:.whitespacesAndNewlines)
                                editingCameraName = false; cameraNameFocused = false
                                if !name.isEmpty && name != model.info?.name { confirm(.name(name)) }
                            }
                            .onExitCommand { cancelCameraNameEdit() }
                            .onChange(of:cameraNameFocused) { focused in if !focused { cancelCameraNameEdit() } }
                    } else {
                        Text(model.info?.name ?? "Camera not connected").font(.system(size:22,weight:.bold)).multilineTextAlignment(.center)
                        if model.supportsCameraControls {
                            Button {
                                cameraName = model.info?.name ?? ""
                                editingCameraName = true
                                cameraNameFocused = true
                            } label: {
                                Image(systemName:"pencil").font(.system(size:16,weight:.semibold))
                                    .frame(width:30,height:30).contentShape(Rectangle())
                            }
                                .buttonStyle(.plain).foregroundStyle(.primary)
                                .help("Rename camera — press Return to apply")
                                .accessibilityLabel("Rename camera")
                                .disabled(model.busy)
                        }
                    }
                    Spacer(minLength:0)
                }
                if model.checkingConnection {
                    Text("Checking camera…").font(.caption).foregroundStyle(.secondary)
                }
                if model.info?.model == "200" {
                    Text("\(model.info?.pictures ?? 0) photos").font(.title2).frame(maxWidth:.infinity)
                } else {
                    CameraLCD(info:model.info).opacity(model.checkingConnection ? 0.5 : 1)
                }
                if model.info?.model != "200" {
                VStack(alignment:.leading,spacing:12) {
                    VStack(alignment:.leading,spacing:6) {
                        Text("Flash")
                        FullWidthCameraPicker(title:"Flash",options:[("Auto",0),("Off",1),("On",2)],selection:model.info?.flash ?? 0,enabled:!model.busy && model.info != nil) { confirm(.flash(UInt8($0))) }
                            .frame(maxWidth:.infinity).frame(height:24)
                    }
                    VStack(alignment:.leading,spacing:6) {
                        Text("Image quality")
                        FullWidthCameraPicker(title:"Image quality",options:[("High",16),("Standard",32)],selection:model.info?.quality ?? 16,enabled:!model.busy && model.info != nil) { confirm(.quality(UInt8($0))) }
                            .frame(maxWidth:.infinity).frame(height:24)
                    }
                    Button { confirm(.clock(Date())) } label: {
                        Text("Sync Camera Clock with Mac…").frame(maxWidth:.infinity)
                    }
                    Button { model.change(.capture) } label: { Label("Take a Picture",systemImage:"camera.aperture").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).disabled(model.info == nil || model.info?.remaining == 0)
                }.disabled(model.busy || model.info == nil)
                }
                DisclosureGroup("Advanced connection settings") {
                    Picker("Transfer speed",selection:$model.baud) { ForEach([9600,19200,38400,57600],id:\.self) { Text(String($0)).tag($0) } }.disabled(model.busy)
                    Text("How fast photos travel over the cable. This does not change image quality. Leave 57600 selected; try 9600 only when troubleshooting transfers.").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(20)
        }
    }
    private func cancelCameraNameEdit() {
        editingCameraName = false
        cameraNameFocused = false
        cameraName = model.info?.name ?? ""
    }
    private func confirm(_ change:QuickTakeCamera.Change) { pending = change; confirmation = true }
    private func openOriginals() { let p=NSOpenPanel();p.allowsMultipleSelection=true;p.canChooseDirectories=false;p.allowedContentTypes=[UTType(filenameExtension:"qtk") ?? .data, .jpeg];if p.runModal() == .OK {model.importFiles(p.urls)} }
    private func export(_ photos:[PhotoRecord],originals:Bool) { let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true;p.prompt="Save";if p.runModal() == .OK,let folder=p.url {model.export(photos,fromCamera:false,to:folder,originals:originals)} }
}
struct ActivityLogView: View {
    @EnvironmentObject var model:PhotoLibraryModel
    var body: some View { VStack { HStack { Text("Camera Activity").font(.title2); Spacer(); Button("Save Log…") { let p=NSSavePanel();p.nameFieldStringValue="QuickTake.log";if p.runModal() == .OK,let url=p.url {try? model.log.write(to:url,atomically:true,encoding:.utf8)} } }; ScrollView { Text(model.log.isEmpty ? "No camera activity yet." : model.log).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) } }.padding(20).frame(minWidth:650,minHeight:400) }
}
struct CameraGuideView: View {
    var body: some View { VStack(alignment:.leading,spacing:18) {
        Text("Using TakeTwo").font(.largeTitle.bold())
        Text("1. Connect your adapter and turn on your camera.")
        Text("2. Load Photos to preview the pictures on your camera.")
        Text("3. Download All to Folder or Export All to Photos.")
        Text("4. Choose whether to delete the transferred photos from your camera.")
        Text("For connection problems, save the Camera Activity Log from the Help menu.")
    }.padding(28).frame(minWidth:480,minHeight:300) }
}
final class QuickTakeAppDelegate: NSObject, NSApplicationDelegate {
    private var outsideClickMonitor: Any?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching:.leftMouseDown) { event in
            if let window = event.window,
               let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
               let field = editor.delegate as? NSTextField {
                let point = field.convert(event.locationInWindow,from:nil)
                if !field.bounds.contains(point) { window.makeFirstResponder(nil) }
            }
            return event
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
    }
}

#if !SWIFT_PACKAGE
@main
#endif
struct QuickTakePOCApp: App {
    @NSApplicationDelegateAdaptor(QuickTakeAppDelegate.self) private var appDelegate
    @StateObject private var model = PhotoLibraryModel()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        WindowGroup { PhotoLibraryView().environmentObject(model) }.defaultSize(width:1280,height:850)
            .commands { PhotoSelectionCommands(); CommandGroup(replacing:.help) { Button("Set Up Adapter…") { NotificationCenter.default.post(name:Notification.Name("ShowAdapterSetup"),object:nil) }.disabled(model.busy); Divider(); Button("TakeTwo Help") { openWindow(id:"guide") }; Button("Camera Activity Log") { openWindow(id:"activity") } } }
        Window("Camera Activity",id:"activity") { ActivityLogView().environmentObject(model) }
        Window("QuickTake Help",id:"guide") { CameraGuideView() }
    }
}

// Vector seven-segment numerals keep the LCD legible at any size without a font dependency.
struct LCDNumber: View {
    let value: Int?
    let height: CGFloat
    var body: some View {
        HStack(spacing:height * 0.10) {
            ForEach(Array((value.map(String.init) ?? "-").enumerated()),id:\.offset) { _,digit in
                LCDDigit(digit:digit).frame(width:height * 0.55 * (digit == "1" ? 0.16 : 1),height:height)
            }
        }.accessibilityElement(children:.ignore)
    }
}
private struct LCDDigit: View {
    let digit: Character
    private var segments: Set<Int> {
        switch digit {
        case "0": return [0,1,2,3,4,5]
        case "1": return [1,2]
        case "2": return [0,1,6,4,3]
        case "3": return [0,1,2,3,6]
        case "4": return [5,6,1,2]
        case "5": return [0,5,6,2,3]
        case "6": return [0,5,6,4,2,3]
        case "7": return [0,1,2]
        case "8": return [0,1,2,3,4,5,6]
        case "9": return [0,1,2,3,5,6]
        default: return [6]
        }
    }
    var body: some View {
        Canvas { context,size in
            func polygon(_ points:[CGPoint]) -> Path {
                Path { path in
                    path.addLines(points.map { CGPoint(x:($0.x - (digit == "1" ? 82 : 0)) * size.width / (digit == "1" ? 16 : 100),y:$0.y * size.height / 180) })
                    path.closeSubpath()
                }
            }
            func horizontal(_ y:CGFloat) -> Path {
                polygon([CGPoint(x:13,y:y+8),CGPoint(x:22,y:y),CGPoint(x:78,y:y),CGPoint(x:87,y:y+8),CGPoint(x:78,y:y+16),CGPoint(x:22,y:y+16)])
            }
            func vertical(_ x:CGFloat,_ y:CGFloat) -> Path {
                polygon([CGPoint(x:x+8,y:y),CGPoint(x:x+16,y:y+9),CGPoint(x:x+16,y:y+65),CGPoint(x:x+8,y:y+74),CGPoint(x:x,y:y+65),CGPoint(x:x,y:y+9)])
            }
            let paths = [horizontal(0),vertical(82,11),vertical(82,95),horizontal(164),vertical(2,95),vertical(2,11),horizontal(82)]
            for index in segments { context.fill(paths[index],with:.foreground) }
        }
    }
}

struct CameraLCD: View {
    let info: CameraInfo?
    var body: some View {
        VStack(spacing:12) {
            HStack(alignment:.top) {
                HStack(spacing:2) { if info?.flash == 0 { Text("A").font(.caption.bold()) }; Image(systemName:info?.flash == 1 ? "bolt.slash.fill" : "bolt.fill").font(.title2) }
                Spacer()
                LCDNumber(value:info?.remaining,height:20).accessibilityLabel("\(info?.remaining.description ?? "Unknown") photos remaining")
                Canvas { context,size in
                    let count = info?.quality == 32 ? 3 : 5
                    let step = size.width/CGFloat(count)
                    for y in 0..<count { for x in 0..<count where (x+y)%2 == 0 {
                        context.fill(Path(CGRect(x:CGFloat(x)*step,y:CGFloat(y)*step,width:step,height:step)),with:.foreground)
                    } }
                }.frame(width:27,height:27).accessibilityLabel("Image quality")
            }
            LCDNumber(value:info?.pictures,height:76).frame(maxWidth:.infinity).padding(.vertical,8).accessibilityLabel("\(info?.pictures.description ?? "Unknown") photos")
            HStack(spacing:6) {
                Text("+").font(.title3.weight(.semibold))
                HStack(spacing:2) {
                    ZStack(alignment:.leading) {
                        RoundedRectangle(cornerRadius:5).stroke(lineWidth:2)
                        RoundedRectangle(cornerRadius:3)
                            .frame(width:40 * CGFloat(info?.batteryPercent ?? 0) / 100, height:16)
                            .padding(.leading,3)
                    }.frame(width:46,height:22)
                    RoundedRectangle(cornerRadius:1).frame(width:3,height:10)
                }
            }.accessibilityLabel(info.map { "Battery \($0.batteryPercent) percent" } ?? "Camera not connected")
                .help(info.map { "Battery: \($0.batteryPercent)%" } ?? "Camera not connected")
            HStack {
                LCDEraseSymbol().frame(width:44,height:44).help("Erase all")
                Spacer()
                Image(systemName:"timer").font(.system(size:34,weight:.medium)).help("Self-timer")
            }
        }.foregroundStyle(Color(red:0.16,green:0.21,blue:0.12)).padding(20)
            .background(Color(red:0.72,green:0.77,blue:0.61),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(.black.opacity(0.25),lineWidth:2))
            .opacity(info == nil ? 0.8 : 1)
    }
}
struct PhotoDetailsView: View {
    let photo: PhotoRecord
    let base: URL
    let selectionCount: Int
    let canDelete: Bool
    let deleteAction: () -> Void
    var body: some View {
        VStack(spacing:0) {
        if selectionCount > 1 {
            Text("\(selectionCount) photos selected")
                .font(.title2.weight(.medium)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth:.infinity,maxHeight:.infinity).padding(20)
        } else {
        ScrollView { VStack(alignment:.leading,spacing:18) {
            Text(selectionCount > 1 ? "\(selectionCount) PHOTOS SELECTED" : "PHOTO DETAILS").font(.caption.weight(.semibold))
            if let image = NSImage(contentsOf:base.appendingPathComponent(photo.preview)) { Image(nsImage:image).resizable().aspectRatio(contentMode:.fit) }
            Text(photo.title).font(.title2.bold())
            LabeledContent("Dimensions",value:"\(photo.width) × \(photo.height)")
            LabeledContent("Original format",value:photo.isJPEGOriginal ? "JPEG" : "QuickTake QTK")
            LabeledContent("Preview",value:"JPEG")
            LabeledContent("Imported",value:photo.importedAt.formatted(date:.abbreviated,time:.shortened))
            if let data = try? Data(contentsOf:base.appendingPathComponent(photo.original)),data.count >= 74 {
                LabeledContent("File size",value:ByteCountFormatter.string(fromByteCount:Int64(data.count),countStyle:.file))
                if photo.isJPEGOriginal {
                    LabeledContent("Camera",value:"QuickTake 200")
                    if let date = PhotoFiles.jpegCaptureDate(data) {
                        LabeledContent("Camera date",value:date)
                    }
                } else {
                LabeledContent("Camera",value:String(data:data.prefix(4),encoding:.ascii) == "qktn" ? "QuickTake 150" : "QuickTake 100")
                LabeledContent("Quality",value:data[34] == 16 ? "High" : "Standard")
                Text("Camera date (as recorded)").font(.caption).foregroundStyle(.secondary)
                Text(String(format:"%02d/%02d/%02d %02d:%02d:%02d",Int(data[23]),Int(data[24]),Int(data[25]),Int(data[26]),Int(data[27]),Int(data[28]))).font(.system(.caption,design:.monospaced))
                }
            }
        }.padding(20) }
        }
        VStack(spacing:10) {
            Button { NSWorkspace.shared.activateFileViewerSelecting([base]) } label: {
                Text("Show in Finder").frame(maxWidth:.infinity)
            }
            Button(role:.destructive,action:deleteAction) {
                Text(selectionCount == 1 ? "Delete This Photo" : "Delete \(selectionCount) Photos").frame(maxWidth:.infinity)
            }.tint(.red).disabled(!canDelete)
        }.buttonStyle(.bordered).padding(20)
        }
    }
}
struct LCDEraseSymbol: View {
    var body: some View {
        Canvas { context,_ in
            for offset in [12.0,6.0,0.0] {
                let frame = CGRect(x:5+offset,y:15-offset,width:23,height:27)
                context.stroke(Path(roundedRect:frame,cornerRadius:2),with:.foreground,lineWidth:2.4)
            }
            context.fill(Path(CGRect(x:0,y:21,width:22,height:23)),with:.color(Color(red:0.72,green:0.77,blue:0.61)))
            context.stroke(Path(CGRect(x:3,y:25,width:16,height:17)),with:.foreground,lineWidth:2.3)
            var lines = Path()
            lines.move(to:CGPoint(x:1,y:22));lines.addLine(to:CGPoint(x:21,y:22))
            lines.move(to:CGPoint(x:7,y:19));lines.addLine(to:CGPoint(x:15,y:19))
            for x in [8.0,14.0] { lines.move(to:CGPoint(x:x,y:28));lines.addLine(to:CGPoint(x:x,y:39)) }
            context.stroke(lines,with:.foreground,lineWidth:2)
        }.accessibilityLabel("Erase all photos")
    }
}

struct CameraDeviceImage: View {
    let model:String?
    static func assetName(for model:String?) -> String? {
        guard let value = model?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() else { return nil }
        switch value {
        case "100", "quicktake 100": return "quicktake-100"
        case "150", "quicktake 150": return "quicktake-150"
        case "200", "quicktake 200": return "quicktake-200"
        default: return nil
        }
    }
    private var image:NSImage? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let name = Self.assetName(for:model), let url = bundle.url(forResource:name,withExtension:"png",subdirectory:"AdapterImages") else { return nil }
        return NSImage(contentsOf:url)
    }
    var body: some View {
        Group {
            if let image { Image(nsImage:image).resizable().scaledToFit() }
            else { Image(systemName:"camera").font(.system(size:30,weight:.light)).foregroundStyle(.secondary) }
        }.accessibilityLabel(model.map { "QuickTake " + $0 } ?? "Camera not connected")
    }
}

struct AdapterPhoto: View {
    let id:String
    private var image:NSImage? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource:id + "-illustration",withExtension:"png",subdirectory:"AdapterImages") ?? bundle.url(forResource:id,withExtension:"image",subdirectory:"AdapterImages") else { return nil }
        return NSImage(contentsOf:url)
    }
    var body: some View {
        GeometryReader { geometry in
            if let image {
                Image(nsImage:image).resizable().scaledToFit().frame(width:geometry.size.width,height:geometry.size.height)
            } else { Image(systemName:"cable.connector").font(.system(size:48)).frame(maxWidth:.infinity,maxHeight:.infinity) }
        }.clipped().accessibilityHidden(true)
    }
}
struct ConnectionSetupView: View {
    var forceAdapterSelection = false
    @EnvironmentObject var model: PhotoLibraryModel
    @Environment(\.dismiss) var dismiss
    @State private var selected:String?
    @State private var checking = false
    @State private var showDriverDownload = false
    private var profile:AdapterProfile? { AdapterProfile.all.first{$0.id == selected} }
    private var check:AdapterCheck? { profile.map { AdapterCheck.evaluate($0,devices:model.adapterDevices,installedDrivers:model.installedDriverIDs) } }
    private var connected: Bool { checking && model.info != nil }
    private var adapterReady: Bool { check?.state == .ready || (selected == "other" && model.selectedAvailable) }
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            HStack {
                if !connected { VStack(alignment:.leading,spacing:5) {
                    Text(checking ? "Connect your camera" : "Which adapter do you have?").font(.system(size:27,weight:.semibold))
                    Text(checking ? (profile?.name ?? "Other adapter") : "Choose your serial adapter.").foregroundStyle(.secondary)
                }
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Close setup")
            }
            if !checking {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:14),count:2),spacing:14) {
                    ForEach(AdapterProfile.macSerialAdapters) { adapter in
                        Button { selected = adapter.id } label: {
                            VStack(alignment:.leading,spacing:10) {
                                AdapterPhoto(id:adapter.id).frame(height:142).padding(4)
                                HStack(spacing:7) {
                                    Image(systemName:selected == adapter.id ? "largecircle.fill.circle" : "circle").foregroundStyle(selected == adapter.id ? Color.accentColor : .secondary)
                                    Text(adapter.name).font(.system(size:13,weight:.semibold))
                                }
                                Text(adapter.subtitle).font(.caption).foregroundStyle(.secondary)
                                Text(adapter.osRange).font(.caption).foregroundStyle(.secondary)
                            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                                .background(selected == adapter.id ? Color.accentColor.opacity(0.07) : Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12).stroke(selected == adapter.id ? Color.accentColor : Color.primary.opacity(0.12),lineWidth:selected == adapter.id ? 2 : 1))
                        }.buttonStyle(.plain).disabled(!adapter.supports(ProcessInfo.processInfo.operatingSystemVersion)).opacity(adapter.supports(ProcessInfo.processInfo.operatingSystemVersion) ? 1 : 0.45).accessibilityLabel(adapter.name).accessibilityAddTraits(selected == adapter.id ? [.isSelected] : [])
                    }
                }
                HStack {
                    Button { selected = "other" } label: { Label("Other adapter",systemImage:selected == "other" ? "largecircle.fill.circle" : "circle") }.buttonStyle(.plain)
                    Spacer()
                    Button("Continue") { checking = true; model.scan(); selectMatchingPort() }.buttonStyle(.borderedProminent).disabled(selected == nil)
                }
            } else if connected {
                connectedContent
            } else {
                VStack(spacing:18) {
                    AdapterPhoto(id:profile?.id ?? "other").frame(width:160,height:140)
                    VStack(alignment:.leading,spacing:14) { connectionStatus }
                        .frame(maxWidth:.infinity,alignment:.leading)
                }.frame(minHeight:220)
                Divider()
                HStack {
                    Button("Back") { checking = false }.disabled(model.busy)
                    Spacer()
                    if !adapterReady { Button("Check Again") { model.scan(); model.checkSelectedAdapterDriver() }.disabled(model.busy) }
                }
            }
        }.padding(28).frame(width:checking ? 440 : 580).background(Color(nsColor:.windowBackgroundColor))
        .alert("Download driver?", isPresented:$showDriverDownload) {
            Button("Open Download Page") {
                if let value = profile?.driverURL, let url = URL(string:value) { NSWorkspace.shared.open(url) }
            }
            Button("Cancel", role:.cancel) {}
        } message: { Text("Open the driver download page for \(profile?.name ?? "your adapter") in your browser?") }
        .onChange(of:model.busy) { busy in
            if !busy && checking && model.info != nil && model.lastError == nil { dismiss() }
        }
        .onChange(of:selected) { _ in model.checkSelectedAdapterDriver() }
        .onChange(of:model.adapterDevices) { _ in selectMatchingPort() }
        .onChange(of:model.serialPorts) { _ in if selected == "other" { selectMatchingPort() } }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if checking && !model.busy && !CommandLine.arguments.contains("--setup-preview") { model.checkSelectedAdapterDriver(); selectMatchingPort() }
        }
        .onAppear { if !forceAdapterSelection && !model.portChoices.isEmpty { selected = model.detectedAdapterProfile?.id ?? "other"; checking = true } }
    }
    private var connectedContent: some View {
        VStack(spacing:18) {
            CameraDeviceImage(model:model.info?.model).frame(width:230,height:160)
            VStack(spacing:8) {
                Text("QuickTake \(model.info?.model ?? "") connected")
                    .font(.system(size:23,weight:.semibold)).multilineTextAlignment(.center)
                Text("\(model.info?.pictures ?? 0) photos ready to view")
                    .font(.body).foregroundStyle(.secondary)
            }
            Button { dismiss() } label: { Text("Done").frame(maxWidth:.infinity).padding(.vertical,6) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle).controlSize(.large)
                .keyboardShortcut(.defaultAction).disabled(model.busy)
                .padding(.top,8)
        }.frame(maxWidth:.infinity).padding(.bottom,12)
    }
    @ViewBuilder private var connectionStatus: some View {
        if model.busy {
            connectionProgress(model.status)
        } else if selected == "other" {
            if model.portChoices.contains(where:{$0.0 == model.selectedPort}) && model.selectedAvailable {
                readyControls
            } else {
                Text("Plug in your adapter").font(.title2)
                Text("Use the adapter that fits your QuickTake camera cable, then check again.")
            }
            if model.portChoices.count > 1 { Picker("Adapter",selection:$model.selectedPort) { Text("Choose an adapter").tag(""); ForEach(model.portChoices,id:\.0) { Text($0.1 + " · " + URL(fileURLWithPath:$0.0).lastPathComponent).tag($0.0) } } }
        } else if model.checkingDrivers && !adapterReady {
            connectionProgress("Checking driver…")
        } else if let check {
            switch check.state {
            case .ready:
                readyControls
                if check.ports.count > 1 { Picker("Connection",selection:$model.selectedPort) { ForEach(check.ports,id:\.self) { Text(URL(fileURLWithPath:$0).lastPathComponent).tag($0) } } }
            case .unplugged:
                Label("Driver found",systemImage:"checkmark.circle").font(.title2)
                Text("Plug in your adapter to continue.")
            case .needsDriver:
                Text("No driver found for this adapter").font(.title2)
                driverLink
            case .driverInactive:
                Text("Driver found. No serial port yet.").font(.title2)
                Text("Reconnect your adapter. If macOS asks, allow its driver in System Settings.")
                driverLink
            case .needsStartup:
                connectionProgress("Preparing your adapter…")
                Text("If it doesn’t appear, reconnect the adapter or reinstall its driver.")
                driverLink
            }
        }
    }
    private func connectionProgress(_ message: String) -> some View {
        VStack(spacing:12) {
            ProgressView().controlSize(.regular)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth:.infinity,minHeight:100)
    }
    private var readyControls: some View {
        VStack(spacing:14) {
            Label(profile?.id == "entrega" ? "Adapter ready" : "Serial port found",systemImage:"checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            Text("Connect your QuickTake and turn it on.")
            Button(action:model.connect) { Text("Connect Camera").frame(maxWidth:.infinity).padding(.vertical,6) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle).controlSize(.large).disabled(model.busy || !model.selectedAvailable)
        }
    }
    @ViewBuilder private var driverLink: some View {
        if let value = profile?.driverURL, URL(string:value) != nil {
            Button { showDriverDownload = true } label: { Text("Download Driver…").frame(maxWidth:.infinity).padding(.vertical,6) }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle).controlSize(.large)
        } else {
            Text("Driver download coming soon.").foregroundStyle(.secondary)
        }
    }
    private func selectMatchingPort() {
        guard checking, !model.busy else { return }
        if let check { if !check.ports.contains(model.selectedPort) { model.selectedPort = check.ports.count == 1 ? check.ports[0] : "" } }
        else if selected == "other" {
            if !model.selectedAvailable && model.portChoices.count == 1 { model.selectedPort = model.portChoices[0].0 }
            if let detected = model.detectedAdapterProfile { selected = detected.id }
        }
    }
}

private struct FullWidthCameraPicker: NSViewRepresentable {
    let title: String
    let options: [(String, Int)]
    let selection: Int
    let enabled: Bool
    let onSelect: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame:.zero,pullsDown:false)
        button.setContentHuggingPriority(.defaultLow,for:.horizontal)
        button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        return button
    }
    func updateNSView(_ button: NSPopUpButton,context: Context) {
        context.coordinator.parent = self
        button.removeAllItems()
        for (label,value) in options {
            button.addItem(withTitle:label)
            button.lastItem?.tag = value
        }
        button.selectItem(withTag:selection)
        button.isEnabled = enabled
        button.setAccessibilityLabel(title)
    }
    final class Coordinator: NSObject {
        var parent: FullWidthCameraPicker
        init(_ parent: FullWidthCameraPicker) { self.parent = parent }
        @objc func changed(_ sender: NSPopUpButton) {
            let value = sender.selectedTag()
            sender.selectItem(withTag:parent.selection)
            if value != parent.selection { parent.onSelect(value) }
        }
    }
}

private struct PhotoGridFocusAppearance: ViewModifier {
    @ViewBuilder func body(content:Content) -> some View {
        if #available(macOS 14.0, *) { content.focusEffectDisabled() }
        else { content }
    }
}
private struct SelectTransferPhotosKey: FocusedValueKey {
    typealias Value = () -> Void
}
private extension FocusedValues {
    var selectTransferPhotos: (() -> Void)? {
        get { self[SelectTransferPhotosKey.self] }
        set { self[SelectTransferPhotosKey.self] = newValue }
    }
}
private struct PhotoSelectionCommands: Commands {
    @FocusedValue(\.selectTransferPhotos) private var selectPhotos
    var body: some Commands {
        CommandGroup(after:.pasteboard) {
            Button("Select All") {
                if let selectPhotos { selectPhotos() }
                else { NSApp.sendAction(#selector(NSText.selectAll(_:)),to:nil,from:nil) }
            }.keyboardShortcut("a",modifiers:.command)
        }
    }
}
