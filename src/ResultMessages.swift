import Foundation

/// The converter and previously saved reports use English text. Only translate
/// known complete messages. Paths, external diagnostics and JSON stay intact.
enum ResultMessages {
    static func localized(_ raw: String) -> String {
        switch raw {
        case "Video settings require MP4, MOV, MKV or M4V.":
            return L("Video settings require MP4, MOV, MKV or M4V.")
        case "The output does not match the selected video settings. No file was saved.":
            return L("The output does not match the selected video settings. No file was saved.")
        case "HEVC encoding is unavailable. Choose H.264 or install FFmpeg with libx265.":
            return L("HEVC encoding is unavailable. Choose H.264 or install FFmpeg with libx265.")
        case "Sound was removed. Only the first video track was exported.":
            return L("Sound was removed. Only the first video track was exported.")
        case "HEVC video may require a compatible player.":
            return L("HEVC video may require a compatible player.")
        case "This PDF is encrypted. Choose an unprotected copy.":
            return L("This PDF is encrypted. Choose an unprotected copy.")
        case "This PDF is damaged or incomplete. Export a fresh copy.":
            return L("This PDF is damaged or incomplete. Export a fresh copy.")
        case "This PDF exceeds the page or file size limit.":
            return L("This PDF exceeds the page or file size limit.")
        case "These pages are too large to export as images.":
            return L("These pages are too large to export as images.")
        case "No selectable text was found. Try PNG or JPEG for scanned pages.":
            return L("No selectable text was found. Try PNG or JPEG for scanned pages.")
        case "Some pages have no selectable text. Export images to keep their appearance.":
            return L("Some pages have no selectable text. Export images to keep their appearance.")
        case "Choose a UTF-8 text file.":
            return L("Choose a UTF-8 text file.")
        case "This text is too long for PDF export.":
            return L("This text is too long for PDF export.")
        case "The PDF could not preserve all the text.":
            return L("The PDF could not preserve all the text.")
        case "The PDF output could not be verified.":
            return L("The PDF output could not be verified.")
        case "Install Poppler to convert PDFs.":
            return L("Install Poppler to convert PDFs.")
        case "Each PDF page is exported as a separate image at 144 dpi.":
            return L("Each PDF page is exported as a separate image at 144 dpi.")
        case "Text only. Layout, images and links may change.":
            return L("Text only. Layout, images and links may change.")
        // Conversion notes
        case "Already in the selected format; source retained without re-encoding.":
            return L("The file already matched the selected format. It was left in place without re-encoding.")
        case "Destination flattens transparency onto white.":
            return L("Transparent areas appear on a white background.")
        case "Multi-image source exported as numbered image files; keep the bundle together.":
            return L("Each image was saved as a numbered file. Keep the files together.")
        case "ICNS input uses the native macOS image representation; original icon size variants may be collapsed.":
            return L("macOS may combine several icon sizes when reading the ICNS file.")
        case "ICNS generated at standard macOS icon sizes; first source image is used.":
            return L("The first image was used to create the ICNS file at standard macOS icon sizes.")
        case "Media export uses the first video/audio stream; subtitles, attachments and extra tracks are not retained. Lossy formats re-encode.":
            return L("Only the first video and audio tracks are used. Subtitles, attachments and extra tracks are omitted. Lossy formats re-encode the media.")
        case "ALAC is Apple Lossless audio in an M4A container; the saved extension is .m4a.":
            return L("ALAC audio uses Apple Lossless compression in an M4A file with the .m4a extension.")
        case "GIF uses 12 fps and 640-pixel width, with no audio.":
            return L("The GIF is 640 pixels wide and plays at 12 frames per second without sound.")
        case "MXF uses 1080p25 MPEG-2 4:2:2 and 48 kHz PCM; check broadcast specifications separately.":
            return L("MXF uses 1080p25 MPEG-2 4:2:2 video and 48 kHz PCM audio. Check the broadcaster’s requirements.")
        case "Document conversion preserves content structure where supported; exact pagination, fonts and complex layouts may change. DRM-protected ebooks are unsupported.":
            return L("Document structure is preserved where possible. Pagination, fonts and complex layouts may change. Ebooks with DRM are unsupported.")
        case "External image references remain links; they were not downloaded.":
            return L("External images remain linked. No images were downloaded.")
        case "Configuration values and types were verified by a round trip. Comments, whitespace and key presentation are not retained.":
            return L("Values and data types were checked by reading the result back. Comments, spacing and key formatting are omitted.")
        case "WKT geometries use .attributes.json and .prj sidecars to retain attributes and CRS; keep them together.":
            return L("Keep the .attributes.json and .prj files with the WKT file to retain its attributes and coordinate reference system.")
        case "GPX represents points/tracks/routes in WGS84; extra fields use GPX extensions.":
            return L("GPX uses WGS84 for points, tracks and routes. Extra fields use GPX extensions.")
        case "Shapefile field names may shorten to 10 characters; nested types, dates and geometry types have legacy limits.":
            return L("Shapefile may shorten field names to 10 characters and restrict nested data, dates and geometry types.")
        case "KML/KMZ export vector features in WGS84; map styling, attachments and overlays may not survive.":
            return L("KML and KMZ export vector features in WGS84. Map styles, attachments and overlays may be lost.")

        // Recognition, conversion and saving
        case "Could not recognise a supported file format":
            return L("The file format could not be identified. Check that the file opens in its original app.")
        case "Select files; folders are not converted recursively":
            return L("Select the files inside the folder.")
        case "This SQLite database is not a GeoPackage":
            return L("This SQLite database is not a GeoPackage.")
        case "Conversion cancelled":
            return L("Conversion cancelled.")
        case "Engine output exceeded the safety limit":
            return L("The conversion tool returned more data than the safety limit allows.")
        case "This file was not ready for conversion. Review it again.":
            return L("This file was not ready for conversion. Review it again.")
        case "The reviewed file list does not match this selection. Add the files again.":
            return L("The reviewed file list does not match this selection. Add the files again.")
        case "A companion file changed. Select the source again.":
            return L("A companion file changed. Select the source again.")
        case "A companion must be a regular file beside the source.":
            return L("A companion must be a regular file beside the source.")
        case "Source changed after recognition; select it again":
            return L("The file changed after it was identified. Select it again.")
        case "Source changed during conversion. Select the file again.":
            return L("The file changed during conversion. Select it again.")
        case "Conversion produced no readable output":
            return L("The conversion produced no readable file.")
        case "Output changed during publication. Check the destination folder.":
            return L("The output changed while it was being saved. Check the destination folder.")
        case "Output is empty or contains unexpected symbolic links":
            return L("The output is empty or contains unexpected symbolic links.")
        case "Too many existing output names; choose another destination":
            return L("Too many files already use this name. Choose another destination folder.")
        case "A source folder is unavailable; choose a destination folder instead":
            return L("A source folder is unavailable. Choose a destination folder.")
        case "Output has no audio stream":
            return L("The converted file has no audio track.")
        case "Output has no video stream":
            return L("The converted file has no video track.")
        case "The video lost its audio track. No output was saved.":
            return L("The video lost its audio track. No output was saved.")
        case "The encoded video is less than half its original length. Check the source timestamps. No output was saved.":
            return L("The video was cut to less than half its original length. Check the source timestamps. No file was saved.")

        // Size estimates
        case "Choose one supported image and a lossy image format.":
            return L("Choose one image and a supported format with adjustable quality.")
        case "Image size estimate timed out.":
            return L("The image took too long to measure.")
        case "The image estimate produced no readable output.":
            return L("The temporary image could not be read.")
        case "Choose one supported video and a lossy video format.":
            return L("Select one supported video and a video format with lossy compression.")
        case "Choose a custom quality before estimating size.":
            return L("Choose a custom quality before estimating the file size.")
        case "The video duration could not be read.":
            return L("The video duration could not be read.")
        case "The source changed. Add it again and retry the estimate.":
            return L("The file changed. Add it again and retry the estimate.")
        case "A sample could not be read near its requested position.":
            return L("Part of the video could not be sampled at the requested position.")
        case "Size estimate cancelled":
            return L("Size estimate cancelled.")

        // Documents and data files
        case "Linked image is missing or outside the source folder; copy it beside the document":
            return L("A linked image is missing or outside the source folder. Copy it beside the document.")
        case "A linked image uses the internet. Save it locally and update the document link before creating a self-contained document.":
            return L("A linked image is online. Save it locally and update the link in the document.")
        case "Document image uses an unsupported remote resource":
            return L("An image in the document uses an unsupported remote resource.")
        case "Encrypted archives are unsupported":
            return L("Encrypted archives are unsupported.")
        case "Document/archive exceeds the 512 MiB safety limit":
            return L("The document or archive exceeds the 512 MiB safety limit.")
        case "Archive has too many entries":
            return L("The archive contains too many items.")
        case "Archive XML/text member exceeds the 64 MiB safety limit":
            return L("An XML or text file in this archive exceeds the 64 MiB safety limit.")
        case "Archive expansion exceeds the 512 MiB safety limit":
            return L("Unpacking this archive would exceed the 512 MiB safety limit.")
        case "GPX export lost features; output refused":
            return L("The GPX export lost geographic features. No file was saved.")
        case "Text document exceeds the 64 MiB safety limit":
            return L("The text file exceeds the 64 MiB safety limit.")
        case "WKT file has no geometries":
            return L("This WKT file contains no geometries.")
        case "Cannot preserve configuration data in TOML: TOML requires a table/dictionary at the root",
             "TOML requires a table/dictionary at the root":
            return L("TOML requires a table or dictionary at the top level.")
        case "Configuration keys must be strings":
            return L("Configuration keys must be text.")
        case "The destination changes data types; conversion was refused":
            return L("Conversion stopped because the chosen format would change the data types.")
        case "WKT has no CRS. Set the WKT input CRS in the app or use --source-crs EPSG:4326 (only if correct)":
            return L("This WKT file has no coordinate reference system. Enter the source system only if you know it.")
        case "Shapefile needs matching .shx and .dbf files in the same folder":
            return L("Keep the matching .shx and .dbf files in the same folder as the .shp file.")
        case "No nonempty vector layers found":
            return L("No vector layers containing data were found.")
        case "GPX supports points and tracks/routes; polygon geometry cannot be preserved":
            return L("GPX supports points, tracks and routes. It cannot preserve polygons.")

        default: return formattedMessage(raw)
        }
    }

