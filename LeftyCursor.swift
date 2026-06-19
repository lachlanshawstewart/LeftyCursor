#!/usr/bin/env swift
//
//  LeftyCursor.swift
//  Flip macOS system cursors horizontally for left-handed users.
//  Uses CoreGraphics private APIs.
//

import AppKit
import CoreGraphics

// MARK: - Private CGS API declarations

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> UInt32

@_silgen_name("CGSRegisterCursorWithImages")
func CGSRegisterCursorWithImages(
    _ cid: UInt32,
    _ cursorName: UnsafePointer<CChar>,
    _ shown: Bool,
    _ moved: Bool,
    _ size: CGSize,
    _ hotSpot: CGPoint,
    _ frameCount: Int,
    _ frameDuration: CGFloat,
    _ images: CFArray,
    _ seed: UnsafeMutablePointer<Int32>
) -> CGError

@_silgen_name("CGSCurrentCursorSeed")
func CGSCurrentCursorSeed() -> Int32

// MARK: - Cursor definitions

struct CursorDef {
    let identifier: String
    let systemFolder: String?
    let isPointer: Bool
}

let cursorDefs: [CursorDef] = [
    // CoreGraphics named cursors
    CursorDef(identifier: "com.apple.coregraphics.Arrow",    systemFolder: nil,                    isPointer: true),
    CursorDef(identifier: "com.apple.coregraphics.ArrowS",   systemFolder: nil,                    isPointer: true),  // Tahoe alias
    CursorDef(identifier: "com.apple.coregraphics.Alias",    systemFolder: "makealias",            isPointer: true),
    CursorDef(identifier: "com.apple.coregraphics.Copy",     systemFolder: "copy",                 isPointer: true),
    CursorDef(identifier: "com.apple.coregraphics.Move",     systemFolder: "move",                 isPointer: true),
    CursorDef(identifier: "com.apple.coregraphics.ArrowCtx", systemFolder: nil,                    isPointer: true),
    CursorDef(identifier: "com.apple.coregraphics.Wait",     systemFolder: nil,                    isPointer: true),
    // Numbered cursors
    CursorDef(identifier: "com.apple.cursor.2",  systemFolder: nil,                      isPointer: true),   // Link
    CursorDef(identifier: "com.apple.cursor.3",  systemFolder: "notallowed",             isPointer: true),   // Forbidden
    CursorDef(identifier: "com.apple.cursor.4",  systemFolder: "busybutclickable",       isPointer: true),   // Busy
    CursorDef(identifier: "com.apple.cursor.5",  systemFolder: "copy",                   isPointer: true),   // Copy Drag
    CursorDef(identifier: "com.apple.cursor.11", systemFolder: "closedhand",             isPointer: true),   // Closed
    CursorDef(identifier: "com.apple.cursor.12", systemFolder: "openhand",               isPointer: true),   // Open
    CursorDef(identifier: "com.apple.cursor.13", systemFolder: "pointinghand",           isPointer: true),   // Pointing
    CursorDef(identifier: "com.apple.cursor.14", systemFolder: "countinguphand",         isPointer: true),   // Counting Up
    CursorDef(identifier: "com.apple.cursor.15", systemFolder: "countingdownhand",       isPointer: true),   // Counting Down
    CursorDef(identifier: "com.apple.cursor.16", systemFolder: "countingupandownhand",   isPointer: true),   // Counting Up/Down
    CursorDef(identifier: "com.apple.cursor.24", systemFolder: "contextualmenu",         isPointer: true),   // Ctx Menu
    CursorDef(identifier: "com.apple.cursor.25", systemFolder: "poof",                   isPointer: true),   // Poof
    CursorDef(identifier: "com.apple.cursor.40", systemFolder: "help",                   isPointer: true),   // Help
    CursorDef(identifier: "com.apple.cursor.42", systemFolder: "zoomin",                 isPointer: true),   // Zoom In
    CursorDef(identifier: "com.apple.cursor.43", systemFolder: "zoomout",                isPointer: true),   // Zoom Out
]

// MARK: - Image loading

let cursorsBasePath = "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/Resources/cursors"

struct CursorData {
    let images: [CGImage]
    let hotSpot: CGPoint
    let size: CGSize
    let frameCount: Int
    let frameDuration: CGFloat
}

