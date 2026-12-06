import XCTest
@testable import PersonalTools

final class SiteMatcherTests: XCTestCase {
    func testSiteIsTheRegistrableDomain() {
        XCTAssertEqual(SiteMatcher.site(of: "https://www.academy.dicoding.com/login?next=/"), "dicoding.com")
        XCTAssertEqual(SiteMatcher.site(of: "https://ib.bankxyz.co.id/"), "bankxyz.co.id")
        XCTAssertEqual(SiteMatcher.site(of: "https://github.com/login"), "github.com")
        XCTAssertNil(SiteMatcher.site(of: "chrome://extensions"))
        XCTAssertNil(SiteMatcher.site(of: "http://localhost:3000"))
    }

    func testSharedHostingIsSplitPerPublisher() {
        XCTAssertEqual(SiteMatcher.site(of: "https://alex.github.io/x"), "alex.github.io")
        XCTAssertEqual(SiteMatcher.site(of: "https://login.github-sso.pages.dev/"), "github-sso.pages.dev")
        XCTAssertEqual(SiteMatcher.site(of: "https://a.b.s3.amazonaws.com/"), "b.s3.amazonaws.com")
        XCTAssertNil(SiteMatcher.site(of: "https://github.io/"))
    }

    func testIssuerGuessesAvoidLookalikes() {
        let accounts = [account("Dicoding Indonesia"), account("GitHub"), account("Go"), account("Google")]
        XCTAssertEqual(SiteMatcher.accounts(for: "dicoding.com", in: accounts).accounts.map(\.issuer), ["Dicoding Indonesia"])
        XCTAssertEqual(SiteMatcher.accounts(for: "google.com", in: accounts).accounts.map(\.issuer), ["Google"])
        XCTAssertEqual(SiteMatcher.accounts(for: "gitlab.com", in: accounts).accounts, [])
    }

    func testRememberedSiteWinsOverGuesses() {
        var work = account("Google")
        work.websites = ["google.com"]
        let accounts = [account("Google"), work]
        XCTAssertEqual(SiteMatcher.accounts(for: "google.com", in: accounts), .init(accounts: [work], isRemembered: true))
    }
}

@MainActor
final class BrowserBridgeTests: XCTestCase {
    private var copied: [String] = []

    func testSingleRememberedMatchIsCopiedStraightAway() async {
        var dicoding = account("Dicoding")
        dicoding.websites = ["dicoding.com"]
        let vault = MemoryVault(accounts: [dicoding, account("GitHub")])
        let reply = await bridge(vault).reply(to: BrowserRequest(type: .codeForSite, url: "https://dicoding.com/"))
        XCTAssertEqual(reply.status, .copied)
        XCTAssertEqual(copied.count, 1)
        XCTAssertNil(try? JSONEncoder().encode(reply).firstRange(of: Data((copied.first ?? "x").utf8)),
                     "the code itself must never be sent to the browser")
    }

    func testGuessedMatchIsOfferedNotCopied() async {
        let vault = MemoryVault(accounts: [account("GitHub"), account("Dicoding")])
        let reply = await bridge(vault).reply(to: BrowserRequest(type: .codeForSite, url: "https://github.com.evil.test"))
        XCTAssertNotEqual(reply.status, .copied)
        let lookalike = await bridge(vault).reply(to: BrowserRequest(type: .codeForSite, url: "https://github.co.id"))
        XCTAssertEqual(lookalike.status, .choose)
        XCTAssertEqual(lookalike.accounts?.map(\.issuer), ["GitHub"])
        XCTAssertTrue(copied.isEmpty)
    }

    func testOnlyOurExtensionMayStartTheHost() {
        let ours = "chrome-extension://\(BrowserExtensionInstaller.extensionID)/"
        XCTAssertTrue(NativeMessagingHost.isFromOurExtension(["app", ours]))
        XCTAssertFalse(NativeMessagingHost.isFromOurExtension(["app", "chrome-extension://aaaabbbbccccddddeeeeffffgggghhhh/"]))
        XCTAssertFalse(NativeMessagingHost.isFromOurExtension(["app"]))
    }

    func testSeveralMatchesAskWithoutCopying() async {
        let vault = MemoryVault(accounts: [account("GitHub", name: "work"), account("GitHub", name: "home")])
        let reply = await bridge(vault).reply(to: BrowserRequest(type: .codeForSite, url: "https://github.com"))
        XCTAssertEqual(reply.status, .choose)
        XCTAssertEqual(reply.accounts?.map(\.name), ["work", "home"])
        XCTAssertTrue(copied.isEmpty)
    }

    func testChoosingWithRememberMovesTheSiteToThatAccount() async {
        var old = account("Old")
        old.websites = ["dicoding.com"]
        let chosen = account("Mine")
        let vault = MemoryVault(accounts: [old, chosen])
        let request = BrowserRequest(type: .copyCode, url: "https://dicoding.com", accountID: chosen.id, rememberSite: true)
        let reply = await bridge(vault).reply(to: request)
        XCTAssertEqual(reply.status, .copied)
        XCTAssertEqual(vault.accounts.map(\.websites), [[], ["dicoding.com"]])
    }

    func testLockedAppAnswersNothing() async {
        let vault = MemoryVault(accounts: [account("Dicoding")])
        let locked = BrowserBridge(vault: vault, ensureUnlocked: { _ in false }, copyCode: { self.copied.append($0) })
        let reply = await locked.reply(to: BrowserRequest(type: .codeForSite, url: "https://dicoding.com"))
        XCTAssertEqual(reply.status, .error)
        XCTAssertTrue(copied.isEmpty)
    }

    private func bridge(_ vault: MemoryVault) -> BrowserBridge {
        BrowserBridge(vault: vault, ensureUnlocked: { _ in true }, copyCode: { self.copied.append($0) })
    }
}

final class MessageFrameTests: XCTestCase {
    func testRoundTripAndLimits() throws {
        let framed = try MessageFrame.encode(Data(#"{"type":"codeForSite"}"#.utf8))
        var remaining = framed
        let read = try MessageFrame.read { count in
            defer { remaining = remaining.dropFirst(count) }
            return Data(remaining.prefix(count))
        }
        XCTAssertEqual(read, Data(#"{"type":"codeForSite"}"#.utf8))
        XCTAssertNil(try MessageFrame.read { _ in Data() })
        XCTAssertThrowsError(try MessageFrame.encode(Data(count: MessageFrame.maximumLength + 1)))
    }

    func testAccountsSavedBeforeWebsitesStillLoad() throws {
        let saved = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","issuer":"GitHub","name":"alex","#
            + #""secret":"SGVsbG8=","digits":6,"period":30,"algorithm":"sha1"}"#
        let decoded = try JSONDecoder().decode(OTPAccount.self, from: Data(saved.utf8))
        XCTAssertEqual(decoded.issuer, "GitHub")
        XCTAssertEqual(decoded.websites, [])
    }
}

private func account(_ issuer: String, name: String = "alex") -> OTPAccount {
    OTPAccount(label: AccountLabel(issuer: issuer, name: name), secret: Data("12345678901234567890".utf8))
}

private final class MemoryVault: AccountVault {
    var accounts: [OTPAccount]

    init(accounts: [OTPAccount]) {
        self.accounts = accounts
    }

    func loadAccounts() throws -> [OTPAccount] { accounts }
    func saveAccounts(_ accounts: [OTPAccount]) throws { self.accounts = accounts }
}
