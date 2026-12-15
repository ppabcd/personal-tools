<p align="center"><img src="docs/icon.png" alt="" width="128"></p>

# Personal Tools

A native macOS menu bar app for the small things you reach for all day: 2FA codes, OTPs from
email, and quick developer conversions. Swift, no third-party dependencies, about 1 MB.

- **2FA (TOTP)**: import from Google Authenticator, a QR code (camera, screenshot or file) or a link.
- **Email codes**: OTP emails forwarded from Gmail reach the Mac in seconds, as a notification you click to copy.
- **Browser extension**: on any site, one click (or ⌘⇧2) copies that site's 2FA code.
- **Encrypted backup**: zero-knowledge backups of your 2FA accounts and backup codes to your own Cloudflare R2 bucket.
- **Dev toolbox**: JWT, JSON, Base64, URL, timestamps, hashes, UUIDs and ULIDs, all offline.

Everything that touches the cloud runs in **your own Cloudflare account**. There is no shared server.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/two-factor-dark.png"><img src="docs/screenshots/two-factor-light.png" alt="2FA codes with a countdown, search and quick-copy shortcuts" width="280"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/email-codes-dark.png"><img src="docs/screenshots/email-codes-light.png" alt="One-time codes from forwarded emails" width="280"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/dev-toolbox-dark.png"><img src="docs/screenshots/dev-toolbox-light.png" alt="Dev toolbox decoding a JWT" width="280"></picture>
</p>

<p align="center"><sub>Sample data only. 2FA codes · email codes · dev toolbox</sub></p>

## Install

