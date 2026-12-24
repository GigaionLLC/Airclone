// What the picture script needs from the window server:
//   screen displays              every display: id, points, pixels, origin
//   screen mode ID W H SCALE     sets a mode of W x H points at SCALE pixels a point
//   screen main ID               makes it the main display, the one at 0,0
//   screen windows [NAME]        id, layer, x y w h, owner, title of what is on screen
//   screen dark on|off           the appearance of the system, title bars too
//   screen place NAME X Y W H    moves and resizes the front window of an app
import AppKit
import ApplicationServices
import CoreGraphics

let a = Array(CommandLine.arguments.dropFirst())
func die(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }

func ids() -> [CGDirectDisplayID] {
  var n: UInt32 = 0
  CGGetOnlineDisplayList(0, nil, &n)
  var l = [CGDirectDisplayID](repeating: 0, count: Int(n))
  CGGetOnlineDisplayList(n, &l, &n)
  return l
}
func modes(_ d: CGDirectDisplayID) -> [CGDisplayMode] {
  let o = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
  return (CGDisplayCopyAllDisplayModes(d, o) as? [CGDisplayMode]) ?? []
}

switch a.first ?? "" {
case "displays":
  for d in ids() {
    let b = CGDisplayBounds(d)
    let m = CGDisplayCopyDisplayMode(d)
    print("display \(d) main=\(CGDisplayIsMain(d)) at \(Int(b.minX)),\(Int(b.minY)) points \(Int(b.width))x\(Int(b.height)) pixels \(m?.pixelWidth ?? 0)x\(m?.pixelHeight ?? 0)")
    let all = Set(modes(d).map { "\($0.width)x\($0.height)" + ($0.pixelWidth > $0.width ? "@2" : "") })
    print("  modes: " + all.sorted().joined(separator: " "))
  }
case "mode":
  guard a.count == 5, let d = UInt32(a[1]), let w = Int(a[2]), let h = Int(a[3]), let s = Int(a[4]) else { die("mode ID W H SCALE") }
  guard let m = modes(d).first(where: { $0.width == w && $0.height == h && $0.pixelWidth == w * s }) else { die("no such mode") }
  var c: CGDisplayConfigRef?
  CGBeginDisplayConfiguration(&c)
  CGConfigureDisplayWithDisplayMode(c, d, m, nil)
  let e = CGCompleteDisplayConfiguration(c, .forSession)
  if e != .success { die("mode not set: \(e.rawValue)") }
case "main":
  guard a.count == 2, let d = UInt32(a[1]) else { die("main ID") }
  var c: CGDisplayConfigRef?
  CGBeginDisplayConfiguration(&c)
  CGConfigureDisplayOrigin(c, d, 0, 0)
  var x = Int32(CGDisplayBounds(d).width)
  for o in ids() where o != d {
    CGConfigureDisplayOrigin(c, o, x, 0)
    x += Int32(CGDisplayBounds(o).width)
  }
  let e = CGCompleteDisplayConfiguration(c, .forSession)
  if e != .success { die("main not set: \(e.rawValue)") }
case "windows":
  let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
  for w in l {
    let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
    if a.count > 1 && owner != a[1] { continue }
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    func n(_ k: String) -> Int { (b[k] as? NSNumber)?.intValue ?? 0 }
    print("\(w[kCGWindowNumber as String] ?? 0) \(w[kCGWindowLayer as String] ?? 0) \(n("X")) \(n("Y")) \(n("Width")) \(n("Height")) \(owner) | \(w[kCGWindowName as String] as? String ?? "")")
  }
case "place":
  guard a.count == 6, let x = Double(a[2]), let y = Double(a[3]), let w = Double(a[4]), let h = Double(a[5]) else { die("place NAME X Y W H") }
  guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == a[1] }) else { die("not running: \(a[1])") }
  app.activate(options: [])
  let ax = AXUIElementCreateApplication(app.processIdentifier)
  var v: CFTypeRef?
  var e = AXError.cannotComplete
  for _ in 0..<60 {  // it does not answer while it starts its engine
    e = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &v)
    if e == .success && !((v as? [AXUIElement]) ?? []).isEmpty { break }
    usleep(500_000)
  }
  guard e == .success, let win = (v as? [AXUIElement])?.first else { die("no window through accessibility: \(e.rawValue), trusted \(AXIsProcessTrusted())") }
  for _ in 0..<2 {  // the size may be cut to the display it stood on before
    var p = CGPoint(x: x, y: y), s = CGSize(width: w, height: h)
    AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
    AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!)
    usleep(300_000)
  }
case "dark":
  // Private, and the only way that asks nobody. Every app hears of it at once.
  guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
    let f = dlsym(lib, "SLSSetAppearanceThemeLegacy") else { die("cannot change the appearance") }
  unsafeBitCast(f, to: (@convention(c) (Bool) -> Void).self)(a.count > 1 && a[1] == "on")
  usleep(500_000)
default: die("displays | mode | main | windows | place")
}
