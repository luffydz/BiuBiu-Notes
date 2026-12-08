import AppKit

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/biubiu便签.app"
let out = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/tmp/appicon.png"
let icon = NSWorkspace.shared.icon(forFile: path)
icon.size = NSSize(width: 512, height: 512)
guard let tiff = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    print("FAIL")
    exit(1)
}
try png.write(to: URL(fileURLWithPath: out))
print("OK -> \(out)")
