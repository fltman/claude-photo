// claude-photo — get photos from your iPhone straight into a project folder.
//
//   claude-photo [photo|scan] [--to DIR] [--many] [--timeout SEC]
//       Shows the Continuity Camera menu (Take Photo, Scan Documents, Add Sketch, plus
//       "Choose from photos …") at the mouse pointer. Photos are saved to DIR
//       (default ./photos) as JPEG, scans as PDF, sketches as PNG.
//   claude-photo pick [--to DIR]
//       Opens the Photos library picker (your iCloud photos) with multiple selection.
//   claude-photo airdrop [MINUTES] [--to DIR]
//       Collects images that arrived in ~/Downloads in the last MINUTES (default 15)
//       and converts HEIC to JPEG. The originals in Downloads are left alone.
//   claude-photo install | uninstall
//       Links ~/.local/bin/claude-photo to this app and installs the /photo skill for
//       Claude Code (~/.claude/skills/photo) from the copy inside the app.
//
// Swedish aliases: foto, skanna, välj, --till, --flera.
// Saved files are printed as absolute paths, one per line, on stdout.
// Exit code 0 = at least one image saved, 1 = cancelled / nothing found, 2 = error.
// CLAUDE_PHOTO_DEBUG=1 logs what happens in the menu to stderr.

import AppKit
import ImageIO
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Arguments

enum Mode { case camera(scan: Bool), library, airdrop(minutes: Double), install, uninstall }

struct Options {
    var mode: Mode = .camera(scan: false)
    var outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("photos")
    var multiple = false
    var timeout: TimeInterval = 300
}

let debug = ProcessInfo.processInfo.environment["CLAUDE_PHOTO_DEBUG"] != nil
func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
func debugLog(_ s: @autoclosure () -> String) { if debug { log(s()) } }

let usage = """
    claude-photo [photo|scan|pick] [--to DIR] [--many] [--timeout SEC]
    claude-photo airdrop [MINUTES] [--to DIR]
    claude-photo install | uninstall
    """

/// This executable with symlinks resolved, and the ClaudePhoto.app it lives in.
func ownExecutable() -> URL {
    (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
}
func ownBundle() -> URL {
    ownExecutable().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

func parseArgs() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "photo", "camera", "foto", "kamera": o.mode = .camera(scan: false)
        case "scan", "skanna": o.mode = .camera(scan: true)
        case "pick", "library", "välj", "valj", "bibliotek": o.mode = .library
        case "airdrop", "recent", "senaste":
            var minutes = 15.0
            if let n = args.first, let m = Double(n) { minutes = m; args.removeFirst() }
            o.mode = .airdrop(minutes: minutes)
        case "--to", "-o", "--till":
            guard !args.isEmpty else { log("\(a) needs a directory"); exit(2) }
            let p = (args.removeFirst() as NSString).expandingTildeInPath
            o.outDir = URL(fileURLWithPath: p, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        case "--many", "--flera": o.multiple = true
        case "--timeout":
            guard let n = args.first, let t = Double(n) else { log("--timeout needs seconds"); exit(2) }
            args.removeFirst(); o.timeout = t
        case "install": o.mode = .install
        case "uninstall": o.mode = .uninstall
        case "-h", "--help", "help": print(usage); exit(0)
        default: log("unknown argument: \(a)\n\(usage)"); exit(2)
        }
    }
    return o
}

// MARK: - Files

func stamp() -> String {
    let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}

/// A free path: name.ext, else name-2.ext, name-3.ext …
func freeURL(in dir: URL, base: String, ext: String) -> URL {
    var url = dir.appendingPathComponent("\(base).\(ext)")
    var n = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = dir.appendingPathComponent("\(base)-\(n).\(ext)"); n += 1
    }
    return url
}

/// Any image format (HEIC, TIFF, DNG …) → JPEG, keeping metadata and orientation.
func jpegData(from data: Data) -> Data? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let out = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImageFromSource(dst, src, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    return CGImageDestinationFinalize(dst) ? out as Data : nil
}

let convertToJPEG: Set<String> = ["heic", "heif", "tif", "tiff", "dng"]

func ensureDir(_ dir: URL) {
    do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    catch { log("cannot create \(dir.path): \(error.localizedDescription)"); exit(2) }
}

