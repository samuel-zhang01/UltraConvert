import Foundation

/// Only presentation text crosses this boundary. Keep file formats, preference
/// keys, rule identifiers and values exchanged with conversion engines stable.
func L(_ english: String, _ arguments: CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: english, value: english, table: "Localizable")
    return arguments.isEmpty ? text : String(format: text, arguments: arguments)
}

/// Keep the diagnostic protocol stable and leave third-party version banners intact.
enum SetupSummary {
    static func render(version: String, environment: String, checks: [[String: Any]]) -> String {
        let rows = checks.map { item -> String in
            let status = item["status"] as? String
            let ok = item["ok"] as? Bool == true
            let name = item["name"] as? String ?? L("Check")
            let detail = item["detail"] as? String ?? ""
            let label: String
            let explanation: String
            switch status {
            case "workflow_ready", "workflow_missing", "workflow_incomplete":
                label = name // Match the exact Automator workflow name in Finder.
                explanation = ok ? L("Installed. Check its switch in Finder Settings.")
                    : L("Open Settings → Finder and click Install or Repair.")
            case "icon_tools":
                label = L("Mac icon tools")
                explanation = ok ? L("Ready to create ICNS files.") : L("ICNS output requires sips and iconutil.")
            case "packages_ready", "packages_failed", "packages_timeout":
                label = L("GDAL and data formats")
                explanation = ok ? L("Ready to read maps and configuration files.")
                    : L("Check the conversion tools. See the installation guide for repair steps.")
            default:
                label = name
                switch status {
                case "missing": explanation = L("Missing. Install the conversion tools using the installation guide.")
                case "launch_failed": explanation = L("Could not start. See the installation guide for repair steps.")
                case "timeout": explanation = L("Could not start within 8 seconds. Try again or repair the conversion tools.")
                default: explanation = detail
                }
            }
            return (ok ? "✓ " : "⚠ ") + L("%@: %@", label, explanation)
        }
        let note = L("This checks availability only. Check Finder switches and folder access in macOS. Nothing is uploaded.")
        return (["UltraConvert " + version + "\n" + environment] + rows + [note]).joined(separator: "\n\n")
    }
}
