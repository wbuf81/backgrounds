// Screenshot the Backgrounds main window: swift winshot.swift <out.png>
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
func width(_ w: [String: Any]) -> CGFloat { (w[kCGWindowBounds as String] as? [String: CGFloat])?["Width"] ?? 0 }
// The main window is the widest Backgrounds window (Settings/About are smaller).
guard let w = list.filter({ ($0[kCGWindowOwnerName as String] as? String) == "Backgrounds"
    && ($0[kCGWindowLayer as String] as? Int) == 0 }).max(by: { width($0) < width($1) }),
    let id = w[kCGWindowNumber as String] as? Int else {
    print("no window"); exit(1)
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
p.arguments = ["-x", "-o", "-l", "\(id)", CommandLine.arguments[1]]
try! p.run(); p.waitUntilExit()
