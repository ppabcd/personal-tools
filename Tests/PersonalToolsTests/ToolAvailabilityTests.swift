import XCTest
@testable import PersonalTools

@MainActor
final class ToolAvailabilityTests: XCTestCase {
    private let suite = "id.rezajuliandri.personaltools.tests.availability"

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testMoneyIsOnUntilTurnedOffAndTheChoiceIsKept() throws {
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let availability = ToolAvailability(preferences: preferences)
        XCTAssertTrue(availability.isAvailable(.transactions))
        availability.isMoneyEnabled = false
        XCTAssertFalse(ToolAvailability(preferences: preferences).isAvailable(.transactions))
        XCTAssertTrue(availability.isAvailable(.emailCodes))
    }

    func testReceiptsAreLeftOnTheRelayWhileMoneyIsOff() throws {
        let delivery = try JSONDecoder().decode(RelayDelivery.self, from: Data(TransactionReadingTests.workerSealedReceipt.utf8))
        let ledger = TransactionLedger(vault: ReceiptSimulation.sandboxVault(), makeReader: { TransactionReader(extractors: []) })
        ledger.reload()
        TransactionInbox(ledger: ledger, isEnabled: { false }).receive(delivery, relay: config)
        XCTAssertTrue(ledger.entries.isEmpty)
    }

    private var config: EmailRelayConfig {
        EmailRelayConfig(
            workerURL: URL(string: "https://relay.invalid")!, deviceToken: "t",
            privateKeyRaw: Data(base64Encoded: "2GwzIs437y5fjWkw3hZuvre2CvrlmVGNZcSf0yGH3FY=")!,
            relayAddress: "otp@example.invalid"
        )
    }
}
