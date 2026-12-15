# Command reference

Generated from the live command index (`99SAK.bat list` and `./99SAK.sh list`). Every code can be typed directly at any menu prompt (for example `A7`) or passed on the command line (`99SAK.bat run A7,G3`).

## Windows (99SAK.bat / 99SAK.ps1)

228 commands.

### A - Networking

| Code | Command |
|---|---|
| `A1` | Show network adapters |
| `A2` | Enable a network adapter |
| `A3` | Disable a network adapter |
| `A4` | Restart a network adapter |
| `A5` | Full IP configuration (ipconfig /all) |
| `A6` | Release and renew DHCP lease |
| `A7` | Flush DNS cache |
| `A8` | Show DNS cache entries |
| `A9` | Set DNS: Cloudflare 1.1.1.1 |
| `A10` | Set DNS: Google 8.8.8.8 |
| `A11` | Set DNS: Quad9 9.9.9.9 (malware blocking) |
| `A12` | Set DNS: OpenDNS |
| `A13` | Set custom DNS servers |
| `A14` | Reset DNS to automatic (DHCP) |
| `A15` | DNS latency benchmark |
| `A16` | Ping a host |
| `A17` | Ping monitor (loss, jitter, stats) |
| `A18` | Traceroute |
| `A19` | Test a TCP port |
| `A20` | Internet speed test |
| `A21` | Public IP address |
| `A22` | Path MTU discovery |
| `A23` | DNS / nslookup query |
| `A24` | LAN device scanner (/24) |
| `A25` | Active TCP connections |
| `A26` | Listening ports with process |
| `A27` | Scan common ports on a host |
| `A28` | Check listening ports vs risky list |
| `A29` | Reset TCP/IP stack |
| `A30` | Reset Winsock catalog |
| `A31` | Show proxy settings |
| `A32` | Clear proxy settings |
| `A33` | Set network profile Private/Public |
| `A34` | ARP table |
| `A35` | Routing table |
| `A36` | Add a static route |
| `A37` | Remove a static route |
| `A38` | Saved Wi-Fi profiles |
| `A39` | Saved Wi-Fi passwords |
| `A40` | Wi-Fi signal and interface |
| `A41` | Wi-Fi history report (HTML) |
| `A42` | Export network info to .txt |

### B - System Maintenance

| Code | Command |
|---|---|
| `B1` | System info |
| `B2` | Disk usage (all drives) |
| `B3` | Temp folder sizes |
| `B4` | Uptime and memory |
| `B5` | Largest files in a folder |
| `B6` | Clean user temp |
| `B7` | Clean system temp |
| `B8` | Empty Recycle Bin |
| `B9` | Clear Windows Update cache |
| `B10` | Clear thumbnail cache |
| `B11` | Clear all caches |
| `B12` | Component store cleanup (WinSxS) |
| `B13` | Disk Cleanup (cleanmgr) |
| `B14` | Check disk (chkdsk) |
| `B15` | SFC /scannow |
| `B16` | DISM RestoreHealth |
| `B17` | Schedule memory diagnostic |
| `B18` | Reliability Monitor |
| `B19` | List running services |
| `B20` | Start a service |
| `B21` | Stop a service |
| `B22` | Restart a service |
| `B23` | Startup apps (registry) |
| `B24` | Scheduled tasks |
| `B25` | Windows Update service status |
| `B26` | Scan for Windows updates now |
| `B27` | Group Policy update (gpupdate /force) |
| `B28` | Group Policy result report (HTML) |
| `B29` | Power plan manager |
| `B30` | Optimize / defrag a drive |
| `B31` | Battery report (HTML) |
| `B32` | Energy efficiency report (HTML) |
| `B33` | Create a restore point |
| `B34` | Export system info to .txt |
| `B35` | Reboot into UEFI/BIOS setup |
| `B36` | Reboot into Advanced Startup (WinRE) |
| `B37` | Reboot now |
| `B38` | Shut down now |

### C - Security and Privacy

| Code | Command |
|---|---|
| `C1` | Security audit (scored) |
| `C2` | Local administrators |
| `C3` | Failed logons (24 h) |
| `C4` | Programs installed in last 14 days |
| `C5` | Third-party scheduled tasks |
| `C6` | Unsigned running processes |
| `C7` | Listening ports with process |
| `C8` | Top processes by CPU |
| `C9` | Defender status |
| `C10` | Defender quick scan |
| `C11` | Defender full scan |
| `C12` | Update Defender signatures |
| `C13` | Defender exclusions (persistence check) |
| `C14` | Enable firewall (all profiles) |
| `C15` | Disable firewall |
| `C16` | Active firewall rules |
| `C17` | Reset firewall to defaults |
| `C18` | Block a host |
| `C19` | Unblock a host |
| `C20` | View hosts entries |
| `C21` | Local user accounts |
| `C22` | Lock workstation |
| `C23` | UAC level |
| `C24` | Password policy |
| `C25` | Disable DiagTrack telemetry |
| `C26` | Clear recent files list |
| `C27` | Clear clipboard |
| `C28` | SMBv1 check / disable |
| `C29` | RDP status |
| `C30` | Enable or disable RDP |
| `C31` | Change RDP port |
| `C32` | BitLocker status |
| `C33` | Windows activation status |