    private static func formattedMessage(_ raw: String) -> String {
        // Never interpret text from a report as a format string.
        guard (16...2048).contains(raw.utf8.count) else { return raw }
        if let match = raw.wholeMatch(of: #/([A-Z0-9]+) uses a stereo mix of the ([0-9]+)-channel source\./#) {
            return L("The %@ file mixes the original %@ audio channels into stereo.", String(match.1), String(match.2))
        }
        if let match = raw.wholeMatch(of: #/Custom quality does not apply to ([A-Z0-9]+); its standard profile is used\./#) {
            return L("The %@ format uses its standard settings. Custom quality does not apply.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Custom quality ([0-9]+)/100 uses a ([0-9]+) kbps target audio bitrate at 48 kHz using the output format's channel layout\. Actual size varies with content and container overhead\. Higher quality cannot restore source detail\./#) {
            return L("Quality %@/100 targets %@ kb/s at 48 kHz using the output format’s channel layout. File size depends on the content and container. Higher quality cannot restore lost detail.", String(match.1), String(match.2))
        }
        if let match = raw.wholeMatch(of: #/Custom quality ([0-9]+)/100 uses the codec's video quality and audio bitrate controls\. Audio uses 48 kHz\. Output size depends on the content; higher quality cannot restore source detail\./#) {
            return L("Quality %@/100 adjusts video quality and audio bitrate. Audio uses 48 kHz. File size depends on the content. Higher quality cannot restore lost detail.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Custom quality ([0-9]+)/100 uses the codec's quality controls\. Output size depends on the content; 100 does not restore source detail or guarantee lossless output\./#) {
            return L("The encoder uses quality %@/100. File size depends on the content. Even 100 cannot restore lost detail or guarantee lossless output.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Missing or invalid ([A-Z0-9]+) file header/#) {
            return L("The %@ file header is missing or invalid.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Image format ([a-z0-9]+) is outside the configured set/#) {
            return L("The image format “%@” is unsupported.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Recognised ([a-z0-9_]+); no configured conversion profile for this format/#) {
            return L("UltraConvert recognised the format “%@” but cannot convert it.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/([a-z0-9-]+) exceeded the conversion time limit/#) {
            return L("%@ exceeded the conversion time limit.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Cannot preserve configuration data in (JSON|YAML|YML|PLIST|TOML): The destination changes data types; conversion was refused/#) {
            return L("Conversion to %@ stopped because it would change the data types.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Feature count changed during export \(([0-9]+) → ([0-9]+)\); output refused/#) {
            return L("The number of geographic features changed from %@ to %@. No file was saved.", String(match.1), String(match.2))
        }
        if let match = raw.wholeMatch(of: #/Duplicate configuration key: (.+)/#) {
            return L("A configuration key appears more than once: %@", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Cannot export to ([A-Z0-9]+) without a CRS\. Unknown layers: (.+)/#) {
            return L("Export to %@ requires a coordinate reference system for these layers: %@", String(match.1), String(match.2))
        }
        if let match = raw.wholeMatch(of: #/Missing bundled conversion tool: ([a-z0-9-]+)\. Replace the app with a complete download\./#) {
            return L("The app is missing %@. Download a complete copy of UltraConvert and replace the app.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Missing conversion tool: ([a-z0-9-]+)\. Run install\.py from the source repository\./#) {
            return L("The %@ tool is missing. Run install.py from the source repository.", String(match.1))
        }
        if let match = raw.wholeMatch(of: #/Cannot convert ([a-z]+) to ([A-Z0-9]+)/#),
           let group = FormatCatalog.groups.first(where: { $0.id == match.1 }) {
            return L("Cannot convert %@ to %@. The original was kept.", group.title, String(match.2))
        }
        return raw
    }
}
