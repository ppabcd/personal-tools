import Foundation

/// A bank's receipt formats as data (templates/<country>/<bank>/*.json). The same engine reads
/// every template: receipt text nodes -> label/value pairs and party lines -> normalized fields.
struct TransactionTemplate: Decodable {
    static let supportedSchema = 1

    let schema: Int
    let id: String
    let bank: Bank
    let match: SenderMatch
    let locale: TemplateLocale
    let layout: ReceiptLayout
    let variants: [Variant]

    struct Bank: Decodable {
        let id: String
        let name: String
        let country: String
    }

    /// Who may send these receipts; the Worker has already verified `dkimDomain` for the sender.
    struct SenderMatch: Decodable {
        let from: [String]
        let dkimDomain: String
    }

    /// One receipt format, told apart by its subject and the labels it must contain.
    struct Variant: Decodable {
        let id: String
        let kind: Transaction.Kind
        let subject: String
        let requires: [String]
        let fields: [String: FieldRule]
    }
}

/// How labels and values sit in the receipt's text nodes.
struct ReceiptLayout: Decodable {
    enum ValuePlacement: String, Decodable {
        /// The value is the nodes after the label, up to the next known label.
        case following
        /// The label is a table row's first cell and the value its last cell (BCA's "Label : Value").
        case sameRow
    }

    let values: ValuePlacement
    /// Labels no field reads but which still end the value before them.
    var labels: [String]?
    /// Reading stops at the first node with one of these texts (the footer starts there).
    var stopAt: [String]?
    var parties: PartyTable?

    /// The "from -> to" table some banks show instead of labelled sender and recipient.
    struct PartyTable: Decodable {
        let columns: Int
        let fromColumn: Int
        let toColumn: Int
    }
}

struct FieldRule: Decodable {
    enum ValueType: String, Decodable {
        case money
        case date
        case text
        /// An account or card number, kept as its last four digits.
        case account
    }

    enum PartySide: String, Decodable {
        case from
        case to
    }

    let type: ValueType
    var labels: [String]?
    /// A label written as a pattern; a named group "currency" gives the value's currency.
    var labelPattern: String?
    var party: PartySide?
    var line: Int?
    var optional: Bool?
    /// Values that mean "nothing here", such as "-".
    var empty: [String]?
}