### D - Utilities

| Code | Command |
|---|---|
| `D1` | Admin consoles quick launcher |
| `D2` | Open 99SAK reports folder |
| `D3` | Create 99SAK desktop shortcut |
| `D4` | Installed programs |
| `D5` | Top processes (CPU/RAM) |
| `D6` | Kill a process by name |
| `D7` | Restart Windows Explorer |
| `D8` | Create a local administrator |
| `D9` | Remove a local user |
| `D10` | Change a local user password |
| `D11` | Generate a strong password |
| `D12` | Hash and signature of a file |
| `D13` | Screenshot to reports folder |
| `D14` | Set time zone |
| `D15` | Recent system event errors |
| `D16` | Export full system info |
| `D17` | Disable a PnP device |
| `D18` | Eject CD/DVD |
| `D19` | Mount ISO |
| `D20` | Dismount ISO |
| `D21` | Open Registry Editor |
| `D22` | Back up HKLM to .reg |
| `D23` | Import a .reg file |

### E - Shares, Drives, Time

| Code | Command |
|---|---|
| `E1` | Show SMB shares |
| `E2` | Create an SMB share |
| `E3` | Remove an SMB share |
| `E4` | Map a network drive |
| `E5` | Unmap a network drive |
| `E6` | Sync system time |
| `E7` | Export ARP cache |
| `E8` | Hibernate on / off |
| `E9` | Back up the 99SAK folder to .zip |

### F - Debloat and Tweaks

| Code | Command |
|---|---|
| `F1` | List bloatware with status |
| `F2` | Remove Xbox components |
| `F3` | Remove games (Candy Crush, etc.) |
| `F4` | Remove productivity bloat |
| `F5` | Remove Cortana and Tips |
| `F6` | Remove media apps |
| `F7` | Remove OneDrive |
| `F8` | Telemetry services |
| `F9` | Startup app review and export |
| `F10` | Visual effects: performance mode |
| `F11` | Visual effects: restore defaults |
| `F12` | Disable Bing in Start search |
| `F13` | Apply curated registry tweaks |

### G - Diagnostics and Stats

| Code | Command |
|---|---|
| `G1` | Live performance dashboard |
| `G2` | Online / offline connectivity check |
| `G3` | Quick health score |
| `G4` | Top CPU and memory consumers |
| `G5` | Network throughput sample |
| `G6` | Hardware inventory and serial number |
| `G7` | Storage health (SMART, wear, temp) |
| `G8` | Battery health and wear |
| `G9` | Thermal zones |
| `G10` | Devices with problems |
| `G11` | Crash, BSOD and shutdown history |
| `G12` | Boot performance |
| `G13` | Recently installed updates |
| `G14` | Pending reboot check |
| `G15` | Windows license and product key |
| `G16` | Full HTML system report |

### K - Fix Flows

| Code | Command |
|---|---|
| `K1` | Fix flow: Network connectivity repair |
| `K2` | Fix flow: DNS resolution repair |
| `K3` | Fix flow: Slow PC tune-up |
| `K4` | Fix flow: DirectX and gaming repair |
| `K5` | Fix flow: Windows Update reset |
| `K6` | Fix flow: Printer and spooler repair |
| `K7` | Fix flow: Audio repair |
| `K8` | Fix flow: Microsoft Store and apps repair |
| `K9` | Fix flow: Explorer, taskbar and Start menu repair |
| `K10` | Fix flow: Time and clock sync repair |
| `K11` | Fix flow: Windows Search index rebuild |
| `K12` | Fix flow: Disk check (online scan) |
| `K13` | Fix flow: System file integrity repair |
| `K14` | Fix flow: Bluetooth repair |

### S - Software Downloads

