# Software downloads

The Software category installs common programs on machines that have no working browser. Only official vendor sources are used.

## Windows

Each program lists one or more sources, tried in order:

- **Vendor URL**: a fixed download link published by the vendor.
- **Vendor GitHub releases**: the latest stable release asset from the vendor's own GitHub repository.
- **Vendor download page**: the vendor's own download index, with the highest version number picked automatically.

After the download, 99SAK prints the SHA256 hash and checks the Authenticode signature against the expected publisher. A mismatch is reported in red and the installer is not run unless you confirm. If winget is installed, every program with a winget ID can be installed that way instead. Files are saved to `Downloads\99SAK`.

Batch download: type several numbers separated by commas, for example `1,5,9`. The `C` key checks every link without downloading anything (useful for maintainers).

| ID | Program | Category | Sources | Expected signer | winget |
|---|---|---|---|---|---|
| `chrome` | Google Chrome | Browsers | vendor URL, vendor URL | Google | `Google.Chrome` |
| `firefox` | Mozilla Firefox | Browsers | vendor URL | Mozilla | `Mozilla.Firefox` |
| `brave` | Brave Browser | Browsers | GitHub brave/brave-browser, vendor URL | Brave Software | `Brave.Brave` |
| `opera` | Opera | Browsers | vendor URL | Opera | `Opera.Opera` |
| `malwarebytes` | Malwarebytes | Security | vendor URL | Malwarebytes | `Malwarebytes.Malwarebytes` |
| `adwcleaner` | Malwarebytes AdwCleaner | Security | vendor URL | Malwarebytes | `Malwarebytes.AdwCleaner` |
| `msert` | Microsoft Safety Scanner | Security | vendor URL | Microsoft Corporation | - |
| `eset-online` | ESET Online Scanner | Security | vendor URL | ESET | - |
| `anydesk` | AnyDesk | Remote support | vendor URL | AnyDesk | `AnyDesk.AnyDesk` |
| `teamviewer-qs` | TeamViewer QuickSupport | Remote support | vendor URL | TeamViewer | - |
| `teamviewer` | TeamViewer (full) | Remote support | vendor URL | TeamViewer | `TeamViewer.TeamViewer` |
| `rustdesk` | RustDesk | Remote support | GitHub rustdesk/rustdesk | - | `RustDesk.RustDesk` |
| `sysinternals` | Sysinternals Suite | Sysadmin tools | vendor URL | - | - |
| `autoruns` | Autoruns | Sysadmin tools | vendor URL | - | - |
| `procexp` | Process Explorer | Sysadmin tools | vendor URL | - | - |
| `tcpview` | TCPView | Sysadmin tools | vendor URL | - | - |
| `putty` | PuTTY | Sysadmin tools | vendor URL | Simon Tatham | `PuTTY.PuTTY` |
| `wireshark` | Wireshark | Sysadmin tools | vendor page | Wireshark | `WiresharkFoundation.Wireshark` |
| `notepadpp` | Notepad++ | Sysadmin tools | GitHub notepad-plus-plus/notepad-plus-plus | Notepad++ | `Notepad++.Notepad++` |
| `7zip` | 7-Zip | Sysadmin tools | GitHub ip7z/7zip | - | `7zip.7zip` |
| `everything` | Everything | Sysadmin tools | vendor page | voidtools | `voidtools.Everything` |
| `pwsh` | PowerShell 7 | Sysadmin tools | GitHub PowerShell/PowerShell | Microsoft Corporation | `Microsoft.PowerShell` |
| `terminal` | Windows Terminal | Sysadmin tools | GitHub microsoft/terminal | Microsoft Corporation | `Microsoft.WindowsTerminal` |
| `winget` | winget (App Installer) | Sysadmin tools | GitHub microsoft/winget-cli | Microsoft Corporation | - |
| `git` | Git for Windows | Sysadmin tools | GitHub git-for-windows/git | Johannes Schindelin | `Git.Git` |
| `vscode` | Visual Studio Code | Sysadmin tools | vendor URL | Microsoft Corporation | `Microsoft.VisualStudioCode` |
| `rufus` | Rufus | Sysadmin tools | GitHub pbatard/rufus | Akeo | `Rufus.Rufus` |
| `ventoy` | Ventoy | Sysadmin tools | GitHub ventoy/Ventoy | - | - |
| `speedtest` | Speedtest CLI (Ookla) | Sysadmin tools | vendor URL | - | `Ookla.Speedtest.CLI` |
| `vcredist-x64` | Visual C++ 2015-2022 (x64) | Runtimes | vendor URL | Microsoft Corporation | `Microsoft.VCRedist.2015+.x64` |
| `vcredist-x86` | Visual C++ 2015-2022 (x86) | Runtimes | vendor URL | Microsoft Corporation | `Microsoft.VCRedist.2015+.x86` |
| `directx` | DirectX End-User Runtime | Runtimes | vendor URL | Microsoft Corporation | `Microsoft.DirectX` |
| `dotnet8` | .NET 8 Desktop Runtime (x64) | Runtimes | vendor URL | Microsoft Corporation | `Microsoft.DotNet.DesktopRuntime.8` |
| `temurin` | Java (Eclipse Temurin 21 JRE) | Runtimes | vendor URL | - | `EclipseAdoptium.Temurin.21.JRE` |
| `vlc` | VLC media player | Media and communication | vendor page | VideoLAN | `VideoLAN.VLC` |
| `sumatra` | SumatraPDF | Media and communication | vendor page | - | `SumatraPDF.SumatraPDF` |
| `zoom` | Zoom Workplace | Media and communication | vendor URL | Zoom | `Zoom.Zoom` |
| `discord` | Discord | Media and communication | vendor URL | Discord | `Discord.Discord` |
| `steam` | Steam | Media and communication | vendor URL | Valve | `Valve.Steam` |
| `keepassxc` | KeePassXC | Media and communication | GitHub keepassxreboot/keepassxc | - | `KeePassXCTeam.KeePassXC` |

