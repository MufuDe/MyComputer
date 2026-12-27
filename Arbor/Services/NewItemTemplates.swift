import AppKit
import UniformTypeIdentifiers

/// One entry in Explorer's "New ▸" menu: built-in types, installed-app documents, or user templates.
struct NewItemTemplate: Hashable {
    enum Source: Hashable {
        case emptyText
        case rtf
        case markdown
        case shellScript
        case emptyZip
        case officeDocx
        case officeXlsx
        case officePptx
        case odfText
        case odfSpreadsheet
        case odfPresentation
        case userFile(URL)
    }

    let id: String
    let title: String
    let defaultBaseName: String
    let fileExtension: String
    let source: Source
    let appBundleID: String?
}

/// Discovers "New ▸" document types strictly from installed macOS apps and the user's Templates folder,
/// recreating Windows Explorer's ShellNew menu without showing entries for apps that aren't installed.
enum NewItemTemplates {
    /// User-customizable templates folder: drop any file here to add it to "New ▸".
    static var templatesFolderURL: URL {
        FileManager.default.realHomeDirectory
            .appendingPathComponent("Library/Application Support/Arbor/Templates", isDirectory: true)
    }

    static func availableTemplates(
        isAppInstalled: (String) -> Bool = defaultIsAppInstalled
    ) -> [NewItemTemplate] {
        var result: [NewItemTemplate] = []

        // Microsoft Office — each entry appears only when that exact Microsoft app is installed.
        let hasWord = isAppInstalled("com.microsoft.Word")
        let hasExcel = isAppInstalled("com.microsoft.Excel")
        let hasPowerPoint = isAppInstalled("com.microsoft.Powerpoint")

        if hasWord {
            result.append(NewItemTemplate(
                id: "docx",
                title: String(localized: "Microsoft Word Document"),
                defaultBaseName: String(localized: "New Microsoft Word Document"),
                fileExtension: "docx",
                source: .officeDocx,
                appBundleID: "com.microsoft.Word"
            ))
        }
        if hasExcel {
            result.append(NewItemTemplate(
                id: "xlsx",
                title: String(localized: "Microsoft Excel Worksheet"),
                defaultBaseName: String(localized: "New Microsoft Excel Worksheet"),
                fileExtension: "xlsx",
                source: .officeXlsx,
                appBundleID: "com.microsoft.Excel"
            ))
        }
        if hasPowerPoint {
            result.append(NewItemTemplate(
                id: "pptx",
                title: String(localized: "Microsoft PowerPoint Presentation"),
                defaultBaseName: String(localized: "New Microsoft PowerPoint Presentation"),
                fileExtension: "pptx",
                source: .officePptx,
                appBundleID: "com.microsoft.Powerpoint"
            ))
        }

        // WPS Office — shown only when installed (for formats not already covered by Microsoft Office).
        if isAppInstalled("com.kingsoft.wpsoffice.mac") {
            if !hasWord {
                result.append(NewItemTemplate(
                    id: "wps-docx",
                    title: String(localized: "WPS Writer Document"),
                    defaultBaseName: String(localized: "New Document"),
                    fileExtension: "docx",
                    source: .officeDocx,
                    appBundleID: "com.kingsoft.wpsoffice.mac"
                ))
            }
            if !hasExcel {
                result.append(NewItemTemplate(
                    id: "wps-xlsx",
                    title: String(localized: "WPS Spreadsheets"),
                    defaultBaseName: String(localized: "New Worksheet"),
                    fileExtension: "xlsx",
                    source: .officeXlsx,
                    appBundleID: "com.kingsoft.wpsoffice.mac"
                ))
            }
            if !hasPowerPoint {
                result.append(NewItemTemplate(
                    id: "wps-pptx",
                    title: String(localized: "WPS Presentation"),
                    defaultBaseName: String(localized: "New Presentation"),
                    fileExtension: "pptx",
                    source: .officePptx,
                    appBundleID: "com.kingsoft.wpsoffice.mac"
                ))
            }
        }

        // LibreOffice — OpenDocument formats shown only when LibreOffice is installed.
        if isAppInstalled("org.libreoffice.script") {
            result.append(NewItemTemplate(
                id: "odt",
                title: String(localized: "OpenDocument Text"),
                defaultBaseName: String(localized: "New OpenDocument Text"),
                fileExtension: "odt",
                source: .odfText,
                appBundleID: "org.libreoffice.script"
            ))
            result.append(NewItemTemplate(
                id: "ods",
                title: String(localized: "OpenDocument Spreadsheet"),
                defaultBaseName: String(localized: "New OpenDocument Spreadsheet"),
                fileExtension: "ods",
                source: .odfSpreadsheet,
                appBundleID: "org.libreoffice.script"
            ))
            result.append(NewItemTemplate(
                id: "odp",
                title: String(localized: "OpenDocument Presentation"),
                defaultBaseName: String(localized: "New OpenDocument Presentation"),
                fileExtension: "odp",
                source: .odfPresentation,
                appBundleID: "org.libreoffice.script"
            ))
        }

        // Built-in plain-text, script, Markdown, RTF, and ZIP formats are always available.
        result.append(NewItemTemplate(
            id: "txt",
            title: String(localized: "Text Document"),
            defaultBaseName: String(localized: "New Text Document"),
            fileExtension: "txt",
            source: .emptyText,
            appBundleID: nil
        ))
        result.append(NewItemTemplate(
            id: "md",
            title: String(localized: "Markdown Document"),
            defaultBaseName: String(localized: "New Markdown Document"),
            fileExtension: "md",
            source: .markdown,
            appBundleID: nil
        ))
        result.append(NewItemTemplate(
            id: "rtf",
            title: String(localized: "Rich Text Document"),
            defaultBaseName: String(localized: "New Rich Text Document"),
            fileExtension: "rtf",
            source: .rtf,
            appBundleID: nil
        ))
        result.append(NewItemTemplate(
            id: "sh",
            title: String(localized: "Shell Script (.sh)"),
            defaultBaseName: String(localized: "New Script"),
            fileExtension: "sh",
            source: .shellScript,
            appBundleID: nil
        ))
        result.append(NewItemTemplate(
            id: "zip",
            title: String(localized: "Compressed (zipped) Folder"),
            defaultBaseName: String(localized: "New Compressed Folder"),
            fileExtension: "zip",
            source: .emptyZip,
            appBundleID: nil
        ))

        // User templates from ~/Library/Application Support/Arbor/Templates
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: templatesFolderURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for file in files.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                let ext = file.pathExtension
                let base = file.deletingPathExtension().lastPathComponent
                result.append(NewItemTemplate(
                    id: "user:\(file.pathKey)",
                    title: base,
                    defaultBaseName: base,
                    fileExtension: ext,
                    source: .userFile(file),
                    appBundleID: nil
                ))
            }
        }
        return result
    }

    static func defaultIsAppInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    static func icon(for template: NewItemTemplate) -> NSImage {
        if case .userFile(let url) = template.source {
            return IconCache.icon(for: url).menuSized
        }
        if let bundleID = template.appBundleID,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path).menuSized
        }
        if let type = UTType(filenameExtension: template.fileExtension) {
            return NSWorkspace.shared.icon(for: type).menuSized
        }
        return NSWorkspace.shared.icon(for: .data).menuSized
    }

    /// Creates a new file from `template` in `folder` and returns its URL.
    static func create(_ template: NewItemTemplate, in folder: URL) throws -> URL {
        let fm = FileManager.default
        let ext: String? = template.fileExtension.isEmpty ? nil : template.fileExtension
        let name = NameGenerator.uniqueName(base: template.defaultBaseName, ext: ext) {
            fm.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
        let destination = folder.appendingPathComponent(name)

        switch template.source {
        case .emptyText:
            try Data().write(to: destination)
        case .rtf:
            let rtf = "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs24 }"
            try Data(rtf.utf8).write(to: destination)
        case .markdown:
            try Data("# \(template.defaultBaseName)\n\n".utf8).write(to: destination)
        case .shellScript:
            try Data("#!/bin/zsh\n\n".utf8).write(to: destination)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        case .emptyZip:
            // Valid empty ZIP archive (End of Central Directory record: PK\x05\x06 + 18 zero bytes).
            let emptyZip = Data([0x50, 0x4B, 0x05, 0x06] + Array(repeating: UInt8(0), count: 18))
            try emptyZip.write(to: destination)
        case .officeDocx:
            try writeZipPackage(entries: minimalDocxEntries, to: destination)
        case .officeXlsx:
            try writeZipPackage(entries: minimalXlsxEntries, to: destination)
        case .officePptx:
            try writeZipPackage(entries: minimalPptxEntries, to: destination)
        case .odfText:
            try writeZipPackage(entries: minimalOdfEntries(mime: "application/vnd.oasis.opendocument.text", bodyTag: "office:text"), to: destination)
        case .odfSpreadsheet:
            try writeZipPackage(entries: minimalOdfEntries(mime: "application/vnd.oasis.opendocument.spreadsheet", bodyTag: "office:spreadsheet"), to: destination)
        case .odfPresentation:
            try writeZipPackage(entries: minimalOdfEntries(mime: "application/vnd.oasis.opendocument.presentation", bodyTag: "office:presentation"), to: destination)
        case .userFile(let source):
            try fm.copyItem(at: source, to: destination)
        }
        return destination
    }

    private static func writeZipPackage(entries: [(String, String)], to destination: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("arbor-doc-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        for (relPath, xml) in entries {
            let fileURL = staging.appendingPathComponent(relPath)
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: fileURL)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = staging
        // Office packages hold only files, so no entries for the folders (-D) or Mac attributes (-X).
        process.arguments = ["-q", "-r", "-D", "-X", destination.path, "."]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func minimalOdfEntries(mime: String, bodyTag: String) -> [(String, String)] {
        let manifest = """
        <?xml version="1.0" encoding="UTF-8"?>
        <manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">
          <manifest:file-entry manifest:full-path="/" manifest:media-type="\(mime)"/>
          <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
        </manifest:manifest>
        """
        let content = """
        <?xml version="1.0" encoding="UTF-8"?>
        <office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" office:version="1.2">
          <office:body><\(bodyTag)/></office:body>
        </office:document-content>
        """
        return [
            ("mimetype", mime),
            ("META-INF/manifest.xml", manifest),
            ("content.xml", content),
        ]
    }

    private static let minimalDocxEntries: [(String, String)] = [
        ("[Content_Types].xml",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#),
        ("_rels/.rels",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#),
        ("word/document.xml",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p/></w:body></w:document>"#),
    ]

    private static let minimalXlsxEntries: [(String, String)] = [
        ("[Content_Types].xml",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>"#),
        ("_rels/.rels",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#),
        ("xl/workbook.xml",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>"#),
        ("xl/_rels/workbook.xml.rels",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>"#),
        ("xl/worksheets/sheet1.xml",
         #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/></worksheet>"#),
    ]

    /// The smallest presentation PowerPoint accepts without repairing it: a title slide, and the layout,
    /// slide master and theme every slide must be based on.
    private static let minimalPptxEntries: [(String, String)] = {
        let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
        let main = "application/vnd.openxmlformats-officedocument"
        let schema = "http://schemas.openxmlformats.org"
        let namespaces = "xmlns:a=\"\(schema)/drawingml/2006/main\" xmlns:r=\"\(schema)/officeDocument/2006/relationships\" xmlns:p=\"\(schema)/presentationml/2006/main\""

        func relationships(_ targets: [(type: String, target: String)]) -> String {
            let entries = targets.enumerated().map { index, entry in
                "<Relationship Id=\"rId\(index + 1)\" Type=\"\(schema)/officeDocument/2006/relationships/\(entry.type)\" Target=\"\(entry.target)\"/>"
            }
            return "\(header)<Relationships xmlns=\"\(schema)/package/2006/relationships\">\(entries.joined())</Relationships>"
        }
        /// A title or subtitle box. Only the layout and master say where it goes; the slide inherits that.
        func placeholder(_ id: Int, _ name: String, type: String, frame: (x: Int, y: Int, width: Int, height: Int)?) -> String {
            let place = frame.map { "<a:xfrm><a:off x=\"\($0.x)\" y=\"\($0.y)\"/><a:ext cx=\"\($0.width)\" cy=\"\($0.height)\"/></a:xfrm>" + #"<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>"# } ?? ""
            let index = type == "subTitle" || type == "body" ? #" idx="1""# : ""
            return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name)\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"\(type)\"\(index)/></p:nvPr></p:nvSpPr><p:spPr>\(place)</p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang=\"en-US\"/></a:p></p:txBody></p:sp>"
        }
        func shapes(_ content: String, background: String = "") -> String {
            "<p:cSld>\(background)<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>\(content)</p:spTree></p:cSld>"
        }
        let inherit = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>"

        let contentTypes = [
            ("/ppt/presentation.xml", "presentationml.presentation.main"), ("/ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster"),
            ("/ppt/slideLayouts/slideLayout1.xml", "presentationml.slideLayout"), ("/ppt/slides/slide1.xml", "presentationml.slide"),
            ("/ppt/theme/theme1.xml", "theme"),
        ].map { "<Override PartName=\"\($0.0)\" ContentType=\"\(main).\($0.1)+xml\"/>" }.joined()

        func textStyle(size: Int, font: String) -> String {
            "<a:lvl1pPr algn=\"l\"><a:defRPr sz=\"\(size)\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+\(font)-lt\"/><a:ea typeface=\"+\(font)-ea\"/><a:cs typeface=\"+\(font)-cs\"/></a:defRPr></a:lvl1pPr>"
        }
        let master = "\(header)<p:sldMaster \(namespaces)>"
            + shapes(placeholder(2, "Title", type: "title", frame: (838200, 365125, 10515600, 1325563))
                        + placeholder(3, "Text", type: "body", frame: (838200, 1825625, 10515600, 4351338)),
                     background: #"<p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg>"#)
            + #"<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>"#
            + #"<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>"#
            + "<p:txStyles><p:titleStyle>\(textStyle(size: 4400, font: "mj"))</p:titleStyle><p:bodyStyle>\(textStyle(size: 2800, font: "mn"))</p:bodyStyle><p:otherStyle>\(textStyle(size: 1800, font: "mn"))</p:otherStyle></p:txStyles></p:sldMaster>"
        let layout = "\(header)<p:sldLayout \(namespaces) type=\"title\" preserve=\"1\">"
            + shapes(placeholder(2, "Title", type: "ctrTitle", frame: (1524000, 1122363, 9144000, 2387600))
                        + placeholder(3, "Subtitle", type: "subTitle", frame: (1524000, 3602038, 9144000, 1655762)))
            + "\(inherit)</p:sldLayout>"
        let slide = "\(header)<p:sld \(namespaces)>"
            + shapes(placeholder(2, "Title", type: "ctrTitle", frame: nil) + placeholder(3, "Subtitle", type: "subTitle", frame: nil))
            + "\(inherit)</p:sld>"

        let colors = [("dk2", "44546A"), ("lt2", "E7E6E6"), ("accent1", "4472C4"), ("accent2", "ED7D31"), ("accent3", "A5A5A5"),
                      ("accent4", "FFC000"), ("accent5", "5B9BD5"), ("accent6", "70AD47"), ("hlink", "0563C1"), ("folHlink", "954F72")]
            .map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
        let font = #"<a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/>"#
        // The schema wants at least three of each: subtle, moderate and intense.
        let fill = #"<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>"#
        let lines = [6350, 12700, 19050].map { "<a:ln w=\"\($0)\">\(fill)</a:ln>" }.joined()
        let effects = String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3)
        let fills = String(repeating: fill, count: 3)
        let theme = "\(header)<a:theme xmlns:a=\"\(schema)/drawingml/2006/main\" name=\"Office\"><a:themeElements><a:clrScheme name=\"Office\"><a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1><a:lt1><a:sysClr val=\"window\" lastClr=\"FFFFFF\"/></a:lt1>\(colors)</a:clrScheme><a:fontScheme name=\"Office\"><a:majorFont>\(font)</a:majorFont><a:minorFont>\(font)</a:minorFont></a:fontScheme><a:fmtScheme name=\"Office\"><a:fillStyleLst>\(fills)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst><a:effectStyleLst>\(effects)</a:effectStyleLst><a:bgFillStyleLst>\(fills)</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"

        return [
            ("[Content_Types].xml", "\(header)<Types xmlns=\"\(schema)/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>\(contentTypes)</Types>"),
            ("_rels/.rels", relationships([("officeDocument", "ppt/presentation.xml")])),
            ("ppt/presentation.xml", "\(header)<p:presentation \(namespaces)><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId2\"/></p:sldIdLst><p:sldSz cx=\"12192000\" cy=\"6858000\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>"),
            ("ppt/_rels/presentation.xml.rels", relationships([("slideMaster", "slideMasters/slideMaster1.xml"), ("slide", "slides/slide1.xml"), ("theme", "theme/theme1.xml")])),
            ("ppt/slideMasters/slideMaster1.xml", master),
            ("ppt/slideMasters/_rels/slideMaster1.xml.rels", relationships([("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml")])),
            ("ppt/slideLayouts/slideLayout1.xml", layout),
            ("ppt/slideLayouts/_rels/slideLayout1.xml.rels", relationships([("slideMaster", "../slideMasters/slideMaster1.xml")])),
            ("ppt/slides/slide1.xml", slide),
            ("ppt/slides/_rels/slide1.xml.rels", relationships([("slideLayout", "../slideLayouts/slideLayout1.xml")])),
            ("ppt/theme/theme1.xml", theme),
        ]
    }()
}
