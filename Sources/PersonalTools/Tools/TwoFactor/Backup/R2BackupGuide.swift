import Foundation

/// How to get the R2 bucket and credentials backups need: Object Read & Write on one bucket only.
enum R2BackupGuide {
    static let suggestedBucket = "personal-tools-backup"
    private static let tokenName = "Personal Tools – 2FA backup"
    private static let r2PageURL = URL(string: "https://dash.cloudflare.com/?to=/:account/r2/overview")

    static func guide(bucket: String, isRestoring: Bool) -> SetupGuide {
        let bucket = bucketLabel(bucket, isRestoring: isRestoring)
        return SetupGuide(
            title: isRestoring ? "How to get access to your backup bucket" : "How to create the bucket and token",
            steps: manualSteps(bucket: bucket, isRestoring: isRestoring),
            agentPrompt: agentPrompt(bucket: bucket, isRestoring: isRestoring),
            pageTitle: "Open R2",
            pageURL: r2PageURL
        )
    }

    private static func manualSteps(bucket: String, isRestoring: Bool) -> [String] {
        let bucketStep = isRestoring
            ? "Cloudflare dashboard → R2 Object Storage. Find the bucket that holds your backup (\(bucket))."
            : "Cloudflare dashboard → R2 Object Storage → Create bucket “\(bucket)”: location Automatic, "
                + "storage class Standard."
        return [
            bucketStep,
            "Copy the Account ID shown on the R2 overview page into Account ID.",
            "R2 → Manage API tokens → Create API token, named “\(tokenName)”.",
            "Permission: Object Read & Write. Buckets: Apply to specific buckets only → \(bucket).",
            "TTL: Forever, because the app backs up with it every time. No IP filter: your Mac's address changes.",
            "Create it, then copy Access Key ID and Secret Access Key here. Cloudflare shows the secret only once.",
        ]
    }

    private static func agentPrompt(bucket: String, isRestoring: Bool) -> String {
        let bucketTask = isRestoring
            ? "1. Open R2 Object Storage and find the existing bucket \"\(bucket)\". Do NOT create a new bucket."
            : "1. Open R2 Object Storage and create a bucket named \"\(bucket)\" "
                + "(location: Automatic, default storage class: Standard)."
        return """
        Help me set up Cloudflare R2 access for encrypted backups at dash.cloudflare.com (I'm already signed in).

        \(bucketTask)
        2. Tell me the Account ID shown on the R2 overview page (it isn't secret).
        3. Go to R2 → Manage API tokens → Create API token and fill in:
           - Token name: "\(tokenName)"
           - Permissions: Object Read & Write
           - Specify bucket(s): Apply to specific buckets only → "\(bucket)"
           - TTL: Forever
           - Client IP address filtering: leave empty
           Don't choose Admin permissions and don't apply it to all buckets.

        Stop before pressing Create API Token and show me what you filled in.
        After the token is created, do NOT read, copy or write the Access Key ID, the Secret Access Key
        or the token value anywhere, including this chat. I'll copy them myself.
        """
    }

    private static func bucketLabel(_ bucket: String, isRestoring: Bool) -> String {
        let trimmed = bucket.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.isEmpty else { return trimmed }
        return isRestoring ? "[YOUR BACKUP BUCKET]" : suggestedBucket
    }
}
