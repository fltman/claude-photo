// claude-drop — hämta bilder från iPhone rakt in i ett projekt.
//
//   claude-drop [foto|skanna] [--till DIR] [--flera] [--timeout SEK]
//       Visar Continuity Camera-menyn ("Ta bild", "Skanna dokument", "Lägg till skiss")
//       vid muspekaren. Bilden sparas i DIR (standard ./foton) som JPEG, skanningar som PDF.
//   claude-drop välj [--till DIR]
//       Öppnar bildväljaren för Bilder-biblioteket (iCloud-bilder från mobilen), flerval.
//       Kommer också åt från menyn i foto-läget: "Välj bland tagna bilder …".
//   claude-drop airdrop [MINUTER] [--till DIR]
//       Plockar bilder som kommit till ~/Downloads de senaste MINUTER (standard 15),
//       konverterar HEIC till JPEG. Originalen i Downloads lämnas orörda.
//
// Sparade filer skrivs ut som absoluta sökvägar, en per rad, på stdout.
// Exitkod 0 = minst en bild sparad, 1 = avbrutet/inget hittat, 2 = fel.

import AppKit
import ImageIO
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Argument

enum Mode { case camera(scan: Bool), library, airdrop(minutes: Double) }

struct Options {
    var mode: Mode = .camera(scan: false)
    var outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("foton")
    var multiple = false
    var timeout: TimeInterval = 300
}

func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

func parseArgs() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "foto", "photo", "kamera": o.mode = .camera(scan: false)
        case "skanna", "scan": o.mode = .camera(scan: true)
        case "välj", "valj", "bibliotek", "pick", "library": o.mode = .library
        case "airdrop", "senaste":
            var minutes = 15.0
            if let n = args.first, let m = Double(n) { minutes = m; args.removeFirst() }
            o.mode = .airdrop(minutes: minutes)
        case "--till", "--to", "-o":
            guard !args.isEmpty else { log("--till kräver en katalog"); exit(2) }
            let p = (args.removeFirst() as NSString).expandingTildeInPath
            o.outDir = URL(fileURLWithPath: p, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        case "--flera", "--many": o.multiple = true
        case "--timeout":
            guard let n = args.first, let t = Double(n) else { log("--timeout kräver sekunder"); exit(2) }
            args.removeFirst(); o.timeout = t
        case "-h", "--help":
            print("claude-drop [foto|skanna|välj] [--till DIR] [--flera] [--timeout SEK]\nclaude-drop airdrop [MINUTER] [--till DIR]")
            exit(0)
        default: log("okänt argument: \(a)"); exit(2)
        }
    }
    return o
}

// MARK: - Filhantering

let stamp: () -> String = {
    let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}

/// Ledig filväg: namn.ext, annars namn-2.ext, namn-3.ext …
func freeURL(in dir: URL, base: String, ext: String) -> URL {
    var url = dir.appendingPathComponent("\(base).\(ext)")
    var n = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = dir.appendingPathComponent("\(base)-\(n).\(ext)"); n += 1
    }
    return url
}

/// Valfritt bildformat (HEIC, TIFF, PNG …) → JPEG, med metadata och orientering bevarad.
func jpegData(from data: Data) -> Data? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let out = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImageFromSource(dst, src, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    return CGImageDestinationFinalize(dst) ? out as Data : nil
}

func ensureDir(_ dir: URL) {
    do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    catch { log("kan inte skapa \(dir.path): \(error.localizedDescription)"); exit(2) }
}

// MARK: - AirDrop-läget