func loadCursorFromPDF(folder: String) -> CursorData? {
    let pdfPath = "\(cursorsBasePath)/\(folder)/cursor.pdf"
    let infoPath = "\(cursorsBasePath)/\(folder)/info.plist"

    guard FileManager.default.fileExists(atPath: pdfPath),
          let infoData = try? Data(contentsOf: URL(fileURLWithPath: infoPath)),
          let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
          let pdfURL = CFURLCreateWithFileSystemPath(nil, pdfPath as CFString, .cfurlposixPathStyle, false),
          let provider = CGDataProvider(url: pdfURL),
          let pdf = CGPDFDocument(provider),
          let page = pdf.page(at: 1) else {
        return nil
    }

    let hotx = info["hotx"] as? Double ?? 0
    let hoty = info["hoty"] as? Double ?? 0
    let frames = info["frames"] as? Int ?? 1
    let delay = info["delay"] as? Double ?? 0

    let mediaBox = page.getBoxRect(.mediaBox)
    let baseWidth = Int(mediaBox.width)
    let baseHeight = Int(mediaBox.height)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    var images: [CGImage] = []
    for scale in [1, 2] {
        let pw = baseWidth * scale
        let ph = baseHeight * scale
        guard let ctx = CGContext(data: nil, width: pw, height: ph,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        ctx.drawPDFPage(page)
        if let img = ctx.makeImage() { images.append(img) }
    }

    guard !images.isEmpty else { return nil }
    return CursorData(images: images,
                      hotSpot: CGPoint(x: hotx, y: hoty),
                      size: CGSize(width: baseWidth, height: baseHeight),
                      frameCount: frames,
                      frameDuration: CGFloat(delay))
}

// MARK: - Load the Arrow cursor from Accessibility framework PNGs (real system cursor)

let accessibilityCursorsPath = "/System/Library/PrivateFrameworks/AccessibilitySupport.framework/Versions/A/Frameworks/AccessibilityFoundation.framework/Versions/A/Resources/Cursors-macOS16"

func loadSystemPointerPNG(index: Int) -> CGImage? {
    let path = "\(accessibilityCursorsPath)/default-pointer-\(index).png"
    guard let provider = CGDataProvider(url: URL(fileURLWithPath: path) as CFURL),
          let img = CGImage(pngDataProviderSource: provider, decode: nil,
                            shouldInterpolate: true, intent: .defaultIntent) else { return nil }
    return img
}

func makeArrowCursorData() -> CursorData {
    // default-pointer-0.png = 1x (28x40), default-pointer-1.png = 2x (56x80)
    var images: [CGImage] = []
    if let img1x = loadSystemPointerPNG(index: 0) { images.append(img1x) }
    if let img2x = loadSystemPointerPNG(index: 1) { images.append(img2x) }
    // Hotspot at top-left tip of the arrow (~3, 2 at 1x)
    return CursorData(images: images,
                      hotSpot: CGPoint(x: 3, y: 2),
                      size: CGSize(width: 28, height: 40),
                      frameCount: 1,
                      frameDuration: 0)
}

// MARK: - Flip

func flipImageHorizontally(_ image: CGImage) -> CGImage? {
    let w = image.width, h = image.height
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: w, height: h,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.translateBy(x: CGFloat(w), y: 0)
    ctx.scaleBy(x: -1, y: 1)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()
}

// MARK: - Register

func registerCursor(identifier: String, images: [CGImage], hotSpot: CGPoint,
                    size: CGSize, frameCount: Int, frameDuration: CGFloat) -> Bool {
    var seed: Int32 = 0
    let err = CGSRegisterCursorWithImages(
        CGSMainConnectionID(), identifier, true, true,
        size, hotSpot, frameCount, frameDuration,
        images as CFArray, &seed
    )
    return err == .success
}

// Force WindowServer to repaint the on-screen cursor from the latest registration.
// Without this, a re-registered cursor only appears after the cursor changes type,
// so toggling on/off looks like it did nothing until you hover something.
func forceCursorRedraw() {
    CGDisplayHideCursor(CGMainDisplayID())
    CGDisplayShowCursor(CGMainDisplayID())
}

// MARK: - Apply all

func applyLeftyCursors() -> Int {
    var ok = 0

    for def in cursorDefs {
        guard def.isPointer else { continue }

        // Load cursor data
        var data: CursorData?
        if let folder = def.systemFolder {
            data = loadCursorFromPDF(folder: folder)
        }
        // For Arrow and other cursors without filesystem paths, draw them
        if data == nil && def.identifier.contains("Arrow") {
            data = makeArrowCursorData()
        }

        guard let cursor = data else {
            print("  SKIP \(def.identifier)")
            continue
        }

        // Flip images
        let flipped = cursor.images.compactMap { flipImageHorizontally($0) }
        guard !flipped.isEmpty else {
            print("  FAIL \(def.identifier) — flip error")
            continue
        }

        // Mirror hotspot X
        let hs = CGPoint(x: cursor.size.width - cursor.hotSpot.x - 1, y: cursor.hotSpot.y)

        if registerCursor(identifier: def.identifier, images: flipped, hotSpot: hs,
                          size: cursor.size, frameCount: cursor.frameCount,
                          frameDuration: cursor.frameDuration) {
            print("  OK   \(def.identifier)")
            ok += 1
        } else {
            print("  FAIL \(def.identifier)")
        }
    }
    return ok
}

// MARK: - Restore (re-register with unflipped images)

func restoreCursors() {
    print("Restoring original cursors...")
    for def in cursorDefs {
        guard def.isPointer else { continue }

        var data: CursorData?
        if let folder = def.systemFolder {
            data = loadCursorFromPDF(folder: folder)
        }
        if data == nil && def.identifier.contains("Arrow") {
            data = makeArrowCursorData()
        }
        guard let cursor = data else { continue }

        let _ = registerCursor(identifier: def.identifier, images: cursor.images,
                               hotSpot: cursor.hotSpot, size: cursor.size,
                               frameCount: cursor.frameCount, frameDuration: cursor.frameDuration)
    }
    forceCursorRedraw()
    print("Cursors restored.")
}

// MARK: - Menu bar app

// Persisted on/off state. Defaults to ON (left-handed) the first time it runs.
let kEnabledKey = "leftyEnabled"

func leftyIsEnabled() -> Bool {
    if UserDefaults.standard.object(forKey: kEnabledKey) == nil { return true }
    return UserDefaults.standard.bool(forKey: kEnabledKey)
}

// Owns the flip state, re-applies when the system resets cursors, and restores on demand.
final class CursorController {
    private(set) var enabled: Bool = leftyIsEnabled()
    private var timer: Timer?
    private var lastSeed: Int32 = 0

    func start() { enabled ? turnOn() : turnOff() }
    func toggle() { enabled ? turnOff() : turnOn() }

    func turnOn() {
        enabled = true
        UserDefaults.standard.set(true, forKey: kEnabledKey)
        _ = applyLeftyCursors()
        forceCursorRedraw()
        lastSeed = CGSCurrentCursorSeed()
        startWatching()
    }

    func turnOff() {
        enabled = false
        UserDefaults.standard.set(false, forKey: kEnabledKey)
        stopWatching()
        restoreCursors()   // already forces a redraw
    }

    private func startWatching() {
        stopWatching()
        // Re-apply the flip whenever the system swaps the cursor set out from under us.
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, self.enabled else { return }
            let seed = CGSCurrentCursorSeed()
            if seed != self.lastSeed {
                _ = applyLeftyCursors()
                self.lastSeed = CGSCurrentCursorSeed()
            }
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = CursorController()
    var statusItem: NSStatusItem!
    let toggleItem = NSMenuItem(title: "Flip Cursor for Left Hand",
                                action: #selector(toggle), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "cursorarrow",
                                           accessibilityDescription: "LeftyCursor")

        let menu = NSMenu()
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit LeftyCursor",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        controller.start()
        updateUI()
    }

    @objc func toggle() {
        controller.toggle()
        updateUI()
    }

    func updateUI() {
        toggleItem.state = controller.enabled ? .on : .off
    }
}

// MARK: - Entry point

let args = CommandLine.arguments

if args.contains("--menubar") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)   // menu-bar only, no Dock icon
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}

