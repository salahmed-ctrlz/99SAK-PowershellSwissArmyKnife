# Contributing

Thanks for helping improve 99SAK. Issues and pull requests are welcome.

## Ground rules

- Keep it portable: no external modules, no installers, nothing that has to be downloaded for the tool itself to run.
- Windows code must run on Windows PowerShell 5.1. Avoid `??`, `?:`, `&&`/`||` pipeline chains and other PowerShell 7-only syntax.
- Keep every `.ps1`, `.psm1` and `.json` file plain ASCII. Windows PowerShell 5.1 reads files without a byte order mark as ANSI.
- Anything that changes the system must call `Confirm-Action` first. Risky changes should also call `New-SafetyRestorePoint`.
- Call `Track-Action` once per command so it appears in history, logs and the session summary.
- Software sources must be official: the vendor's own domain, the vendor's own GitHub repository, or the distribution's repositories. No mirrors or third-party download sites.

## How the Windows edition is organized

`99SAK.ps1` holds the command functions and one table, `$script:CommandIndex`. Each entry has a category, a number, a group heading, a description and a scriptblock. Menus, search, direct jump codes, `99SAK.bat list`, the self test and `docs/COMMANDS.md` are all built from that table.

Modules:

| Module | Role |
|---|---|
| `UI.psm1` | Header, status bar, menus, input, prompts |
| `Logging.psm1` | Log file, rotation, log viewer, session summary |
| `Safety.psm1` | Elevation, restore points, output folder |
| `Diagnostics.psm1` | Connectivity detection, stats, health score, HTML report |
| `Flows.psm1` | Fix flow catalog and the runner generator |
| `Downloads.psm1` | Software resolution, transfer, hash and signature checks |
| `Workflows.psm1` | Guided safety workflows |
| `Fun.psm1` | Easter eggs |

## Adding a command

1. Write a function in the matching section of `99SAK.ps1` (for example `Net-Something`).
2. Add one line to `$script:CommandIndex` with the next free number in its category.
3. If the command runs a long native tool with its own progress bar or prompt (like SFC or chkdsk), add `Live=$true` to its entry so the tool keeps drawing directly to the console. Other commands have their output captured so `S` can save it.
4. Run `pwsh ./99SAK.ps1 selftest` (or `99SAK.bat selftest`).

For Linux, write a function in `99SAK.sh` and add one `reg` line in `register_all`, then run `./99SAK.sh selftest`.

## Adding a fix flow

Windows: add an entry to `$script:FlowCatalog` in `modules/Flows.psm1`. Steps are scriptblocks; they are written into a standalone runner script, so they can only use the helpers defined in the runner header (`Save-Url`, `Assert-MicrosoftSigned`, `Get-FolderSize`, `Test-FlowInternet`) and built-in cmdlets.

Linux: add a line to `FLOWS` and a matching `case` branch in `flow_steps` with `label|command` lines.

The self tests compile and parse every flow.

## Adding a program to the downloads

Windows: add an item to `data/downloads.json` with one or more sources (`direct`, `github`, `scrape`), the expected Authenticode signer and the winget ID if there is one. Use the `C` key in the Software menu to check every link.

Linux: add a line to `SOFTWARE` in `99SAK.sh` with the package names per package manager and any vendor .deb/.rpm, GitHub or Flathub source.

## Before opening a pull request

```powershell
pwsh ./99SAK.ps1 selftest
Invoke-ScriptAnalyzer -Path ./99SAK.ps1, ./modules -Severity Error
```

```bash
shellcheck -S warning 99SAK.sh
./99SAK.sh selftest
```

Regenerate the reference docs if you changed commands, flows or software (`docs/`).