| Code | Command |
|---|---|
| `S1` | Download Google Chrome |
| `S2` | Download Mozilla Firefox |
| `S3` | Download Brave Browser |
| `S4` | Download Opera |
| `S5` | Download Malwarebytes |
| `S6` | Download Malwarebytes AdwCleaner |
| `S7` | Download Microsoft Safety Scanner |
| `S8` | Download ESET Online Scanner |
| `S9` | Download AnyDesk |
| `S10` | Download TeamViewer QuickSupport |
| `S11` | Download TeamViewer (full) |
| `S12` | Download RustDesk |
| `S13` | Download Sysinternals Suite |
| `S14` | Download Autoruns |
| `S15` | Download Process Explorer |
| `S16` | Download TCPView |
| `S17` | Download PuTTY |
| `S18` | Download Wireshark |
| `S19` | Download Notepad++ |
| `S20` | Download 7-Zip |
| `S21` | Download Everything |
| `S22` | Download PowerShell 7 |
| `S23` | Download Windows Terminal |
| `S24` | Download winget (App Installer) |
| `S25` | Download Git for Windows |
| `S26` | Download Visual Studio Code |
| `S27` | Download Rufus |
| `S28` | Download Ventoy |
| `S29` | Download Speedtest CLI (Ookla) |
| `S30` | Download Visual C++ 2015-2022 (x64) |
| `S31` | Download Visual C++ 2015-2022 (x86) |
| `S32` | Download DirectX End-User Runtime |
| `S33` | Download .NET 8 Desktop Runtime (x64) |
| `S34` | Download Java (Eclipse Temurin 21 JRE) |
| `S35` | Download VLC media player |
| `S36` | Download SumatraPDF |
| `S37` | Download Zoom Workplace |
| `S38` | Download Discord |
| `S39` | Download Steam |
| `S40` | Download KeePassXC |

## Linux (99SAK.sh)

181 commands.

### A - Networking

| Code | Command |
|---|---|
| `A1` | Show network interfaces |
| `A2` | Bring an interface up |
| `A3` | Bring an interface down |
| `A4` | Restart an interface |
| `A5` | Full IP configuration |
| `A6` | Release and renew DHCP lease |
| `A7` | Flush DNS cache |
| `A8` | DNS cache statistics |
| `A9` | Set DNS: Cloudflare 1.1.1.1 |
| `A10` | Set DNS: Google 8.8.8.8 |
| `A11` | Set DNS: Quad9 9.9.9.9 |
| `A12` | Set custom DNS servers |
| `A13` | Reset DNS to automatic (DHCP) |
| `A14` | DNS latency benchmark |
| `A15` | Ping a host |
| `A16` | Ping monitor (loss and stats) |
| `A17` | Traceroute / mtr |
| `A18` | Test a TCP port |
| `A19` | Internet speed test |
| `A20` | Public IP address |
| `A21` | Path MTU discovery |
| `A22` | DNS lookup |
| `A23` | LAN device scanner (/24) |
| `A24` | Active connections |
| `A25` | Listening ports with process |
| `A26` | Scan common ports on a host |
| `A27` | Check listening vs risky list |
| `A28` | Proxy settings |
| `A29` | Neighbor (ARP) table |
| `A30` | Routing table |
| `A31` | Add a static route |
| `A32` | Remove a static route |
| `A33` | Saved Wi-Fi profiles |
| `A34` | Saved Wi-Fi passwords |
| `A35` | Wi-Fi networks and signal |
| `A36` | Export network info to .txt |

### B - System Maintenance

| Code | Command |
|---|---|
| `B1` | System info |
| `B2` | Disk usage |
| `B3` | Uptime, load and memory |
| `B4` | Largest files and folders |
| `B5` | Temp, cache and log sizes |
| `B6` | Clean old temp files |
| `B7` | Clean package cache |
| `B8` | Shrink systemd journal |
| `B9` | Empty Trash |
| `B10` | Clear thumbnail cache |
| `B11` | Remove orphaned packages |
| `B12` | Failed systemd units |
| `B13` | Running services |
| `B14` | Start a service |
| `B15` | Stop a service |
| `B16` | Restart a service |
| `B17` | Enable a service at boot |
| `B18` | Disable a service at boot |
| `B19` | Enabled units and autostart |
| `B20` | Timers and cron jobs |
| `B21` | Check for updates |
| `B22` | Install all updates |
| `B23` | Power profile |
| `B24` | TRIM all SSDs now |
| `B25` | Export system info to .txt |
| `B26` | Reboot into UEFI setup |
| `B27` | Reboot now |
| `B28` | Shut down now |

### C - Security and Privacy

| Code | Command |
|---|---|
| `C1` | Security audit (scored) |
| `C2` | Admin (sudo/wheel) members |
| `C3` | Human user accounts |
| `C4` | Failed logins (24 h) |
| `C5` | Last logins |
| `C6` | Recently installed packages |
| `C7` | Unusual SUID binaries |
| `C8` | Cron persistence review |
| `C9` | SSH server hardening |
| `C10` | Top processes |
| `C11` | Rootkit scan (rkhunter/chkrootkit) |
| `C12` | ClamAV scan a folder |
| `C13` | Firewall status |
| `C14` | Enable firewall |
| `C15` | Disable firewall |
| `C16` | Block a host |
| `C17` | Unblock a host |
| `C18` | View hosts entries |
| `C19` | Lock all sessions |
| `C20` | Clear recent files list |