if args.contains("--off") {
    UserDefaults.standard.set(false, forKey: kEnabledKey)
    restoreCursors()
    exit(0)
}

if args.contains("--on") {
    UserDefaults.standard.set(true, forKey: kEnabledKey)
    _ = applyLeftyCursors()
    forceCursorRedraw()
    exit(0)
}

if args.contains("--restore") {
    restoreCursors()
    exit(0)
}

if args.contains("--help") {
    print("""
    LeftyCursor — Flip macOS cursors for left-handed use

    Usage:
      leftycursor              Apply flipped cursors once
      leftycursor --menubar    Run as a menu-bar app with an on/off toggle
      leftycursor --on         Flip cursors and remember the choice
      leftycursor --off        Restore cursors and remember the choice
      leftycursor --daemon     Apply and keep re-applying when system resets them
      leftycursor --restore    Restore original cursor orientation
      leftycursor --help       Show this help
    """)
    exit(0)
}

print("LeftyCursor — Flipping pointer cursors for left-handed use")
print("")

let count = applyLeftyCursors()
print("")

if count > 0 {
    print("Applied \(count) flipped cursor(s).")

    if args.contains("--daemon") {
        print("Monitoring for cursor resets (Ctrl+C to stop)...")
        var lastSeed = CGSCurrentCursorSeed()

        signal(SIGINT) { _ in
            print("\nRestoring cursors before exit...")
            restoreCursors()
            exit(0)
        }

        while true {
            Thread.sleep(forTimeInterval: 1.0)
            let seed = CGSCurrentCursorSeed()
            if seed != lastSeed {
                print("Cursor reset detected, re-applying...")
                let _ = applyLeftyCursors()
                lastSeed = CGSCurrentCursorSeed()
            }
        }
    } else {
        print("Tip: run with --daemon to persist across cursor resets.")
    }
} else {
    print("No cursors were applied.")
}
