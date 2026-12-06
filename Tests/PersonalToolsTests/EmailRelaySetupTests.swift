import XCTest
@testable import PersonalTools

final class EmailRelaySetupTests: XCTestCase {
    func testWorkerMetadataUsesCloudflareFieldNames() throws {
        let metadata = WorkerMetadata(
            bindings: [.init(type: "durable_object_namespace", name: "INBOX", className: "OtpInbox")],
            migrations: .init(newTag: "v1", newSqliteClasses: ["OtpInbox"])
        )
        let json = String(decoding: try CloudflareAPI.encoder.encode(metadata), as: UTF8.self)
        for field in ["\"main_module\":\"index.js\"", "\"compatibility_date\"", "\"class_name\":\"OtpInbox\"",
                      "\"new_tag\":\"v1\"", "\"new_sqlite_classes\":[\"OtpInbox\"]"] {
            XCTAssertTrue(json.contains(field), "missing \(field) in \(json)")
        }
        XCTAssertFalse(json.contains("\"text\""), "unset optional fields must be omitted")
    }

    func testMultipartFormWrapsEveryPart() {
        var form = MultipartForm()
        form.parts.append(.init(name: "index.js", filename: "index.js", contentType: "application/javascript+module",
                                body: Data("export default {}".utf8)))
        let body = String(decoding: form.encoded(), as: UTF8.self)
        XCTAssertTrue(body.contains("Content-Disposition: form-data; name=\"index.js\"; filename=\"index.js\""))
        XCTAssertTrue(body.hasSuffix("--\(form.boundary)--\r\n"))
    }

    func testSetupRequestIsNormalized() throws {
        let request = EmailRelaySetupRequest(
            domain: " Example.COM ", mailboxName: "OTP",
            allowedSenders: [" Alex@Gmail.com", "alex@gmail.com", "work@example.co.id"]
        )
        let validated = try request.validated()
        XCTAssertEqual(validated.relayAddress, "otp@example.com")
        XCTAssertEqual(validated.allowedSenders, ["alex@gmail.com", "work@example.co.id"])
    }

    func testSetupRequestRejectsPathInjectionInDomain() {
        let request = EmailRelaySetupRequest(domain: "example.com/../accounts", allowedSenders: ["a@b.co"])
        XCTAssertThrowsError(try request.validated())
    }

    func testSenderListRejectsBadAddressesAndEmptyLists() {
        XCTAssertThrowsError(try SenderList.validated(["a@b.co,c@d.co"]))
        XCTAssertThrowsError(try SenderList.validated(["not an address"]))
        XCTAssertThrowsError(try EmailRelaySetupRequest(domain: "example.com").validated())
        XCTAssertThrowsError(try SenderList.validated((0...SenderList.maximumCount).map { "u\($0)@x.co" }))
    }

    func testTokenPromptAsksOnlyForTheChosenFeatures() {
        let emailOnly = CloudflareTokenGuide.agentPrompt(for: .init(emailCodesDomain: " Example.COM ", includesBackup: false))
        XCTAssertTrue(emailOnly.contains("Specific zone → example.com"))
        XCTAssertTrue(CloudflareTokenGuide.emailCodesPermissions.allSatisfy { emailOnly.contains($0.line) })
        XCTAssertFalse(emailOnly.contains("R2"))

        let backupOnly = CloudflareTokenGuide.agentPrompt(for: .init(emailCodesDomain: nil, includesBackup: true))
        XCTAssertTrue(CloudflareTokenGuide.backupPermissions.allSatisfy { backupOnly.contains($0.line) })
        XCTAssertFalse(backupOnly.contains("Zone"))
        XCTAssertFalse(backupOnly.contains("Workers Scripts"))

        let both = CloudflareTokenGuide.permissions(for: .init(emailCodesDomain: "", includesBackup: true))
        XCTAssertEqual(both.count, 6)
    }

