# Security policy

Personal Tools holds 2FA secrets and relays one-time codes, so security reports are taken seriously.

## Reporting a vulnerability

Please **don't open a public issue**. Use GitHub's private vulnerability reporting instead:
**Security → Report a vulnerability** on this repository.

Include what you found, how to reproduce it, and what an attacker could do with it.
You'll get an acknowledgement within a few days. Please give a reasonable time to fix the issue
before disclosing it publicly.

## In scope

- Reading 2FA secrets, backup keys or relay keys without the owner's Touch ID / password
- Getting codes through the browser extension bridge from anything other than the owner's browser
- Decrypting backups or relayed codes without the corresponding key
- Making the relay Worker accept mail from senders the owner didn't allow
- Anything that sends secrets off the Mac other than as described in the README
- Getting the in-app updater to install anything not signed with the release key

## Out of scope

- Attacks that need an already compromised macOS user account with full disk access or root
- Other programs running as the same macOS user. They can, for example, edit the unpacked browser
  extension in `~/Library/Application Support/id.rezajuliandri.personaltools/BrowserExtension`
  (the browser still trusts it by its pinned ID) or start a browser themselves. The app makes this
  harder (signature checks on both ends of the local socket, Keychain items only it created) but
  doesn't claim to stop it.
- Social engineering of the owner
- Issues in Cloudflare, Google or Apple services themselves
