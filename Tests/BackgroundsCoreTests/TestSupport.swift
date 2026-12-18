import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import BackgroundsCore

/// Writes a solid-color image. `gray` 0 = black, 1 = white.
func writeImage(_ url: URL, width: Int = 32, height: Int = 20, gray: CGFloat = 0, type: UTType = .png) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}

func tempDir() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("bgtest-" + UUID().uuidString)
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

/// bjarneo/Nord (2 black jpgs), bjarneo/Empty, tcballard/Rosé Thing (1 white png), plus folders that must be ignored.
func makeLibrary() -> URL {
    let root = tempDir()
    writeImage(root.appendingPathComponent("bjarneo/Nord/b-6k.jpg"), type: .jpeg)
    writeImage(root.appendingPathComponent("bjarneo/Nord/a-6k.jpg"), type: .jpeg)
    try! FileManager.default.createDirectory(at: root.appendingPathComponent("bjarneo/Empty"), withIntermediateDirectories: true)
    writeImage(root.appendingPathComponent("tcballard/Rosé Thing/01-x.png"), gray: 1)
    writeImage(root.appendingPathComponent("app/Sources/foo.png"))
    writeImage(root.appendingPathComponent("docs/sub/x.png"))
    writeImage(root.appendingPathComponent(".hidden/t/y.png"))
    return root
}

func fixtureMeta() -> MetaIndex { MetaIndex.load(from: fixtureURL("themes.json")) }