    func testR2PromptScopesToOneBucketAndNeverCreatesOneWhenRestoring() {
        let setUp = R2BackupGuide.guide(bucket: "", isRestoring: false).agentPrompt
        XCTAssertTrue(setUp.contains("create a bucket named \"\(R2BackupGuide.suggestedBucket)\""))
        XCTAssertTrue(setUp.contains("Apply to specific buckets only → \"\(R2BackupGuide.suggestedBucket)\""))
        let restore = R2BackupGuide.guide(bucket: "My-Backups", isRestoring: true).agentPrompt
        XCTAssertTrue(restore.contains("Do NOT create a new bucket"))
        XCTAssertTrue(restore.contains("\"my-backups\""))
    }

    func testSetupChoicesNeedATokenAndSomethingToDo() {
        var choices = CloudflareSetupChoices()
        choices.includesBackup = true
        XCTAssertThrowsError(try choices.validated())
        choices.apiToken = " token "
        choices.includesBackup = false
        XCTAssertThrowsError(try choices.validated())
    }

    func testBackupOnlySetupSkipsEmailValidation() throws {
        var choices = CloudflareSetupChoices()
        choices.apiToken = "token"
        choices.includesBackup = true
        let setup = try choices.validated()
        XCTAssertEqual(setup.backupBucket, R2BackupGuide.suggestedBucket)
        XCTAssertNil(setup.emailCodes)
        choices.bucket = "Bad_Bucket"
        XCTAssertThrowsError(try choices.validated())
    }

    func testGmailFilterFileForwardsTheSearchToTheRelay() throws {
        let xml = GmailFilterFile.contents(forwardingTo: "otp@example.com")
        XCTAssertTrue(xml.contains("<apps:property name='forwardTo' value='otp@example.com'/>"))
        XCTAssertTrue(xml.contains("&quot;sign in&quot;"), "quotes in the search must be escaped")
        let parsed = XMLParser(data: Data(xml.utf8))
        XCTAssertTrue(parsed.parse(), "must be well-formed XML")
    }

    func testDeviceTokenHashMatchesWorkerFormat() {
        let keys = RelayKeys.generate()
        XCTAssertEqual(keys.deviceTokenHash.count, 64)
        XCTAssertNotEqual(keys.deviceTokenHash, keys.deviceToken)
        XCTAssertEqual(Data(base64Encoded: keys.publicKeyBase64)?.count, 32)
    }
}

final class RelayUpdateChoicesTests: XCTestCase {
    func testUpdatingAnExistingRelayNeedsOnlyTheToken() throws {
        var choices = CloudflareSetupChoices()
        choices.apiToken = " token "
        choices.includesEmailCodes = true
        choices.configuredRelayDomain = "example.com"
        let setup = try choices.validated()
        XCTAssertTrue(setup.updatesEmailCodes)
        XCTAssertNil(setup.emailCodes)
        XCTAssertEqual(choices.scope.emailCodesDomain, "example.com")
        XCTAssertEqual(CloudflareSetupStep.allCases.filter(setup.includes), [.findZone, .deployWorker])
    }

    func testStartingOverAsksForEverythingAgain() {
        var choices = CloudflareSetupChoices()
        choices.apiToken = "token"
        choices.includesEmailCodes = true
        choices.configuredRelayDomain = "example.com"
        choices.startsEmailCodesOver = true
        XCTAssertFalse(choices.updatesEmailCodes)
        XCTAssertThrowsError(try choices.validated())
    }

    func testWorkerFingerprintFollowsTheCode() {
        let modules = [WorkerModule(filename: "index.js", source: Data("a".utf8))]
        let changed = [WorkerModule(filename: "index.js", source: Data("b".utf8))]
        XCTAssertEqual(RelayWorkerVersion.fingerprint(of: modules), RelayWorkerVersion.fingerprint(of: modules))
        XCTAssertNotEqual(RelayWorkerVersion.fingerprint(of: modules), RelayWorkerVersion.fingerprint(of: changed))
    }
}

final class KeptTokenChoicesTests: XCTestCase {
    func testKeptTokenLastsADay() {
        XCTAssertEqual(KeptCloudflareToken.lifetime, 86_400)
    }
}
