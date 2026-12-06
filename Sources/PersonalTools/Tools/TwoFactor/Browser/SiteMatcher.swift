import Foundation

/// Decides which 2FA accounts belong to the site the browser is on.
/// A site the owner picked before ("remembered") beats a guess from the issuer name.
enum SiteMatcher {
    /// Second-level labels under which a registrable domain has three parts (dicoding.co.id).
    private static let secondLevelLabels: Set = ["co", "com", "ac", "or", "go", "net", "org", "my", "web", "sch", "gov", "edu"]
    private static let minimumIssuerLength = 3

    /// "https://www.academy.dicoding.com/x" → "dicoding.com". Nil for anything that isn't a web page.
    static func site(of urlText: String) -> String? {
        guard let url = URL(string: urlText), ["http", "https"].contains(url.scheme),
              let host = url.host()?.lowercased(), host.contains(".")
        else { return nil }
        let labels = host.split(separator: ".").map(String.init)
        let keepsThree = labels.count >= 3 && secondLevelLabels.contains(labels[labels.count - 2])
        return labels.suffix(keepsThree ? 3 : 2).joined(separator: ".")
    }

    static func accounts(for site: String, in accounts: [OTPAccount]) -> [OTPAccount] {
        let remembered = accounts.filter { $0.websites.contains(site) }
        guard remembered.isEmpty else { return remembered }
        return accounts.filter { issuerMatches($0.issuer, site: site) }
    }

    /// "Dicoding Indonesia" or "dicoding" both match dicoding.com; "Go" doesn't match "google.com".
    private static func issuerMatches(_ issuer: String, site: String) -> Bool {
        let siteName = compact(String(site.split(separator: ".").first ?? ""))
        let issuerWords = issuer.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let wholeIssuer = compact(issuer)
        guard siteName.count >= minimumIssuerLength else { return false }
        return wholeIssuer == siteName || issuerWords.contains(siteName) || wholeIssuer == compact(site)
    }

    private static func compact(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
