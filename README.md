# 99SAK - Swiss Army Knife for IT

[![CI](https://github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife/actions/workflows/ci.yml/badge.svg)](https://github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6)
![Linux](https://img.shields.io/badge/Linux-bash%204%2B-333333)

A portable, single-folder toolkit for IT technicians, help desk and system administrators. Run it with one click, approve the admin prompt, and get more than 200 tested commands for diagnosing, repairing and hardening a machine. It works with nothing installed and keeps working when the machine has no internet.

There are two editions with the same layout and features:

- **Windows**: `99SAK.bat` + PowerShell 5.1 (built into every Windows 10 and 11) or PowerShell 7.
- **Linux**: `99SAK.sh`, a single bash file for Debian/Ubuntu, Fedora/RHEL, Arch, openSUSE and Alpine.

Developed by **Salah Eddine Medkour** - [salaheddinemedkour.me](https://salaheddinemedkour.me)

---

## Contents

- [Highlights](#highlights)
- [Quick start](#quick-start)
- [Navigation](#navigation)
- [Categories](#categories)
- [Fix flows](#fix-flows)
- [Software downloads](#software-downloads)
- [Diagnostics and online detection](#diagnostics-and-online-detection)
- [Command line](#command-line)
- [Safety](#safety)
- [Logs and reports](#logs-and-reports)
- [Requirements](#requirements)
- [Project structure](#project-structure)
- [Development](#development)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## Highlights

- **One click, admin by default.** The launcher asks for elevation and passes any arguments through.
- **Live status bar.** Every screen shows admin state, ONLINE/LIMITED/OFFLINE with latency, and CPU, RAM and disk usage.
- **Fast navigation.** Open a category with one letter, run any command from anywhere with its code (`A7`), search by typing a word, repeat the last command with `R`.
- **Fix flows.** 14 one-click repair batches (network, DNS, slow PC, DirectX and gaming, Windows Update, printer, audio and more) that run in their own window with per-step results.
- **Software without a browser.** 40 popular programs (Chrome, Firefox, Brave, Malwarebytes, AnyDesk, Sysinternals, 7-Zip, VLC and more) downloaded from official vendor sources, then hash- and signature-checked.
- **Diagnostics.** Live dashboard, hardware inventory with serial number, SMART and SSD wear, battery wear, crash and BSOD history, boot times, a health score and a full HTML system report.
- **Safe by design.** Changes need typed confirmation, risky ones create a restore point first, and everything is logged.
- **Save the evidence.** Press `S` after any diagnostic to save its exact output to a text file for the ticket or the client.
- **Scriptable.** `99SAK.bat flow dns`, `99SAK.bat run G6,G7 -Save`, `99SAK.bat report` for use in RMM tools, deployment scripts and runbooks.

## Quick start

### Windows

1. Download or clone this repository and keep the folder together.
2. Double-click `99SAK.bat`.
3. Approve the User Account Control prompt.

No installation, no execution policy change. The launcher runs the script with `-ExecutionPolicy Bypass` for that session only.

### Linux

```bash
git clone https://github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife.git
cd 99SAK-PowershellSwissArmyKnife
./99SAK.sh
```

The script re-launches itself with `sudo` (or `pkexec`) when it is not already running as root.

## Navigation

| Input | Action |
|---|---|
| `A` to `G`, `K`, `S`, `W` | Open a category |
| `A7` or `a 7` | Run command 7 of category A directly, from any menu |
| `/` or `/dns` | Search every command, flow and program |
| Any word | A word that is not a menu key is treated as a search |
| `R` | Repeat the last command |
| `S` (after a command) | Save that command's full output to a .txt file |
| `H` | Command history for this session |
| `L` | Logs and reports |
| `?` or `F1` | Help screen |
| `B` or `Esc` | Back |
| `Q` | Quit and show the session summary |
| `Ctrl+B` (Windows) / `Ctrl+C` (Linux) | Exit immediately from anywhere |

After a command finishes, press Enter to stay in the category, `S` to save its output to a file, `R` to run it again or `B` to go back to the main menu.

## Categories

| Key | Category | Windows | Linux | Examples |
|---|---|---|---|---|
| A | Networking | 42 | 36 | DNS presets and reset to DHCP, ping monitor with jitter, speed test, MTU discovery, port test, proxy reset, Wi-Fi report |
| B | System Maintenance | 38 | 28 | cleanup, SFC and DISM, services, gpupdate and gpresult, largest files, reboot into BIOS or WinRE |
| C | Security and Privacy | 33 | 20 | scored audit, local admins, failed logons, Defender exclusions, third-party scheduled tasks, SMBv1, RDP |
| D | Utilities | 23 | 15 | admin console launcher, users, password generator, file hash and signature, registry backup |
| E | Shares, Drives, Time | 9 | 9 | SMB shares, mapped drives, time sync, backups |
| F | Debloat and Tweaks | 13 | 9 | bloatware removal, telemetry, startup review, visual performance |
| G | Diagnostics and Stats | 16 | 13 | live dashboard, connectivity check, health score, hardware, SMART, battery, crash history, HTML report |
| K | Fix Flows | 14 | 13 | one-click repair batches in a separate window |
| S | Software Downloads | 40 | 38 | browsers, security scanners, remote support, sysadmin tools, runtimes |
| W | Safety Workflows | 5 | 3 | guided health check, repair, network reset, malware triage, backup |

Full list with every command code: [docs/COMMANDS.md](docs/COMMANDS.md).

## Fix flows

A fix flow is a batch of related repair commands for one common problem. Each one shows its steps before it runs, then opens a separate window that runs the steps, prints the output and time of each, logs everything and finishes with a pass/fail summary.

| ID | Fixes |
|---|---|
| `network` | No internet, APIPA address, broken stack after VPN or malware removal (Winsock, TCP/IP, proxy, DHCP, adapters) |
| `dns` | Sites not loading while IPs work, stale records, hosts file overrides |
| `slow` | Sluggish machine and low disk space (temp, caches, Delivery Optimization, WinSxS, TRIM) |
| `directx` | Games crashing, missing d3dx9/xinput/MSVCP DLLs, shader stutter, old GPU driver |
| `update` | Windows Update stuck or failing (services, SoftwareDistribution, catroot2, BITS) |
| `printer` | Jobs stuck in the queue, spooler crashing |
| `audio` | No sound, missing output device |
| `store` | Microsoft Store or built-in apps not opening or not installing |
| `explorer` | Frozen taskbar, Start menu not opening, broken icons |
| `time` | Clock drift, certificate errors, domain logon failures from time skew |
| `search` | Windows Search returning nothing |
| `disk` | Disk errors and suspected failing drives (online scan, no reboot) |
| `integrity` | Corrupted system files (DISM + SFC) |
| `bluetooth` | Bluetooth missing or devices not pairing |

The Linux edition has the same idea, adapted to Linux (`network`, `dns`, `slow`, `graphics`, `packages`, `printer`, `audio`, `bluetooth`, `time`, `disk`, `integrity`, `desktop`, `search`). Every step of every flow is listed in [docs/FLOWS.md](docs/FLOWS.md).

## Software downloads

Built for the machine that has no working browser. Pick one program or several (`1,5,9`) and 99SAK downloads them from official sources only:

- vendor download URLs (Google, Mozilla, Malwarebytes, Microsoft, TeamViewer, AnyDesk and others),
- the vendor's own GitHub releases, resolved to the latest stable version (Brave, 7-Zip, Notepad++, PowerShell, Git, Rufus and others),
- the vendor's own download page, with the newest version picked automatically (VLC, Wireshark, Everything).

Every file is hashed (SHA256) and its Authenticode signature is checked against the expected publisher before you are offered to run it. On Windows, winget can be used instead when available. On Linux the distribution's repositories are used first, then the vendor's .deb/.rpm, GitHub release, install script or Flathub.

The full catalog, sources and expected signers are in [docs/SOFTWARE.md](docs/SOFTWARE.md).

## Diagnostics and online detection

The header probes connectivity on every screen (cached for 30 seconds) and shows one of:

- **ONLINE 23ms**: the internet is reachable by IP and DNS works,
- **LIMITED**: the internet is reachable but DNS fails, or a captive portal intercepts traffic,
- **OFFLINE**: no adapter, no route, or no internet path.

`G2` runs the full connectivity check step by step (adapter, APIPA, gateway, internet by IP, DNS, captive portal, proxy) and suggests the matching fix flow. Other diagnostics include the live dashboard (`G1`), health score (`G3`), hardware inventory with serial number and TPM/Secure Boot (`G6`), storage health with SMART, temperature and wear (`G7`), battery wear (`G8`), crash and BSOD history (`G11`), boot performance (`G12`) and the full HTML report (`G16`), which also works in a light or dark theme in any browser.

## Command line

| Windows | Linux | Does |
|---|---|---|
| `99SAK.bat` | `./99SAK.sh` | Interactive menu |
| `99SAK.bat flow dns` | `./99SAK.sh flow dns` | Run a fix flow in its own window |
| `99SAK.bat run A7,G3` | `./99SAK.sh run A7,G3` | Run commands by code, then exit |
| `99SAK.bat run G6,G7 -Save` | `./99SAK.sh run G6,G7 --save` | Same, and save each command's output to a .txt file |
| `99SAK.bat report` | `./99SAK.sh report` | Write the HTML system report |
| `99SAK.bat download brave` | `./99SAK.sh download brave` | Download (Windows) or install (Linux) one program |
| `99SAK.bat status` | `./99SAK.sh status` | Exit code 0 when online, 1 when not |
| `99SAK.bat list` | `./99SAK.sh list` | Print every command code |
| `99SAK.bat selftest` | `./99SAK.sh selftest` | Non-destructive self test |

## Safety

- Anything that changes the system asks you to type `YES`.
- DNS changes, TCP/IP and Winsock resets, debloat, registry tweaks, RDP changes and moderate-risk fix flows create a System Restore point first.
- Downloads are checked by hash and publisher signature before they can run.
- New SMB shares give Administrators full access and Everyone read access by default, never Everyone full control.
- Nothing is installed and nothing runs at startup. The desktop shortcut is opt-in (`D3`).

## Logs and reports

- Every action is logged to `Logs\yyyy-MM-dd.log` next to the script, with timestamp, level, session ID, user and host. Logs older than 30 days are archived automatically.
- **Save any command's output**: press `S` after a command (or add `-Save` / `--save` to `run`). The exact text shown on screen, tables included, is written to a .txt file with a header naming the command, time, host and user, ready to attach to a ticket. For SFC, DISM, chkdsk and downloads the live progress stays on screen and 99SAK's own status lines are saved.
- Reports, exports, saved outputs and screenshots go to `Desktop\99SAK-Reports` (Linux: `~/99SAK-Reports`).
- Downloads go to `Downloads\99SAK`.
- `Q` shows a session summary: duration, action count, errors and the log path.

## Requirements

| | Windows | Linux |
|---|---|---|
| OS | Windows 10 1809+ or Windows 11 | Any systemd distribution; most commands also work without systemd |
| Shell | Windows PowerShell 5.1 or PowerShell 7 | bash 4 or newer |
| Rights | Administrator (requested automatically) | root via sudo or pkexec (requested automatically) |
| Dependencies | None | coreutils, iproute2; optional tools are detected and used when present |

## Project structure

```
99SAK-PowershellSwissArmyKnife/
  99SAK.bat               Windows launcher: elevation and argument pass-through
  99SAK.ps1               Windows entry point: commands, command index, menus, CLI, self test
  99SAK.sh                Linux edition, single file
  modules/
    UI.psm1               Header, status bar, menus, input, Boss Key
    Logging.psm1          Log engine, rotation, log viewer, session summary
    Safety.psm1           Elevation, restore points, pre-flight checks, output folder
    Diagnostics.psm1      Connectivity detection, live stats, hardware, health score, HTML report
    Flows.psm1            Fix flow catalog and runner generator
    Downloads.psm1        Software catalog engine: resolve, download, verify
    Workflows.psm1        Guided safety workflows
    Fun.psm1              Easter eggs
  data/
    downloads.json        Software catalog with official sources
    bad_ports.json        Risky ports reference
    debloat_list.json     Bloatware, telemetry services, registry tweaks
  docs/                   Command, flow and software references
  legacy/v1/              The original v1 script, kept for reference
```

## Development

- **Self test**: `99SAK.bat selftest` (or `pwsh ./99SAK.ps1 selftest`) checks that every command handler resolves, compiles every fix flow and parses it, validates the software catalog and the data files. `./99SAK.sh selftest` does the same for the Linux edition. Neither changes anything on the system.
- **CI**: GitHub Actions runs the self test on Windows PowerShell 5.1 and PowerShell 7, PSScriptAnalyzer, shellcheck and the bash self test on every push.
- **Adding a command**: write the function, then add one line to `$script:CommandIndex` in `99SAK.ps1` (or one `reg` line in `99SAK.sh`). Menus, search, direct jump, `list` and the self test pick it up automatically. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Troubleshooting

**"Running scripts is disabled on this system"**
Use `99SAK.bat`. It passes `-ExecutionPolicy Bypass` for that session only. To run the `.ps1` directly: `PowerShell -NoProfile -ExecutionPolicy Bypass -File .\99SAK.ps1`.

**Downloaded from the internet and Windows blocks it**
Right-click the zip, Properties, tick Unblock, then extract. Or run `Get-ChildItem -Recurse | Unblock-File` in the folder.

**A command says a feature is not available**
Some features only exist on certain editions (BitLocker on Pro and above, `gpedit.msc` not on Home) or are replaced by third-party antivirus (Defender cmdlets). 99SAK reports this instead of failing.

**Module not found warning at startup**
Keep the `modules` and `data` folders next to `99SAK.ps1`.

**Linux: the flow runs in the same terminal**
A separate window needs tmux or a graphical session. Over SSH and on servers, flows run inline by design.

## Easter eggs

There are some. They are harmless.

## License

[MIT](LICENSE). Copyright (c) Salah Eddine Medkour.

Developer: **Salah Eddine Medkour** - [salaheddinemedkour.me](https://salaheddinemedkour.me) - [GitHub](https://github.com/salahmed-ctrlz) - [LinkedIn](https://www.linkedin.com/in/salah-eddine-medkour/)