// MARK: - AirDrop mode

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

    if recent.isEmpty { log("No images in ~/Downloads from the last \(Int(minutes)) minutes."); exit(1) }
    ensureDir(outDir)
    var saved = 0
    for (url, _) in recent {
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        do {
            if convertToJPEG.contains(ext) {
                guard let d = try? Data(contentsOf: url), let j = jpegData(from: d) else { log("could not convert \(url.lastPathComponent)"); continue }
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

// MARK: - Install

let home = FileManager.default.homeDirectoryForCurrentUser
let binLink = home.appendingPathComponent(".local/bin/claude-photo")
let skillDir = home.appendingPathComponent(".claude/skills/photo")
let oldSkillDir = home.appendingPathComponent(".claude/skills/foto")   // the skill's name before 1.0

/// Removes the old /foto skill, but only if it is ours.
func removeOldSkill() throws {
    let file = oldSkillDir.appendingPathComponent("SKILL.md")
    if let text = try? String(contentsOf: file, encoding: .utf8), (text.contains("claude-photo") || text.contains("claude-drop")) {
        try FileManager.default.removeItem(at: oldSkillDir)
    }
}

/// Removes a file, directory or symlink (including a dangling one) if there is one.
func removeIfPresent(_ url: URL) throws {
    if (try? url.checkResourceIsReachable()) == true || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
        try FileManager.default.removeItem(at: url)
    }
}

func runInstall() -> Never {
    let exe = ownExecutable(), bundle = ownBundle()
    guard bundle.pathExtension == "app" else { log("run install from inside ClaudePhoto.app"); exit(2) }
    if bundle.path.contains("/AppTranslocation/") {
        log("macOS is running the app from a temporary copy. Move ClaudePhoto.app to Applications first, then run install again.")
        exit(2)
    }
    let skillSource = bundle.appendingPathComponent("Contents/Resources/skill/SKILL.md")
    guard FileManager.default.fileExists(atPath: skillSource.path) else { log("the skill is missing from the app: \(skillSource.path)"); exit(2) }
    do {
        try FileManager.default.createDirectory(at: binLink.deletingLastPathComponent(), withIntermediateDirectories: true)
        try removeIfPresent(binLink)
        try FileManager.default.createSymbolicLink(at: binLink, withDestinationURL: exe)

        if (try? FileManager.default.destinationOfSymbolicLink(atPath: skillDir.path)) != nil { try removeIfPresent(skillDir) }
        try FileManager.default.createDirectory(at: skillDir, withIntermediateDirectories: true)
        let skillFile = skillDir.appendingPathComponent("SKILL.md")
        try removeIfPresent(skillFile)
        try FileManager.default.copyItem(at: skillSource, to: skillFile)
        try removeOldSkill()
    } catch { log("install failed: \(error.localizedDescription)"); exit(2) }

    print("Installed:")
    print("  ~/.local/bin/claude-photo → \(exe.path)")
    print("  ~/.claude/skills/photo/SKILL.md (the /photo skill for Claude Code)")
    let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    if !path.contains(binLink.deletingLastPathComponent().path) {
        print("\nNote: ~/.local/bin is not on your PATH. Add this line to ~/.zshrc:\n  export PATH=\"$HOME/.local/bin:$PATH\"")
    }
    print("\nRestart Claude Code, then type /photo.")
    exit(0)
}

func runUninstall() -> Never {
    do {
        if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: binLink.path), dest.hasSuffix("/claude-photo") {
            try FileManager.default.removeItem(at: binLink); print("removed ~/.local/bin/claude-photo")
        }
        if (try? skillDir.checkResourceIsReachable()) == true || (try? FileManager.default.destinationOfSymbolicLink(atPath: skillDir.path)) != nil {
            try FileManager.default.removeItem(at: skillDir); print("removed ~/.claude/skills/photo")
        }
    } catch { log("uninstall failed: \(error.localizedDescription)"); exit(2) }
    print("Move ClaudePhoto.app to the Trash to finish.")
    exit(0)
}

// MARK: - Continuity Camera
//
// How the menu is made to work from a background app (none of this is documented):
//  1. The public route — a menu item with NSMenuItem.importFromDeviceIdentifier — is only
//     filled in when the item sits in the app's main menu, and an accessory app has none.
//     AppKit's private +[NSMenuItem standardImportFromDeviceMenuItem] builds the item instead.
//  2. The device items belong to SidecarUI's SidecarMenuController. They stay disabled until
//     it is told which responder receives the image (updateMenu:withEvent:withFlags:withResponder:).
//  3. Sidecar only enables them when that responder is a text insertion view, so the receiver
//     is an invisible NSTextView that takes the pasteboard before anything is inserted.
//  4. Clicking a device item in this hand-built context menu does not reach the phone. Each
//     item carries a SidecarServiceAction; calling invokeWithResponder: on it does.

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Receives the image from the phone through the services mechanism (see 3 above).
final class Receiver: NSTextView {
    var onReceive: ((NSPasteboard) -> Bool)?
    var onCancel: (() -> Void)?

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        if let r = returnType, NSImage.imageTypes.contains(r.rawValue) { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool { onReceive?(pboard) ?? false }
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool { onReceive?(pboard) ?? false }
    override func insertText(_ string: Any, replacementRange: NSRange) {}      // ignore typing
    override func cancelOperation(_ sender: Any?) { onCancel?() }              // Esc
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, PHPickerViewControllerDelegate {
    let opts: Options
    let scanFirst: Bool
    let startInLibrary: Bool
    var panel: KeyPanel!
    var receiver: Receiver!
    var label: NSTextField!
    var pickerWindow: NSWindow?
    var saved: [URL] = []

    var pickItem: NSMenuItem?
    var cancelItem: NSMenuItem?
    var chosen: NSMenuItem?          // item whose action was sent
    var lastHighlight: NSMenuItem?   // last highlighted item (not reset when the menu closes)
    var timer: Timer?
    var begun = false

    init(_ o: Options, scan: Bool, library: Bool) { opts = o; scanFirst = scan; startInLibrary = library }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.registerServicesMenuSendTypes([], returnTypes: NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) })

        let size = NSSize(width: 300, height: 64)
        let mouse = NSEvent.mouseLocation
        panel = KeyPanel(contentRect: NSRect(x: mouse.x - 20, y: mouse.y - size.height, width: size.width, height: size.height),
                         styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        panel.title = "Claude Photo → \(opts.outDir.deletingLastPathComponent().lastPathComponent)/\(opts.outDir.lastPathComponent)"
        panel.level = .floating
        panel.delegate = self
        panel.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        receiver = Receiver(frame: NSRect(x: 0, y: 0, width: 4, height: 4))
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
        // Activation is asynchronous; start when it arrives, with a fallback.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.begin() }
    }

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

    // MARK: Menu

    func showMenu() {
        timer?.invalidate()
        let menu = NSMenu()
        menu.delegate = self
        let importItem = Controller.importFromDeviceItem()
        importItem.submenu?.delegate = self
        menu.addItem(importItem)
        menu.addItem(.separator())
        let pick = NSMenuItem(title: "Choose from photos …", action: #selector(menuChoice(_:)), keyEquivalent: "")
        pick.target = self
        menu.addItem(pick)
        pickItem = pick
        menu.addItem(.separator())
        let cancel = NSMenuItem(title: saved.isEmpty ? "Cancel" : "Done (\(saved.count) saved)", action: #selector(menuChoice(_:)), keyEquivalent: "")
        cancel.target = self
        menu.addItem(cancel)
        cancelItem = cancel

        chosen = nil
        lastHighlight = nil
        label.stringValue = "Choose in the menu …"
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didSendActionNotification, object: nil, queue: nil) { [weak self] n in
            if let item = n.userInfo?["MenuItem"] as? NSMenuItem { self?.chosen = item }
        }

        // Shown as a context menu for the invisible receiver.
        let content = panel.contentView!
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 8, y: content.bounds.height - 8),
                                       modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        Controller.bindContinuity(menu: menu, event: event, responder: receiver)
        if let event {
            NSMenu.popUpContextMenu(menu, with: event, for: receiver)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: content.bounds.height), in: content)
        }

        // The menu has closed; its action may be sent just after. Decide on the next turn.
        DispatchQueue.main.async {
            NotificationCenter.default.removeObserver(observer)
            self.afterMenu()
        }
    }

    func afterMenu() {
        let continuity = NSSelectorFromString("importFromDevice:")
        let item = chosen ?? (lastHighlight?.action == continuity ? lastHighlight : nil)
        debugLog("chosen: \(chosen?.title ?? "-"), last highlighted: \(lastHighlight?.title ?? "-")")
        guard let item, item !== cancelItem else { finish(); return }
        if item === pickItem { showPicker(); return }

        if chosen == nil {   // see 4 above
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(receiver)
            let invoke = NSSelectorFromString("invokeWithResponder:")
            guard let service = item.representedObject as? NSObject, service.responds(to: invoke) else {
                log("could not start '\(item.title)'"); finish(); return
            }
            typealias Fn = @convention(c) (NSObject, Selector, NSResponder) -> Void
            unsafeBitCast(service.method(for: invoke), to: Fn.self)(service, invoke, receiver)
            debugLog("invoked '\(item.title)'")
        }
        label.stringValue = "Take the photo on your phone … (Esc cancels)"
        timer = Timer.scheduledTimer(withTimeInterval: opts.timeout, repeats: false) { [weak self] _ in
            log("No image within \(Int(self?.opts.timeout ?? 0)) s.")
            self?.finish()
        }
    }

    /// See 1 above. Falls back to the public identifier if the private factory disappears.
    static func importFromDeviceItem() -> NSMenuItem {
        let sel = NSSelectorFromString("standardImportFromDeviceMenuItem")
        if NSMenuItem.responds(to: sel), let item = NSMenuItem.perform(sel)?.takeUnretainedValue() as? NSMenuItem {
            return item
        }
        let item = NSMenuItem(title: "Import from iPhone or iPad", action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        return item
    }

    /// See 2 above.
    static func bindContinuity(menu: NSMenu, event: NSEvent?, responder: NSResponder) {
        guard let cls = NSClassFromString("SidecarMenuController") as? NSObject.Type else { return }
        let shared = NSSelectorFromString("sharedController")
        guard cls.responds(to: shared), let ctl = cls.perform(shared)?.takeUnretainedValue() as? NSObject else { return }
        let sel = NSSelectorFromString("updateMenu:withEvent:withFlags:withResponder:")
        guard ctl.responds(to: sel) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, NSMenu, NSEvent?, UInt, NSResponder?) -> Void
        unsafeBitCast(ctl.method(for: sel), to: Fn.self)(ctl, sel, menu, event, 0, responder)
    }

    @objc func menuChoice(_ sender: NSMenuItem) { chosen = sender }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu.items.contains(where: { $0.submenu != nil }) else { return }
        let devices = menu.items.compactMap(\.submenu).flatMap(\.items)
            .filter { $0.action == NSSelectorFromString("importFromDevice:") }
        if devices.isEmpty {
            log("No iPhone or iPad found. Both devices need the same Apple Account, with Wi-Fi and Bluetooth on.")
        }
        debugLog("device items: \(devices.map(\.title)), active=\(NSApp.isActive), first responder=\(String(describing: NSApp.keyWindow?.firstResponder))")
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) { if let item { lastHighlight = item } }

    // MARK: Receiving

    func receive(_ pb: NSPasteboard) -> Bool {
        timer?.invalidate()
        let types = pb.types ?? []
        debugLog("received: \(types.map(\.rawValue).joined(separator: ", "))")
        ensureDir(opts.outDir)

        let jpeg = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
        let heic = NSPasteboard.PasteboardType(UTType.heic.identifier)
        var result: (data: Data, prefix: String, ext: String)?

        if scanFirst || !types.contains(jpeg), types.contains(.pdf), let d = pb.data(forType: .pdf) {
            result = (d, "scan", "pdf")
        } else if let d = pb.data(forType: jpeg) {
            result = (d, "photo", "jpg")
        } else if let d = pb.data(forType: .png) {
            result = (d, "sketch", "png")                      // sketches are often transparent
        } else {
            for t in [heic, .tiff] {
                if let d = pb.data(forType: t), let j = jpegData(from: d) { result = (j, "photo", "jpg"); break }
            }
        }
        if result == nil, let d = pb.data(forType: .pdf) { result = (d, "scan", "pdf") }

        guard let result else { log("unknown image format: \(types.map(\.rawValue))"); return false }
        let url = freeURL(in: opts.outDir, base: "\(result.prefix)-\(stamp())", ext: result.ext)
        do { try result.data.write(to: url) } catch { log("could not save: \(error.localizedDescription)"); return false }
        print(url.path); fflush(stdout)
        saved.append(url)

        DispatchQueue.main.async {
            if self.opts.multiple { self.showMenu() } else { self.finish() }
        }
        return true
    }

    // MARK: Photos picker

    func showPicker() {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 0                                // unlimited
        config.preferredAssetRepresentationMode = .compatible   // HEIC arrives as JPEG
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
                guard let tmp else { log("could not load image \(i + 1): \(err?.localizedDescription ?? "unknown error")"); return }
                let base = p.suggestedName.map { ($0 as NSString).deletingPathExtension } ?? "image-\(stamp())-\(i + 1)"
                let ext = tmp.pathExtension.lowercased()
                lock.lock(); defer { lock.unlock() }
                let dst: URL
                if convertToJPEG.contains(ext) || ext.isEmpty {
                    guard let d = try? Data(contentsOf: tmp), let j = jpegData(from: d) else { log("could not convert \(base)"); return }
                    dst = freeURL(in: self.opts.outDir, base: base, ext: "jpg")
                    try? j.write(to: dst)
                } else {
                    dst = freeURL(in: self.opts.outDir, base: base, ext: ext == "jpeg" ? "jpg" : ext)
                    try? FileManager.default.copyItem(at: tmp, to: dst)
                }
                if FileManager.default.fileExists(atPath: dst.path) { done.append((i, dst)) }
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

/// Launched from a terminal, the app is not allowed to take focus (macOS 14+), and without focus
/// Continuity Camera never fills in its menu. So relaunch through LaunchServices (`open`), which
/// activates the app, and pass the child's output through.
func relaunchThroughLaunchServices(outDir: URL) -> Never {
    let bundle = ownBundle()   // through symlinks such as ~/.local/bin/claude-photo
    guard bundle.pathExtension == "app" else { log("must be run from inside ClaudePhoto.app (found \(bundle.path))"); exit(2) }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("claude-photo-\(getpid())")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let out = tmp.appendingPathComponent("out"), err = tmp.appendingPathComponent("err")
    let code = tmp.appendingPathComponent("code")
    FileManager.default.createFile(atPath: out.path, contents: nil)
    FileManager.default.createFile(atPath: err.path, contents: nil)

    let args = Array(CommandLine.arguments.dropFirst()) + ["--to", outDir.path]   // the child starts in /
    let env = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("CLAUDE_PHOTO_") }
        .flatMap { ["--env", "\($0.key)=\($0.value)"] }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-n", "-W", "--stdout", out.path, "--stderr", err.path, "--env", "CLAUDE_PHOTO_CHILD=\(code.path)"]
        + env + [bundle.path, "--args"] + args
    do { try p.run() } catch { log("could not launch the app: \(error)"); exit(2) }
    p.waitUntilExit()

    if let e = try? String(contentsOf: err, encoding: .utf8), !e.isEmpty { FileHandle.standardError.write(e.data(using: .utf8)!) }
    if let o = try? String(contentsOf: out, encoding: .utf8) { print(o, terminator: "") }
    let status = Int32((try? String(contentsOf: code, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 1
    try? FileManager.default.removeItem(at: tmp)
    exit(status)
}

/// The child writes its exit code to a file, since `open -W` does not pass it on.
func exitChild(_ status: Int32) -> Never {
    fflush(stdout)
    if let path = ProcessInfo.processInfo.environment["CLAUDE_PHOTO_CHILD"] {
        try? "\(status)".write(toFile: path, atomically: true, encoding: .utf8)
    }
    exit(status)
}

let opts = parseArgs()
switch opts.mode {
case .airdrop(let minutes):
    runAirdrop(minutes: minutes, outDir: opts.outDir)
case .install:
    runInstall()
case .uninstall:
    runUninstall()
case .camera, .library:
    if ProcessInfo.processInfo.environment["CLAUDE_PHOTO_CHILD"] == nil { relaunchThroughLaunchServices(outDir: opts.outDir) }
    var scan = false
    if case .camera(let s) = opts.mode { scan = s }
    let library: Bool
    if case .library = opts.mode { library = true } else { library = false }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = Controller(opts, scan: scan, library: library)
    app.delegate = controller
    app.run()
}
