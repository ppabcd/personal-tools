import Foundation

/// The Gmail filter that forwards OTP mail to the relay, in the XML format Gmail's
/// Settings → Filters → Import filters accepts (the same format its own export writes).
enum GmailFilterFile {
    /// Matches the usual OTP mails without catching every newsletter that says "code".
    static let searchQuery = "subject:(code OR kode OR OTP OR verification OR verifikasi OR "
        + "\"sign in\" OR login OR passcode OR \"one-time\")"
    static let suggestedFilename = "personal-tools-gmail-filter.xml"

    static func contents(forwardingTo relayAddress: String, at date: Date = Date()) -> String {
        let filter = GmailForwardingFilter(
            title: "Personal Tools OTP relay", id: "personal-tools-otp-relay", query: searchQuery, address: relayAddress
        )
        return contents(for: filter, at: date)
    }

    static func contents(for filter: GmailForwardingFilter, at date: Date = Date()) -> String {
        let updated = ISO8601DateFormatter().string(from: date)
        return """
        <?xml version='1.0' encoding='UTF-8'?>
        <feed xmlns='http://www.w3.org/2005/Atom' xmlns:apps='http://schemas.google.com/apps/2006'>
         <title>Mail Filters</title>
         <updated>\(updated)</updated>
         <entry>
          <category term='filter'></category>
          <title>\(escaped(filter.title))</title>
          <id>tag:mail.google.com,2008:filter:\(escaped(filter.id))</id>
          <updated>\(updated)</updated>
          <content></content>
          <apps:property name='hasTheWord' value='\(escaped(filter.query))'/>
          <apps:property name='forwardTo' value='\(escaped(filter.address))'/>
          <apps:property name='sizeOperator' value='s_sl'/>
          <apps:property name='sizeUnit' value='s_smb'/>
         </entry>
        </feed>

        """
    }

    private static func escaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

/// One Gmail filter that forwards matching mail to a relay address.
struct GmailForwardingFilter: Equatable {
    let title: String
    let id: String
    let query: String
    let address: String
}
