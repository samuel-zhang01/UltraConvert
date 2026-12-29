import Foundation

/// Only presentation text crosses this boundary. Keep file formats, preference
/// keys, rule identifiers and values exchanged with conversion engines stable.
func L(_ english: String, _ arguments: CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: english, value: english, table: "Localizable")
    return arguments.isEmpty ? text : String(format: text, arguments: arguments)
}