func runAirdrop(minutes: Double, outDir: URL) -> Never {
    let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    let exts: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "tif", "tiff", "dng", "pdf"]
    let since = Date().addingTimeInterval(-minutes * 60)
    let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .isRegularFileKey]
    let items = (try? FileManager.default.contentsOfDirectory(at: downloads, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
    let recent = items.compactMap { url -> (URL, Date)? in
        guard exts.contains(url.pathExtension.lowercased()),
              let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { return nil }
        let added = v.addedToDirectoryDate ?? v.contentModificationDate ?? .distantPast
        return added >= since ? (url, added) : nil
    }.sorted { $0.1 < $1.1 }

    if recent.isEmpty { log("Inga bilder i ~/Downloads från de senaste \(Int(minutes)) minuterna."); exit(1) }
    ensureDir(outDir)
    var saved = 0
    for (url, _) in recent {
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        do {
            if ["heic", "heif", "tif", "tiff", "dng"].contains(ext) {
                guard let d = try? Data(contentsOf: url), let j = jpegData(from: d) else { log("kunde inte konvertera \(url.lastPathComponent)"); continue }
                let dst = freeURL(in: outDir, base: base, ext: "jpg")
                try j.write(to: dst); print(dst.path)
            } else {
                let dst = freeURL(in: outDir, base: base, ext: ext == "jpeg" ? "jpg" : ext)
                try FileManager.default.copyItem(at: url, to: dst); print(dst.path)
            }
            saved += 1
        } catch { log("\(url.lastPathComponent): \(error.localizedDescription)") }
    }
    exit(saved > 0 ? 0 : 1)
}

// MARK: - Continuity Camera-läget

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Första responder som tar emot bilden från telefonen via tjänstemekanismen.
/// Måste vara en textvy: SidecarUI aktiverar bara Continuity-valen när första responder är en
/// "textinsättningsvy" (NSTextInputClient). Vi tar emot pasteboarden innan något infogas.
final class Receiver: NSTextView {
    var onReceive: ((NSPasteboard) -> Bool)?
    var onCancel: (() -> Void)?

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        if ProcessInfo.processInfo.environment["CLAUDE_DROP_DEBUG"] != nil {
            log("validRequestor send=\(sendType?.rawValue ?? "nil") return=\(returnType?.rawValue ?? "nil")")
        }
        if let r = returnType, NSImage.imageTypes.contains(r.rawValue) { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool { onReceive?(pboard) ?? false }
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool { onReceive?(pboard) ?? false }
    override func insertText(_ string: Any, replacementRange: NSRange) {}      // inga tangenttryck in i vyn
    override func cancelOperation(_ sender: Any?) { onCancel?() }              // Esc
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, PHPickerViewControllerDelegate {
    let opts: Options
    let scanFirst: Bool
    let startInLibrary: Bool
    var pickItem: NSMenuItem?
    var pickerWindow: NSWindow?
    var panel: KeyPanel!
    var receiver: Receiver!
    var label: NSTextField!
    var saved: [URL] = []
    var chosen: NSMenuItem?
    var lastHighlight: NSMenuItem?   // senast markerade val (nollställs inte när menyn stängs)
    var cancelItem: NSMenuItem?
    var timer: Timer?

    init(_ o: Options, scan: Bool, library: Bool = false) { opts = o; scanFirst = scan; startInLibrary = library }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Talar om för tjänstemekanismen vilka typer appen kan ta emot.
        NSApp.registerServicesMenuSendTypes([], returnTypes: NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) })
        let size = NSSize(width: 300, height: 64)
        let mouse = NSEvent.mouseLocation
        panel = KeyPanel(contentRect: NSRect(x: mouse.x - 20, y: mouse.y - size.height, width: size.width, height: size.height),
                         styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        panel.title = "Claude Drop → \(opts.outDir.deletingLastPathComponent().lastPathComponent)/\(opts.outDir.lastPathComponent)"
        panel.level = .floating
        panel.delegate = self
        panel.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        receiver = Receiver(frame: NSRect(x: 0, y: 0, width: 4, height: 4))   // osynlig mottagare
        receiver.isRichText = true
        receiver.importsGraphics = true
        receiver.drawsBackground = false
        receiver.insertionPointColor = .clear
        receiver.onReceive = { [weak self] pb in self?.receive(pb) ?? false }
        receiver.onCancel = { [weak self] in self?.finish() }
        label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 14, y: 20, width: size.width - 28, height: 22)
        label.textColor = .secondaryLabelColor
        content.addSubview(receiver)
        content.addSubview(label)
        panel.contentView = content

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(receiver)
        // Continuity Camera fyller bara i menyn om appen redan är aktiv med ett nyckelfönster
        // när menyn öppnas — och aktiveringen sker asynkront. Vänta på den (med en reserv).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.begin() }
    }

    var begun = false
    func applicationDidBecomeActive(_ n: Notification) {
        guard !begun else { return }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(receiver)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.begin() }
    }

    func begin() {
        guard !begun else { return }
        begun = true
        startInLibrary ? showPicker() : showMenu()
    }

    func showMenu() {
        timer?.invalidate()
        let menu = NSMenu()
        menu.delegate = self
        let importItem = Controller.importFromDeviceItem()
        menu.addItem(importItem)
        menu.addItem(.separator())
        let pick = NSMenuItem(title: "Välj bland tagna bilder …", action: #selector(menuChoice(_:)), keyEquivalent: "")
        pick.target = self
        menu.addItem(pick)
        pickItem = pick
        menu.addItem(.separator())
        let cancel = NSMenuItem(title: saved.isEmpty ? "Avbryt" : "Klar (\(saved.count) sparade)", action: #selector(menuChoice(_:)), keyEquivalent: "")
        cancel.target = self
        menu.addItem(cancel)
        cancelItem = cancel
        chosen = nil
        lastHighlight = nil
        importItem.submenu?.delegate = self      // för att se markeringar i undermenyn också
        label.stringValue = "Välj i menyn …"
        // Vilket val som togs: menyerna postar didSendAction för både våra egna val och Continuity-valen.
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didSendActionNotification, object: nil, queue: nil) { [weak self] n in
            if let item = n.userInfo?["MenuItem"] as? NSMenuItem { self?.chosen = item }
        }

        // Visa som kontextmeny (högerklick), knuten till den osynliga mottagaren.
        let content = panel.contentView!
        let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 8, y: content.bounds.height - 8),
                                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        Controller.bindContinuity(menu: menu, event: ev, responder: receiver)
        if let ev {
            NSMenu.popUpContextMenu(menu, with: ev, for: receiver)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: content.bounds.height), in: content)
        }

        // popUp blockerar tills menyn stängs; åtgärden kan skickas strax efter. Avgör på nästa varv.
        DispatchQueue.main.async {
            NotificationCenter.default.removeObserver(observer)
            self.afterMenu()
        }
    }

    func afterMenu() {
        if ProcessInfo.processInfo.environment["CLAUDE_DROP_DEBUG"] != nil { log("valt: \(chosen?.title ?? "inget")") }
        // Continuity-valen skickar inte alltid didSendAction (SidecarUI hanterar dem själv),
        // så ett markerat Continuity-val när menyn stängdes räknas som valt.
        let continuity = NSSelectorFromString("importFromDevice:")
        let item = chosen ?? (lastHighlight?.action == continuity ? lastHighlight : nil)
        if ProcessInfo.processInfo.environment["CLAUDE_DROP_DEBUG"] != nil { log("markerat sist: \(lastHighlight?.title ?? "inget")") }
        guard let item, item !== cancelItem else { finish(); return }
        if item === pickItem { showPicker(); return }
        // Klicket på ett Continuity-val i vår kontextmeny skickas inte vidare av AppKit (telefonen
        // vaknar aldrig). Skicka åtgärden till SidecarMenuController själva.
        // Varje val bär en SidecarServiceAction; be den själv hämta bilden till vår mottagare.
        if chosen == nil {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(receiver)
            let invoke = NSSelectorFromString("invokeWithResponder:")
            if let service = item.representedObject as? NSObject, service.responds(to: invoke) {
                typealias Fn = @convention(c) (NSObject, Selector, NSResponder) -> Void
                unsafeBitCast(service.method(for: invoke), to: Fn.self)(service, invoke, receiver)
                if ProcessInfo.processInfo.environment["CLAUDE_DROP_DEBUG"] != nil { log("skickade invokeWithResponder: för '\(item.title)'") }
            } else {
                log("kunde inte starta Continuity-valet '\(item.title)'"); finish(); return
            }
        }
        label.stringValue = "Ta bilden på telefonen … (Esc avbryter)"
        timer = Timer.scheduledTimer(withTimeInterval: opts.timeout, repeats: false) { [weak self] _ in
            log("Ingen bild inom \(Int(self?.opts.timeout ?? 0)) s.")
            self?.finish()
        }
    }

    /// Den publika vägen (ett menyval med `importFromDeviceIdentifier`) fylls bara i av AppKit
    /// när valet sitter i appens huvudmeny — och en bakgrundsapp har ingen. AppKit har en egen
    /// fabrik för färdiga Continuity-menyval; använd den, med den publika vägen som reserv.
    static func importFromDeviceItem() -> NSMenuItem {
        let sel = NSSelectorFromString("standardImportFromDeviceMenuItem")
        if NSMenuItem.responds(to: sel), let item = NSMenuItem.perform(sel)?.takeUnretainedValue() as? NSMenuItem {
            return item
        }
        let item = NSMenuItem(title: "Importera från iPhone eller iPad", action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        return item
    }

    /// Continuity-valen valideras av SidecarUI:s `SidecarMenuController`, som behöver veta vilken
    /// responder som ska ta emot bilden. AppKit talar om det när det bygger en kontextmeny åt en
    /// vy; vår meny byggs för hand, så vi gör samma anrop själva.
    static func bindContinuity(menu: NSMenu, event: NSEvent?, responder: NSResponder) {
        guard let cls = NSClassFromString("SidecarMenuController") as? NSObject.Type else { return }
        let shared = NSSelectorFromString("sharedController")
        guard cls.responds(to: shared), let ctl = cls.perform(shared)?.takeUnretainedValue() as? NSObject else { return }
        let sel = NSSelectorFromString("updateMenu:withEvent:withFlags:withResponder:")
        guard ctl.responds(to: sel) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, NSMenu, NSEvent?, UInt, NSResponder?) -> Void
        let fn = unsafeBitCast(ctl.method(for: sel), to: Fn.self)
        fn(ctl, sel, menu, event, 0, responder)
    }

    @objc func menuChoice(_ sender: NSMenuItem) { chosen = sender }

    func menuWillOpen(_ menu: NSMenu) {
        if ProcessInfo.processInfo.environment["CLAUDE_DROP_DEBUG"] != nil {
            let dump = { (tag: String) in
                log("[\(tag)] active=\(NSApp.isActive) key=\(NSApp.keyWindow != nil) fr=\(String(describing: NSApp.keyWindow?.firstResponder))")
                for i in menu.items { for j in i.submenu?.items ?? [] { if let t = j.target as? NSObject, let a = j.action, a == NSSelectorFromString("importFromDevice:") {
                    typealias V = @convention(c) (NSObject, Selector, NSMenuItem) -> Bool
                    let vs = NSSelectorFromString("validateMenuItem:")
                    log("    validate '\(j.title)' → \(unsafeBitCast(t.method(for: vs), to: V.self)(t, vs, j))")
                } } }
                for i in menu.items { if let sm = i.submenu {
                    log("  submenu autoenables=\(sm.autoenablesItems) delegate=\(String(describing: sm.delegate))")
                    for j in sm.items { if let r = j.representedObject as? NSObject, r.responds(to: NSSelectorFromString("returnTypes")) {
                        log("    returnTypes=\(String(describing: r.value(forKey: "returnTypes"))) sendTypes=\(String(describing: r.value(forKey: "combinedSendTypes")))") } }
                    for j in sm.items { log("    '\(j.title)' action=\(j.action.map(NSStringFromSelector) ?? "nil") target=\(String(describing: j.target)) rep=\(String(describing: j.representedObject)) tag=\(j.tag) id=\(j.identifier?.rawValue ?? "")") }
                } }
                for i in menu.items { log("  '\(i.title)' enabled=\(i.isEnabled) hidden=\(i.isHidden) sub=\(i.submenu?.items.map { "\($0.title)[\($0.isEnabled ? "på" : "av")]" } ?? [])") }
            }
            dump("open")
            let t = Timer(timeInterval: 2.5, repeats: false) { _ in dump("2.5s") }
            RunLoop.main.add(t, forMode: .common)
        }
        let titles = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title)
        if titles.count <= 1 {
            log("Ingen iPhone/iPad hittades. Krav: samma Apple-konto, Wi-Fi och Bluetooth påslagna på båda.")
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) { if let item { lastHighlight = item } }

    func receive(_ pb: NSPasteboard) -> Bool {
        timer?.invalidate()
        let types = pb.types ?? []
        log("mottog: \(types.map(\.rawValue).joined(separator: ", "))")
        ensureDir(opts.outDir)

        let jpeg = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
        let heic = NSPasteboard.PasteboardType(UTType.heic.identifier)
        var result: (Data, String, String)?   // data, prefix, ändelse

        if scanFirst || !types.contains(jpeg), types.contains(.pdf), let d = pb.data(forType: .pdf) {
            result = (d, "skanning", "pdf")
        } else if let d = pb.data(forType: jpeg) {
            result = (d, "foto", "jpg")
        } else if let d = pb.data(forType: .png) {
            result = (d, "skiss", "png")                       // skisser har ofta transparens
        } else {
            for t in [heic, .tiff] {
                if let d = pb.data(forType: t), let j = jpegData(from: d) { result = (j, "foto", "jpg"); break }
            }
        }
        if result == nil, let d = pb.data(forType: .pdf) { result = (d, "skanning", "pdf") }

        guard let (data, prefix, ext) = result else { log("okänt bildformat"); return false }
        let url = freeURL(in: opts.outDir, base: "\(prefix)-\(stamp())", ext: ext)
        do { try data.write(to: url) } catch { log("kunde inte spara: \(error.localizedDescription)"); return false }
        print(url.path); fflush(stdout)
        saved.append(url)

        DispatchQueue.main.async {
            if self.opts.multiple { self.showMenu() } else { self.finish() }
        }
        return true
    }

    // MARK: Bildväljaren

    func showPicker() {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 0                                // obegränsat flerval
        config.preferredAssetRepresentationMode = .compatible   // HEIC levereras som JPEG
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self

        let w = NSWindow(contentViewController: picker)
        w.title = panel.title
        w.setContentSize(NSSize(width: 900, height: 640))
        w.level = .floating
        w.delegate = self
        w.isReleasedWhenClosed = false
        pickerWindow = w
        panel.orderOut(nil)
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        pickerWindow?.orderOut(nil)
        if results.isEmpty { finish(); return }
        ensureDir(opts.outDir)
        let group = DispatchGroup()
        let lock = NSLock()
        var done: [(Int, URL)] = []
        for (i, r) in results.enumerated() {
            let p = r.itemProvider
            let types = p.registeredTypeIdentifiers
            let type = [UTType.jpeg, .png, .heic].map(\.identifier).first(where: types.contains) ?? UTType.image.identifier
            group.enter()
            p.loadFileRepresentation(forTypeIdentifier: type) { tmp, err in
                defer { group.leave() }
                guard let tmp else { log("kunde inte hämta bild \(i + 1): \(err?.localizedDescription ?? "okänt fel")"); return }
                let base = p.suggestedName.map { ($0 as NSString).deletingPathExtension } ?? "bild-\(stamp())-\(i + 1)"
                let ext = tmp.pathExtension.lowercased()
                let dst: URL
                if ["heic", "heif", "tif", "tiff", "dng"].contains(ext) || ext.isEmpty {
                    guard let d = try? Data(contentsOf: tmp), let j = jpegData(from: d) else { log("kunde inte konvertera \(base)"); return }
                    lock.lock(); dst = freeURL(in: self.opts.outDir, base: base, ext: "jpg")
                    try? j.write(to: dst); lock.unlock()
                } else {
                    lock.lock(); dst = freeURL(in: self.opts.outDir, base: base, ext: ext == "jpeg" ? "jpg" : ext)
                    try? FileManager.default.copyItem(at: tmp, to: dst); lock.unlock()
                }
                if FileManager.default.fileExists(atPath: dst.path) { lock.lock(); done.append((i, dst)); lock.unlock() }
            }
        }
        group.notify(queue: .main) {
            for (_, url) in done.sorted(by: { $0.0 < $1.0 }) { print(url.path); self.saved.append(url) }
            self.finish()
        }
    }

    func windowWillClose(_ n: Notification) {
        if (n.object as? NSWindow) === pickerWindow && pickerWindow?.isVisible == false { return }
        finish()
    }

    func finish() { exitChild(saved.isEmpty ? 1 : 0) }
}

