import AppKit

struct FormatGroup {
    let id: String
    let title: String
    let symbol: String
    let formats: [String]
}

enum FormatCatalog {
    static let groups: [FormatGroup] = [
        .init(id: "audio", title: L("Audio"), symbol: "waveform", formats: ["mp3", "wav", "flac", "aac", "m4a", "ogg", "wma", "aiff", "alac", "opus", "ape", "wv"]),
        .init(id: "video", title: L("Video"), symbol: "film", formats: ["mp4", "mov", "webm", "mkv", "avi", "gif", "m4v", "3gp", "flv", "ts", "mts", "m2ts", "wmv", "ogv", "mpg", "mpeg", "mxf", "vob"]),
        .init(id: "image", title: L("Images"), symbol: "photo", formats: ["png", "jpg", "jpeg", "heic", "webp", "tiff", "bmp", "ico", "icns", "avif"]),
        .init(id: "document", title: L("Documents"), symbol: "doc.text", formats: ["docx", "odt", "rtf", "md", "html", "tex", "epub", "mobi", "azw3", "txt"]),
        .init(id: "geo", title: L("Geospatial"), symbol: "map", formats: ["geojson", "gpkg", "shp", "kml", "kmz", "gpx", "gml", "wkt"]),
        .init(id: "config", title: L("Structured data"), symbol: "curlybraces", formats: ["json", "yaml", "yml", "plist", "toml"]),
        .init(id: "pdf", title: "PDF", symbol: "doc.richtext", formats: ["pdf"])
    ]
    static let all = Set(groups.flatMap(\.formats))
    private static let aliases = ["jpeg": "jpg", "yml": "yaml", "mpeg": "mpg"]
    static func sameFormat(_ source: String, _ target: String) -> Bool {
        (aliases[source] ?? source) == (aliases[target] ?? target)
    }
    static let audioFormats = Set(groups.first { $0.id == "audio" }!.formats)

    static func targets(after format: String, hasAudio: Bool) -> Set<String> {
        guard let group = groups.first(where: { $0.formats.contains(format) }) else { return [] }
        if group.id == "pdf" { return ["png", "jpg", "jpeg", "txt"] }
        let targets = Set(group.formats)
        if group.id == "image" || format == "txt" { return targets.union(["pdf"]) }
        return group.id == "video" && format != "gif" && hasAudio ? targets.union(audioFormats) : targets
    }
    static func outputExtension(_ format: String) -> String { format == "alac" ? "m4a" : format }
    static func advice(_ format: String, surround: Bool = false, fromPDF: Bool = false) -> String {
        if fromPDF {
            let detail = format == "txt" ? L("Extract selectable text, including hidden text. Scans may need OCR.") : L("Save one image per page at 144 dpi. Multiple pages stay together in a folder.")
            return format.uppercased() + " · " + detail
        }
        let detail: String
        switch format {
        case "mp3": detail = L("Widely compatible audio. Smaller files with some quality loss.")
        case "wav", "aiff": detail = L("Uncompressed audio for editing. Usually larger files.")
        case "flac", "alac", "ape", "wv": detail = L("Lossless audio. Keeps the source's decoded audio quality; cannot restore detail already lost.")
        case "aac", "m4a": detail = L("Compact audio, useful with Apple devices. The output uses AAC compression.")
        case "opus", "ogg": detail = L("Compact compressed audio. Check the receiving app supports it.")
        case "wma": detail = L("Audio for Windows workflows. Check the receiving app's codec support.")
        case "png": detail = L("Lossless image with transparency support. Good for screenshots and graphics.")
        case "jpg", "jpeg": detail = L("Widely compatible photos. Some quality loss; transparency is not supported.")
        case "webp", "avif", "heic": detail = L("Compact modern images. Check support in the receiving app or website.")
        case "tiff": detail = L("Image format for editing and print workflows. Files may be large.")
        case "bmp": detail = L("Basic bitmap images for older workflows. Usually large files.")
        case "ico": detail = L("Windows icon file. Review the generated icon sizes.")
        case "icns": detail = L("macOS icon file with multiple image sizes.")
        case "mp4", "m4v": detail = L("Common video container for sharing. Conversion may change quality and file size.")
        case "mov": detail = L("QuickTime video container. Codec support varies between players.")
        case "webm", "ogv": detail = L("Video for compatible web players. Check the target browser or app.")
        case "mkv": detail = L("Flexible video container. Playback depends on the contained codecs.")
        case "gif": detail = L("Animation without audio. Limited colours; large clips may produce large files.")
        case "avi", "3gp", "flv", "wmv", "mpg", "mpeg", "vob": detail = L("Video for older devices or workflows. Check the recipient's required format.")
        case "ts", "mts", "m2ts", "mxf": detail = L("Video for camera, broadcast or transport workflows. Check codec and receiving-app requirements.")
        case "docx", "odt", "rtf": detail = L("Editable document. Review layout, fonts and formatting after conversion.")
        case "pdf": detail = L("Create one PDF per image file or plain text file.")
        case "txt": detail = L("Plain text without images or formatting.")
        case "md": detail = L("Markdown text for writing and version control. Complex document layout can change.")
        case "html": detail = L("Web document. Images and other companion files may be saved together.")
        case "tex": detail = L("LaTeX source for typesetting. UltraConvert does not execute TeX code.")
        case "epub": detail = L("Reflowable ebook. Review images and layout in an ebook reader.")
        case "mobi", "azw3": detail = L("Ebook for compatible Kindle workflows. Only unencrypted inputs are supported.")
        case "gpkg": detail = L("GeoPackage: a single-file geospatial database. Review layers and coordinate reference systems.")
        case "shp": detail = L("Shapefile with companion files. Keep the complete output folder together.")
        case "geojson", "kml", "kmz", "gpx", "gml", "wkt": detail = L("Geospatial data. Coordinate systems and geometry support matter; review the result.")
        case "json", "yaml", "yml", "plist", "toml": detail = L("Structured data. Values must be representable in the target format; comments and formatting can change.")
        default: return L("Choose a compatible format for the app that will open your result.")
        }
        let stereo = surround && ["mp3", "wma", "wmv", "mpg", "mpeg", "vob", "3gp"].contains(format)
        return (format == "alac" ? "ALAC (.m4a)" : format.uppercased()) + " · " + detail + (stereo ? L(" Surround audio will be mixed to stereo.") : "")
    }
    static func menu(target: AnyObject, action: Selector) -> NSMenu {
        let menu = NSMenu(title: L("Convert Here to"))
        for group in groups {
            let item = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: group.symbol, accessibilityDescription: nil)
            let submenu = NSMenu(title: group.title)
            for format in group.formats {
                let child = NSMenuItem(title: format.uppercased(), action: action, keyEquivalent: "")
                child.target = target; child.representedObject = format
                submenu.addItem(child)
            }
            item.submenu = submenu; menu.addItem(item)
        }
        return menu
    }
}
