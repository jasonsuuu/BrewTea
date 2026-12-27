# Test Fixtures

Captured from `Homebrew 7.0.22-153-g7b69e9a` on macOS 15 (arm64) with read-only commands:

| File | Command |
| --- | --- |
| `info_formula.json` | `HOMEBREW_NO_AUTO_UPDATE=1 brew info --json=v2 --formula dav1d` |
| `info_cask.json` | `HOMEBREW_NO_AUTO_UPDATE=1 brew info --json=v2 --cask iina` |
| `payload_formula.json` | `HOMEBREW_NO_AUTO_UPDATE=1 brew info --json=v2 --formula wget` (remote API payload) |
| `outdated.json` | `HOMEBREW_NO_AUTO_UPDATE=1 brew outdated --json=v2` |
| `tap_info.json` | `brew tap-info --json xcodesorg/made` |
| `services.json` | `brew services list --json` (no services registered on the capture machine → `[]`) |
| `services_sample.json` | Hand-written single entry following the brew 7 `services list --json` schema (for non-empty parsing coverage) |

No package or service state was modified while capturing these fixtures.
