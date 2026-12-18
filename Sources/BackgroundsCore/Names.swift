import Foundation

/// Lowercase, strip diacritics, keep only [a-z0-9]. Mirrors `norm` in the HTML gallery.
public func normKey(_ s: String) -> String {
    let folded = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    return String(folded.unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
}

/// Human title from a file name. Mirrors `prettify` in the HTML gallery.
public func prettify(_ file: String) -> String {
    var b = (file as NSString).deletingPathExtension
    b = b.replacingOccurrences(of: #"^\d+[-_ ]*"#, with: "", options: .regularExpression)
    b = b.replacingOccurrences(of: #"[-_ ]?(4k|5k|6k|8k)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    b = b.replacingOccurrences(of: #"[-_]+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
    guard !b.isEmpty else { return file }
    return b.split(separator: " ", omittingEmptySubsequences: false)
        .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        .joined(separator: " ")
}

/// Key used to look up artwork titles: strips "-6k.ext" / "-mobile.ext", else just the extension.
public func workID(_ file: String) -> String {
    let stripped = file.replacingOccurrences(of: #"-(6k|mobile)\.\w+$"#, with: "", options: [.regularExpression, .caseInsensitive])
    return stripped != file ? stripped : (file as NSString).deletingPathExtension
}
