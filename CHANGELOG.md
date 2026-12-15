# Changelog

## 3.0.0

### Added
- Linux edition: `99SAK.sh`, a single-file bash twin with 181 commands, fix flows, software install, diagnostics, HTML report, CLI verbs and self test.
- Diagnostics and Stats category (G): live dashboard, step-by-step connectivity check, health score, hardware inventory with serial number, TPM and Secure Boot, SMART and SSD wear, battery wear, thermal zones, crash and BSOD history, boot performance, license info, HTML system report.
- Online/offline detection in the header on every screen (ONLINE with latency, LIMITED, OFFLINE).
- Fix Flows category (K): 14 one-click repair batches that run in their own elevated window with per-step status, timing, logging and a summary.
- Software Downloads category (S): 40 programs from official vendor sources with SHA256 and Authenticode publisher checks, batch download, winget alternative and a link checker.
- More than 40 new commands, including speed test, ping monitor with jitter, MTU discovery, TCP port test, proxy view and reset, DNS reset to DHCP, Quad9, gpresult, largest files, reboot into BIOS or WinRE, local administrators, failed logons, Defender exclusions, third-party scheduled tasks, SMBv1 check, admin console launcher, password generator, file hash and signature.
- Navigation: direct jump with command codes (`A7`) from any menu, typed words fall through to search, `R` repeats, `?`/F1 help, run-again prompt after each command.
- Save command output: press `S` after any command, or use `run ... -Save` (`--save` on Linux), to write the exact on-screen output to a .txt file with a header (command, time, host, user) in the reports folder.
- Command line verbs: `flow`, `run`, `report`, `download`, `status`, `list`, `selftest`. The launcher passes arguments through elevation.
- Self test now validates every command handler, compiles and parses every fix flow and checks the software catalog.
- New easter eggs, achievements and date-based greetings.
- CI on GitHub Actions, MIT license, generated reference docs.

### Changed
- Interface: status bar with CPU, RAM and disk bars, admin and connectivity chips, two-column menus, key-hint footer.
- Menus, search and docs are generated from one command index.
- Reports go to `Desktop\99SAK-Reports` instead of loose files on the Desktop.
- The desktop shortcut is no longer created automatically; it is opt-in (`D3`).
- New SMB shares grant Everyone read (or change) access instead of full control.
- The v1 script was removed from the tree (it remains in git history).

### Fixed
- Elevation relaunched the Safety module instead of the main script.
- Actions were counted twice in the session summary.
- Utilities menu showed overlapping sections.
- Startup cleaner crashed on entries without a command.
- Non-ASCII characters in data files displayed incorrectly on Windows PowerShell 5.1.

## 2.2
- Desktop shortcut on first launch, self-test mode, `.gitignore`.

## 2.1
- Five guided safety workflows: health check, system repair, network reset, malware triage, safety backup.

## 2.0
- Modular architecture (UI, Logging, Safety, Workflows), 126 tools in 6 categories, logging with session IDs, search, Boss Key, debloat category.

## 1.x
- Original single-file script with 99 commands in 5 categories.
