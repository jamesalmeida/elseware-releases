# Elseware releases

Release feeds and downloads for Elseware for Mac, Windows, and Linux. Source is private.

- Mac Sparkle appcast: `appcast.xml` (served from `https://raw.githubusercontent.com/jamesalmeida/elseware-releases/main/appcast.xml`)
- Windows appcast: `windows-appcast.json`
- Linux appcast: `linux-appcast.json`, installed with `install-linux.sh`
  (`curl -fsSL https://raw.githubusercontent.com/jamesalmeida/elseware-releases/main/install-linux.sh | sh`)
- Downloads: the **Releases** page, one `mac-<version>-<build>`, `win-<version>-<build>`, or `linux-<version>-<build>` release per build.

Every update is signed with Developer ID, notarized by Apple, and signed with Elseware's EdDSA update key. Windows and Linux builds carry the same Ed25519 signature scheme. This repository is written only by the release script; don't edit `appcast.xml` or the appcast JSON files by hand.

<!-- docs-synced-through: 549981f (2026-12-29) -->
