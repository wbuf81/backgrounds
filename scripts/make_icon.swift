// Builds the app icon set from Resources/AppIcon-source.png: trims the artwork to its tile, then cuts it to the macOS icon shape and margins.
// Usage: swift make_icon.swift <source.png> <out.iconset dir>
import AppKit
import SwiftUI
let a = CommandLine.arguments
let src = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let W = src.width, H = src.height
// find the tile: bounding box of non-white pixels
let cs = CGColorSpaceCreateDeviceRGB()
let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W*4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.draw(src, in: CGRect(x: 0, y: 0, width: W, height: H))
let p = c.data!.bindMemory(to: UInt8.self, capacity: W*H*4)
var x0 = W, x1 = 0, y0 = H, y1 = 0
for y in 0..<H { for x in 0..<W { let i = (y*W+x)*4
  if Int(p[i]) + Int(p[i+1]) + Int(p[i+2]) < 600 { x0 = min(x0,x); x1 = max(x1,x); y0 = min(y0,y); y1 = max(y1,y) } } }
print("tile", x0, x1, y0, y1)
let inset = 6
let crop = src.cropping(to: CGRect(x: x0+inset, y: (H-1-y1)+inset, width: x1-x0-2*inset, height: y1-y0-2*inset))!
func render(_ size: Int, _ out: String) {
  let s = CGFloat(size)
  let g = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  g.interpolationQuality = .high
  let r = CGRect(x: s*100/1024, y: s*100/1024, width: s*824/1024, height: s*824/1024)
  g.addPath(RoundedRectangle(cornerRadius: s*185.4/1024, style: .continuous).path(in: r).cgPath)
  g.clip()
  g.draw(crop, in: r)
  let rep = NSBitmapImageRep(cgImage: g.makeImage()!)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}
let dir = a[2]
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
  render(px, "\(dir)/icon_\(n).png")
}