### D - Utilities

| Code | Command |
|---|---|
| `D1` | Installed packages |
| `D2` | Kill a process by name |
| `D3` | Create an admin user |
| `D4` | Remove a user |
| `D5` | Change a password |
| `D6` | Generate a strong password |
| `D7` | Hash a file |
| `D8` | Screenshot to reports folder |
| `D9` | Set time zone |
| `D10` | Journal errors this boot |
| `D11` | Open reports folder |
| `D12` | Block devices |
| `D13` | USB and PCI devices |
| `D14` | Mount an ISO |
| `D15` | Unmount the ISO |

### E - Shares, Drives, Time

| Code | Command |
|---|---|
| `E1` | Samba shares |
| `E2` | NFS exports |
| `E3` | Mount an SMB share |
| `E4` | Unmount a share |
| `E5` | All mounts |
| `E6` | Time and NTP status |
| `E7` | Sync time now |
| `E8` | Swap status |
| `E9` | Back up the 99SAK folder |

### F - Debloat and Tweaks

| Code | Command |
|---|---|
| `F1` | List snaps |
| `F2` | List flatpaks |
| `F3` | Remove unused flatpak runtimes |
| `F4` | Remove old snap revisions |
| `F5` | Disable telemetry and crash reports |
| `F6` | Desktop swappiness to 10 |
| `F7` | Enable weekly SSD TRIM |
| `F8` | Autostart entries |
| `F9` | Stop desktop file indexers |

### G - Diagnostics and Stats

| Code | Command |
|---|---|
| `G1` | Live performance dashboard |
| `G2` | Online / offline connectivity check |
| `G3` | Quick health score |
| `G4` | Top CPU and memory consumers |
| `G5` | Network throughput sample |
| `G6` | Hardware inventory and serial |
| `G7` | Storage health (SMART) |
| `G8` | Battery health and wear |
| `G9` | Temperatures |
| `G10` | Errors, crashes and OOM history |
| `G11` | Boot performance |
| `G12` | Pending reboot check |
| `G13` | Full HTML system report |

### K - Fix Flows

| Code | Command |
|---|---|
| `K1` | Fix flow: Network connectivity repair |
| `K2` | Fix flow: DNS resolution repair |
| `K3` | Fix flow: Slow system tune-up |
| `K4` | Fix flow: Graphics and gaming repair |
| `K5` | Fix flow: Package manager repair |
| `K6` | Fix flow: Printer and CUPS repair |
| `K7` | Fix flow: Audio repair |
| `K8` | Fix flow: Bluetooth repair |
| `K9` | Fix flow: Time sync repair |
| `K10` | Fix flow: Disk health check |
| `K11` | Fix flow: Package file integrity check |
| `K12` | Fix flow: Desktop caches repair |
| `K13` | Fix flow: File search index rebuild |

### S - Software Install

| Code | Command |
|---|---|
| `S1` | Install Mozilla Firefox |
| `S2` | Install Google Chrome |
| `S3` | Install Brave Browser |
| `S4` | Install Chromium |
| `S5` | Install ClamAV antivirus |
| `S6` | Install rkhunter rootkit scanner |
| `S7` | Install chkrootkit |
| `S8` | Install Lynis security auditor |
| `S9` | Install RustDesk remote desktop |
| `S10` | Install TeamViewer |
| `S11` | Install Remmina RDP/VNC client |
| `S12` | Install htop |
| `S13` | Install btop |
| `S14` | Install ncdu disk usage |
| `S15` | Install nmap |
| `S16` | Install mtr |
| `S17` | Install iperf3 |
| `S18` | Install tcpdump |
| `S19` | Install Wireshark |
| `S20` | Install dig / nslookup |
| `S21` | Install smartmontools (SMART) |
| `S22` | Install lm-sensors |
| `S23` | Install tmux |
| `S24` | Install Git |
| `S25` | Install Visual Studio Code |
| `S26` | Install PowerShell 7 |
| `S27` | Install Timeshift snapshots |
| `S28` | Install GParted |
| `S29` | Install 7-Zip (p7zip) |
| `S30` | Install Java runtime (OpenJDK) |
| `S31` | Install Wine (run Windows apps) |
| `S32` | Install VLC media player |
| `S33` | Install LibreOffice |
| `S34` | Install KeePassXC |
| `S35` | Install Zoom |
| `S36` | Install Discord |
| `S37` | Install Steam |
| `S38` | Install Spotify |
