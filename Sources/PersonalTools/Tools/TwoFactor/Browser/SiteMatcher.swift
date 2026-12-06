import Foundation

/// Decides which 2FA accounts belong to the site the browser is on.
/// A site the owner picked before ("remembered") beats a guess from the issuer name, and only a
/// remembered site is trusted enough to copy without asking (see BrowserBridge).
enum SiteMatcher {
    struct Matches: Equatable {
        let accounts: [OTPAccount]
        let isRemembered: Bool
    }

    /// Second-level labels under which a registrable domain has three parts (dicoding.co.id).
    private static let secondLevelLabels: Set = ["co", "com", "ac", "or", "go", "net", "org", "my", "web", "sch", "gov", "edu"]
    /// Hosting suffixes where anyone can publish under their own name (alex.github.io), so the
    /// site is the name under them, never the suffix itself.
    private static let sharedHostingSuffixes: Set = [
        "github.io", "gitlab.io", "pages.dev", "workers.dev", "vercel.app", "netlify.app", "herokuapp.com",
        "web.app", "firebaseapp.com", "appspot.com", "blogspot.com", "azurewebsites.net", "cloudfront.net",
        "onrender.com", "fly.dev", "glitch.me", "ngrok.io", "ngrok-free.app", "replit.app", "repl.co",
        "wordpress.com", "myshopify.com", "s3.amazonaws.com", "translate.goog",
    ]
    private static let minimumIssuerLength = 3

    /// "https://www.academy.dicoding.com/x" → "dicoding.com". Nil for anything that isn't a web page.
    static func site(of urlText: String) -> String? {
        guard let url = URL(string: urlText), ["http", "https"].contains(url.scheme),
              let host = url.host()?.lowercased(), host.contains(".")
        else { return nil }
        let labels = host.split(separator: ".").map(String.init)
        let keptLabels = registrableLabelCount(in: labels)
        guard labels.count >= keptLabels else { return nil }
        return labels.suffix(keptLabels).joined(separator: ".")
    }

    static func accounts(for site: String, in accounts: [OTPAccount]) -> Matches {
        let remembered = accounts.filter { $0.websites.contains(site) }
        guard remembered.isEmpty else { return Matches(accounts: remembered, isRemembered: true) }
        return Matches(accounts: accounts.filter { issuerMatches($0.issuer, site: site) }, isRemembered: false)
    }

    private static func registrableLabelCount(in labels: [String]) -> Int {
        for suffixLength in [3, 2] where labels.count >= suffixLength {
            if sharedHostingSuffixes.contains(labels.suffix(suffixLength).joined(separator: ".")) { return suffixLength + 1 }
        }
        let keepsThree = labels.count >= 3 && secondLevelLabels.contains(labels[labels.count - 2])
        return keepsThree ? 3 : 2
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