Command line: `99SAK.bat download <id>`, for example `99SAK.bat download brave`.

## Linux

Linux sources are tried in this order:

1. The distribution's own repositories (apt, dnf, yum, pacman, zypper or apk).
2. The vendor's own .deb or .rpm (for example Google Chrome, VS Code, Zoom, TeamViewer).
3. The vendor's GitHub release (RustDesk, PowerShell).
4. The vendor's official install script (Brave), only after you confirm.
5. Flathub, when flatpak is installed.

Downloaded packages get their SHA256 printed, and RPM signatures are checked with `rpm -K`. `D` followed by a number downloads the package file only, without installing it.

| ID | Program | Category |
|---|---|---|
| `firefox` | Mozilla Firefox | Browsers |
| `chrome` | Google Chrome | Browsers |
| `brave` | Brave Browser | Browsers |
| `chromium` | Chromium | Browsers |
| `clamav` | ClamAV antivirus | Security |
| `rkhunter` | rkhunter rootkit scanner | Security |
| `chkrootkit` | chkrootkit | Security |
| `lynis` | Lynis security auditor | Security |
| `rustdesk` | RustDesk remote desktop | Remote support |
| `teamviewer` | TeamViewer | Remote support |
| `remmina` | Remmina RDP/VNC client | Remote support |
| `htop` | htop | Sysadmin tools |
| `btop` | btop | Sysadmin tools |
| `ncdu` | ncdu disk usage | Sysadmin tools |
| `nmap` | nmap | Sysadmin tools |
| `mtr` | mtr | Sysadmin tools |
| `iperf3` | iperf3 | Sysadmin tools |
| `tcpdump` | tcpdump | Sysadmin tools |
| `wireshark` | Wireshark | Sysadmin tools |
| `dnsutils` | dig / nslookup | Sysadmin tools |
| `smartmontools` | smartmontools (SMART) | Sysadmin tools |
| `sensors` | lm-sensors | Sysadmin tools |
| `tmux` | tmux | Sysadmin tools |
| `git` | Git | Sysadmin tools |
| `vscode` | Visual Studio Code | Sysadmin tools |
| `pwsh` | PowerShell 7 | Sysadmin tools |
| `timeshift` | Timeshift snapshots | Sysadmin tools |
| `gparted` | GParted | Sysadmin tools |
| `p7zip` | 7-Zip (p7zip) | Sysadmin tools |
| `java` | Java runtime (OpenJDK) | Runtimes |
| `wine` | Wine (run Windows apps) | Runtimes |
| `vlc` | VLC media player | Media and communication |
| `libreoffice` | LibreOffice | Media and communication |
| `keepassxc` | KeePassXC | Media and communication |
| `zoom` | Zoom | Media and communication |
| `discord` | Discord | Media and communication |
| `steam` | Steam | Media and communication |
| `spotify` | Spotify | Media and communication |

Command line: `./99SAK.sh download <id>`.