// MARK: - Start

/// Startat från en terminal får appen inte ta fokus (macOS 14+), och utan fokus fyller
/// Continuity Camera aldrig i menyn. Starta därför om oss själva via LaunchServices (`open`),
/// som aktiverar appen, och skicka barnets utskrift vidare.
func relaunchThroughLaunchServices(outDir: URL) -> Never {
    let bundle = Bundle.main.bundleURL
    guard bundle.pathExtension == "app" else { log("måste köras inifrån ClaudeDrop.app"); exit(2) }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("claude-drop-\(getpid())")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let out = tmp.appendingPathComponent("out"), err = tmp.appendingPathComponent("err")
    FileManager.default.createFile(atPath: out.path, contents: nil)
    FileManager.default.createFile(atPath: err.path, contents: nil)
    let code = tmp.appendingPathComponent("code")

    var args = Array(CommandLine.arguments.dropFirst())
    args += ["--till", outDir.path]                       // barnet startar med cwd = /
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-n", "-W", "--stdout", out.path, "--stderr", err.path,
                   "--env", "CLAUDE_DROP_CHILD=\(code.path)"]
        + ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("CLAUDE_DROP_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        + [bundle.path, "--args"] + args
    do { try p.run() } catch { log("kunde inte starta appen: \(error)"); exit(2) }
    p.waitUntilExit()
    if let e = try? String(contentsOf: err, encoding: .utf8), !e.isEmpty { FileHandle.standardError.write(e.data(using: .utf8)!) }
    if let o = try? String(contentsOf: out, encoding: .utf8) { print(o, terminator: "") }
    let status = Int32((try? String(contentsOf: code, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 1
    try? FileManager.default.removeItem(at: tmp)
    exit(status)
}

/// Barnet skriver sin exitkod till en fil, eftersom `open -W` inte för den vidare.
func exitChild(_ status: Int32) -> Never {
    fflush(stdout)
    if let path = ProcessInfo.processInfo.environment["CLAUDE_DROP_CHILD"] {
        try? "\(status)".write(toFile: path, atomically: true, encoding: .utf8)
    }
    exit(status)
}

let opts = parseArgs()
switch opts.mode {
case .airdrop(let minutes):
    runAirdrop(minutes: minutes, outDir: opts.outDir)
case .camera, .library:
    if ProcessInfo.processInfo.environment["CLAUDE_DROP_CHILD"] == nil { relaunchThroughLaunchServices(outDir: opts.outDir) }
    var scan = false, library = false
    if case .camera(let s) = opts.mode { scan = s } else { library = true }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = Controller(opts, scan: scan, library: library)
    app.delegate = controller
    app.run()
}
