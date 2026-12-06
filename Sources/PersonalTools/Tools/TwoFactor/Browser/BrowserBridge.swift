import Foundation

/// What the browser extension may ask, and what it gets back. Codes never travel to the browser:
/// the app copies them itself, so the extension only ever sees account names.
struct BrowserRequest: Decodable {
    enum Kind: String, Decodable {
        case codeForSite
        case copyCode
    }

    let type: Kind
    let url: String
    var accountID: UUID?
    var rememberSite: Bool?
}

struct BrowserReply: Encodable, Equatable {
    struct Account: Encodable, Equatable {
        let id: UUID
        let issuer: String
        let name: String
    }

    enum Status: String, Encodable {
        case copied, choose, noMatch, error
    }

    let status: Status
    var site: String?
    var account: Account?
    var accounts: [Account]?
    var message: String?

    static func failure(_ message: String) -> BrowserReply {
        BrowserReply(status: .error, message: message)
    }
}

/// Answers extension requests. Unlocking is the app lock's job (Touch ID when locked);
/// accounts are read from the vault per request and not kept.
@MainActor
struct BrowserBridge {
    let vault: AccountVault
    /// Given the site, so the Touch ID prompt can say which page asked.
    let ensureUnlocked: (String) async -> Bool
    let copyCode: (String) -> Void

    func reply(to request: BrowserRequest) async -> BrowserReply {
        guard let site = SiteMatcher.site(of: request.url) else { return .failure("Open a website first.") }
        guard await ensureUnlocked(site) else { return .failure("Personal Tools is locked.") }
        do {
            let accounts = try vault.loadAccounts()
            switch request.type {
            case .codeForSite: return codeForSite(site, among: accounts)
            case .copyCode: return try copyChosen(request, site: site, among: accounts)
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Copies straight away only for a site the owner remembered for one account. A guess from
    /// the issuer name is offered instead: a lookalike domain could produce the same guess.
    private func codeForSite(_ site: String, among accounts: [OTPAccount]) -> BrowserReply {
        let found = SiteMatcher.accounts(for: site, in: accounts)
        let matches = found.accounts
        if found.isRemembered, matches.count == 1, let only = matches.first { return copied(only) }
        let offered = matches.isEmpty ? accounts : matches
        return BrowserReply(
            status: matches.isEmpty ? .noMatch : .choose,
            site: site,
            accounts: offered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                .map(Self.summary)
        )
    }

    private func copyChosen(_ request: BrowserRequest, site: String, among accounts: [OTPAccount]) throws -> BrowserReply {
        guard let index = accounts.firstIndex(where: { $0.id == request.accountID }) else {
            return .failure("That account no longer exists.")
        }
        if request.rememberSite == true {
            try vault.saveAccounts(remembering(site, for: index, in: accounts))
        }
        return copied(accounts[index])
    }

    /// A site belongs to one account at a time, so choosing again moves it.
    private func remembering(_ site: String, for index: Int, in accounts: [OTPAccount]) -> [OTPAccount] {
        var updated = accounts.map { account in
            var account = account
            account.websites.removeAll { $0 == site }
            return account
        }
        updated[index].websites.append(site)
        return updated
    }

    private func copied(_ account: OTPAccount) -> BrowserReply {
        copyCode(account.code(at: Date()))
        return BrowserReply(status: .copied, account: Self.summary(account))
    }

    private static func summary(_ account: OTPAccount) -> BrowserReply.Account {
        BrowserReply.Account(id: account.id, issuer: account.issuer, name: account.name)
    }
}