Download the DMG from [the latest release](https://github.com/ppabcd/personal-tools/releases/latest), open it and drag **PersonalTools** to **Applications**.
Open it from Applications, then press **⌥⌘2** (or click the menu bar icon).

Builds that aren't notarized need a one-time **System Settings → Privacy & Security → Open Anyway**.
Requires macOS 14 or later, on Apple silicon or Intel.

## Use

- **⌥⌘2** anywhere → Touch ID → type to search → **↩** copies the code and returns to the previous app.
- **⌘1–⌘9** copy the nth account, **↑↓** select, **⌘N** add, right-click a row for more.
- Copied codes are hidden from clipboard managers, stay on this Mac (no Universal Clipboard) and are
  cleared after 30 seconds.

### Backup codes

When a site asks you to save its backup codes, right-click the account → **Edit…** and paste them,
or choose the text or PDF file the site gave you (delete that file afterwards; the app leaves it alone).
For sites that send their codes by email or SMS, and so have no account in the 2FA
tab, add them in the **Secrets** tab instead.

They stay hidden until you click **Show**; tick each one off as you use it. They're kept in the
Keychain and included in the encrypted R2 backup.

### Email codes

Settings in the **Email** tab → **Set Up Email Codes…**. You need a domain on Cloudflare with Email
Routing turned on, and a short-lived Cloudflare API token (the app shows exactly which permissions,
and can copy a prompt for a browser AI agent to create it). The app then:

1. deploys a small Email Worker and Durable Object into your account,
2. routes an address such as `otp@your-domain` to it,
3. gives you a Gmail filter file to import, so only OTP-looking mail is forwarded.

The Worker checks the sender, then compresses the email (its first 256 KB), encrypts it to this Mac's
public key (X25519 + AES-256-GCM) and pushes it over a WebSocket; the app reads the email and picks out
the code. Nothing readable is stored or logged in Cloudflare, and the sealed copy is deleted after 10
minutes. Only senders you list (changeable any time in the app) are accepted.

Because reading the email happens in the app, most improvements arrive with ordinary app updates.
When an update does carry a newer Worker:

- with **Relay Updates** turned on (Email tab → ⚙️), the app deploys it by itself. This keeps a
  limited Cloudflare API token in the login Keychain: give it only *Account · Workers Scripts · Edit*
  and *Zone · Zone · Read*. Turn it off any time; a token Cloudflare refuses is removed.
- otherwise the Email tab shows **Update relay**, which needs only a new API token: the address, key
  and sender list stay as they are. Choose **Start over** in the same screen to change the domain or address.

### Browser extension

**Settings → Browser Extension…**, turn it on, then load the folder it shows into Chrome
(`chrome://extensions` → Developer mode → Load unpacked). Brave, Edge and Arc work too.

The extension never sees a code or a secret: it asks the app through Chrome native messaging,
and the app copies the code itself. The app only answers its own signed helper, and the helper
only answers this extension, started by a validly signed browser.

The first time you use it on a site, pick the account and tick "Use this account for … next
time". After that, one click copies straight away. A guess from the account's name is only
offered and never copied by itself, so a lookalike domain can't get a code without you picking it.

### R2 backup

**2FA tab → cloud icon → Set Up with Cloudflare…** creates the bucket and a key limited to that one
bucket. Accounts and secrets are encrypted on the Mac with AES-256-GCM before upload; the key never leaves the
Mac except as the **recovery key** you write down. Restore on a new Mac with the bucket and that key.

Each setup creates a new bucket token in Cloudflare; disconnecting only forgets it on this Mac.
Revoke old "Personal Tools – 2FA backup" tokens under **My Profile → API Tokens** when you no
longer need them. Deleting an account here doesn't remove it from the last ten backups: those copies
age out as new backups are made.

## Updates

Personal Tools checks GitHub for a new release at launch and once a day, and tells you with a
notification. Nothing is installed until you choose **Install** (in the notification or the ⚙️ menu).
The download is installed only if it carries a valid signature from the project's release key, whose
public half is built into the app: a file swapped on GitHub or in transit is refused. The check
sends only an anonymous request to GitHub's API.

The relay Worker in your Cloudflare account follows on its own if **Relay Updates** is on; otherwise
with **Update relay** in the Email tab.

## Security model

- Secrets live only in the login Keychain, in items this app created (other apps need your
  permission to read them), and are in memory only while the popover is open and unlocked.
- Touch ID or Mac password lock; relocks after 5 idle minutes, on sleep, screen saver, screen lock
  and user switch. Turning the lock off needs Touch ID too, and the choice is kept in the Keychain.
- The popover is excluded from screenshots and screen sharing. Hardened runtime.
- Cloudflare API tokens are used for setup and not stored, unless you tick "Keep on this Mac for 24 hours":
  then the token stays in the login Keychain until that day ends, you press Forget, or Cloudflare refuses it.
- **Relay Updates** keeps a separate, limited token (Workers Scripts edit, zone read) in the login Keychain
  until you turn it off. Anyone able to read your Keychain could change the relay Worker with it; they
  could already read your 2FA secrets and relay key, so the extra exposure is small.
- A failed Keychain read blocks all writes, so a bad read can never wipe stored accounts.

Found a vulnerability? See [SECURITY.md](SECURITY.md).

## Build from source

Requires macOS 14+, Xcode command line tools (Swift 5.10+) and Node 20+ (for the Worker tests).

```sh
./build.sh signing    # optional: finds your certificates, writes git-ignored signing.local
./build.sh            # checks + tests + release build -> dist/PersonalTools.app
./build.sh install    # also installs to ~/Applications and launches it
./build.sh dmg        # also builds the DMG; notarizes it when a Developer ID and notary profile are set
tools/render_screenshots.sh   # README screenshots from sample data -> docs/screenshots/
swift tools/make_icons.swift  # app, menu bar-sized and extension icons from code
```

The screenshots come from a debug-only render mode that fills every screen with made-up sample data
held in memory. It never reads the Keychain, and the real popover stays excluded from screen capture.

Signing identities and the Developer ID team are never hard-coded. Without `signing.local` the app is signed ad-hoc, which works but makes the Keychain ask again
after every rebuild. If you fork the app, also change the bundle ID in `Resources/Info.plist` and
the Keychain service names, so your build doesn't share data with this one.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Code follows strict rules, checked by `tools/strict_check_swift.py` (run by `build.sh`):
files ≤300 lines split by behaviour, functions ≤30 lines, nesting ≤2, ≤3 parameters,
intent-revealing names, English code and comments, comments only for rationale.

Add a tool: a case in `App/Tool.swift` and its code under `Sources/PersonalTools/Tools/<Name>/`.

## License

Personal Tools is licensed under the **GNU Affero General Public License v3.0** ([LICENSE](LICENSE)).
You may use, modify and share it, including commercially, as long as any modified version you
distribute or run as a network service is also released under the AGPL-3.0 with its source.

**Commercial license.** If you want to use Personal Tools, or code from it, in a product without
releasing your source under the AGPL, a commercial license is available. Contact
[@ppabcd on GitHub](https://github.com/ppabcd).

Contributions are accepted under the terms in [CONTRIBUTING.md](CONTRIBUTING.md).
