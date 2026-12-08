import Foundation

func userConfigurationValue(_ variable: String, saved: URL, workflowInfo: URL) -> Any? {
    NSDictionary(contentsOf: saved)?[variable] ?? declaredConfigurationDefault(variable, workflowInfo: workflowInfo)
}

func declaredConfigurationDefault(_ variable: String, workflowInfo: URL) -> Any? {
    let fields = NSDictionary(contentsOf: workflowInfo)?["userconfigurationconfig"] as? [[String: Any]] ?? []

    return (fields.first { $0["variable"] as? String == variable }?["config"] as? [String: Any])?["default"]
}

func userConfigurationFlag(_ variable: String, saved: URL, workflowInfo: URL) -> Bool {
    switch userConfigurationValue(variable, saved: saved, workflowInfo: workflowInfo) {
    case let flag as Bool: return flag
    case let number as NSNumber: return number.boolValue
    case let text as String: return ["1", "true", "yes"].contains(text.lowercased())
    default: return false
    }
}
