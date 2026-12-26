// Another program for the pasteboard's checks (check_macos.sh --only clipboard):
//
//   board NAME copy [text=T] [html=H] [file=PATH] [tiff] [mark=TYPE]
//   board NAME paste       prints "text=T html=H png=BYTES file=PATH private", what is there of it
//   board NAME release     ends the pasteboard
//
// NAME begins with `caney.check.`: the general pasteboard is refused.
import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2, arguments[0].hasPrefix("caney.check.") else {
  print("a pasteboard of the check's own is needed")
  exit(2)
}
let board = NSPasteboard(name: NSPasteboard.Name(arguments[0]))
let mark = "org.nspasteboard.ConcealedType"
switch arguments[1] {
case "copy":
  let item = NSPasteboardItem()
  for word in arguments.dropFirst(2) {
    let parts = word.split(separator: "=", maxSplits: 1).map(String.init)
    switch parts[0] {
    case "text": item.setString(parts[1], forType: .string)
    case "html": item.setString(parts[1], forType: .html)
    case "file": item.setString(URL(fileURLWithPath: parts[1]).absoluteString, forType: .fileURL)
    case "mark": item.setData(Data(), forType: NSPasteboard.PasteboardType(parts[1]))
    case "tiff":
      let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      item.setData(picture.tiffRepresentation!, forType: .tiff)
    default: exit(2)
    }
  }
  board.clearContents()
  exit(board.writeObjects([item]) ? 0 : 1)
case "paste":
  var found: [String] = []
  if let text = board.string(forType: .string) { found.append("text=\(text)") }
  if let html = board.string(forType: .html) { found.append("html=\(html)") }
  if let png = board.data(forType: .png) { found.append("png=\(png.count)") }
  if let file = board.string(forType: .fileURL), let url = URL(string: file) { found.append("file=\(url.path)") }
  if board.types?.contains(NSPasteboard.PasteboardType(mark)) == true { found.append("private") }
  print(found.joined(separator: " "))
case "release": board.releaseGlobally()
default: exit(2)
}
