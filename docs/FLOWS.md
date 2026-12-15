# Fix flows

A fix flow is a batch of related repair commands for one common problem. Pick it once and it runs every step in a separate window, prints the result and timing of each step, writes everything to the log and ends with a summary of what passed and what failed.

## Running a flow

| Where | How |
|---|---|
| Windows menu | `K`, then the flow number |
| Windows command line | `99SAK.bat flow <id>` (add `-SameWindow` to stay in the current console) |
| Linux menu | `K`, then the flow number |
| Linux command line | `./99SAK.sh flow <id>` |

On Windows the flow opens in a new elevated PowerShell window. Moderate-risk flows create a System Restore point first. Steps that download files (DirectX, Visual C++) check the Microsoft Authenticode signature before running anything.

On Linux the flow opens in a new tmux window when you are inside tmux, otherwise in your desktop terminal (gnome-terminal, konsole, xfce4-terminal, kitty, alacritty, xterm and others). Over SSH or on a headless server it runs inline.

## Windows flows

### `network` - Network connectivity repair

No internet, limited connectivity, APIPA address, broken stack after VPN/malware removal.

Risk: Moderate. Reboot: recommended. Internet: not needed.

1. Snapshot current network config
2. Release DHCP lease
3. Flush DNS resolver cache
4. Clear ARP cache
5. Reset WinHTTP proxy
6. Reset Winsock catalog
7. Reset TCP/IP stack (IPv4/IPv6)
8. Restart physical adapters
9. Renew DHCP lease
10. Register DNS
11. Test connectivity

### `dns` - DNS resolution repair

Sites do not load but ping by IP works, wrong or stale records, NETBIOS name issues.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Show configured DNS servers
2. Flush DNS resolver cache
3. Purge and reload NetBIOS cache
4. Clear ARP cache
5. Register DNS
6. Compare current DNS with public resolvers
7. Check hosts file for overrides

### `slow` - Slow PC tune-up

Sluggish machine, low disk space, bloated caches. Cleans safely, never touches user files.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Top resource consumers
2. Startup entries count
3. Clean user temp
4. Clean Windows temp
5. Clean thumbnail cache
6. Clean Windows Update download cache
7. Clean Delivery Optimization cache
8. Component store cleanup (DISM)
9. Optimize system drive (TRIM or defrag)
10. Leave Power Saver plan if active
11. Free space on system drive

### `directx` - DirectX and gaming repair

Games crash on launch, missing d3dx9/xinput/MSVCP DLLs, shader stutter, outdated GPU driver.

Risk: Low. Reboot: recommended. Internet: needed for some steps.

1. Save DxDiag report
2. Check GPU driver age
3. Clear DirectX and GPU shader caches
4. Install DirectX End-User Runtime (legacy d3dx/xinput DLLs)
5. Install or repair Visual C++ 2015-2022 runtimes (x64 + x86)
6. Enable Game Mode
7. Verify system files used by DirectX (SFC)

### `update` - Windows Update reset

Updates stuck downloading, failing with 0x8024/0x8007 errors, or never finishing.

Risk: Moderate. Reboot: recommended. Internet: not needed.

1. Stop update services
2. Rename SoftwareDistribution
3. Rename catroot2
4. Reset BITS queue
5. Start update services
6. Trigger update scan

### `printer` - Printer and spooler repair

Jobs stuck in queue, printer shows offline or Error, spooler keeps stopping.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Stop Print Spooler
2. Clear stuck print jobs
3. Set spooler to Automatic and start
4. Printer status

### `audio` - Audio repair

No sound, "No audio output device is installed", crackling after driver update.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Restart audio services
2. Rescan hardware
3. Audio device status

### `store` - Microsoft Store and apps repair

Store will not open, app downloads stuck, built-in apps crash on launch.

Risk: Low. Reboot: not needed. Internet: needed for some steps.

1. Reset Store cache (wsreset)
2. Restart Store install service
3. Re-register Microsoft Store
4. Re-register App Installer (winget)

### `explorer` - Explorer, taskbar and Start menu repair

Frozen taskbar, Start menu not opening, blank or wrong icons, Explorer hangs.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Stop Explorer
2. Rebuild icon cache
3. Restart Start menu and shell hosts
4. Re-register Start menu package
5. Start Explorer

### `time` - Time and clock sync repair

Clock drifts, certificate errors in browsers, Kerberos/domain logon failures from time skew.

Risk: Low. Reboot: not needed. Internet: needed for some steps.

1. Enable and start Windows Time
2. Configure time source
3. Force resync
4. Show status

### `search` - Windows Search index rebuild

Start/Outlook search returns nothing or misses files, SearchIndexer high CPU.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Stop Windows Search
2. Delete index database
3. Mark index for rebuild
4. Start Windows Search

### `disk` - Disk check (online scan)

Corrupted files, "drive needs to be scanned" prompts, suspected failing disk.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Physical disk health
2. SMART failure prediction
3. Online scan of system volume
4. Fix found issues without reboot (spot fix)

### `integrity` - System file integrity repair

Random crashes, broken Windows features, failed updates, corrupted system DLLs.

Risk: Low. Reboot: recommended. Internet: needed for some steps.

1. DISM check health
2. DISM restore health (uses Windows Update)
3. SFC scan and repair

### `bluetooth` - Bluetooth repair

Bluetooth toggle missing, devices will not pair or reconnect.

Risk: Low. Reboot: not needed. Internet: not needed.

1. Restart Bluetooth services
2. Rescan hardware
3. Bluetooth device status

## Linux flows

### `network` - Network connectivity repair

No internet, no IP, stack broken after VPN changes.

Risk: Moderate.

1. Snapshot network config
2. Restart NetworkManager / networkd
3. Restart systemd-resolved
4. Flush DNS cache
5. Renew DHCP on default interface
6. Unblock radios
7. Test connectivity

### `dns` - DNS resolution repair

Sites do not load but IPs work, stale records.

Risk: Low.

1. Show DNS servers
2. Flush resolver cache
3. Restart systemd-resolved
4. Compare resolvers
5. Check /etc/hosts overrides
6. Check nsswitch hosts order

### `slow` - Slow system tune-up

Low disk space, bloated caches and journals.

Risk: Low.

1. Top consumers
2. Clean old temp files
3. Clean package cache
4. Vacuum journal to 7 days
5. Clear user thumbnail cache
6. Remove unused flatpak runtimes
7. TRIM SSDs
8. Free space on /

### `graphics` - Graphics and gaming repair

Game crashes, shader stutter, wrong GPU driver.

Risk: Low.

1. GPU and driver in use
2. OpenGL renderer
3. Vulkan devices
4. Clear shader caches
5. Check 32-bit support (Steam/Wine)
6. Recent GPU errors

### `packages` - Package manager repair

Broken installs, locked or interrupted updates.

Risk: Moderate.

1. Remove stale locks (only if no package manager is running)
2. Finish interrupted installs
3. Clean and refresh metadata
4. Check for broken packages

### `printer` - Printer and CUPS repair

Jobs stuck, printer paused or offline.

Risk: Low.

1. Cancel all queued jobs
2. Restart CUPS
3. Enable printers and accept jobs
4. Printer status

### `audio` - Audio repair

No sound, devices missing after suspend.

Risk: Low.

1. Restart PipeWire / PulseAudio (user)
2. Reload ALSA
3. Sound cards
4. Default sink

### `bluetooth` - Bluetooth repair

Adapter blocked, devices will not pair.

Risk: Low.

1. Unblock Bluetooth radio
2. Reload btusb driver
3. Restart bluetooth service
4. Controller status

### `time` - Time sync repair

Clock drift, TLS and Kerberos failures.

Risk: Low.

1. Enable NTP
2. Restart time service
3. Force step if chrony
4. Status

### `disk` - Disk health check

I/O errors, read-only remounts, failing drive.

Risk: Low.

1. Filesystem usage
2. SMART overall health
3. Kernel I/O errors this boot
4. Read-only mounts
5. Btrfs scrub status

### `integrity` - Package file integrity check

Modified or corrupted system files.

Risk: Low.

1. Verify package files
2. Check for orphaned shared libraries

### `desktop` - Desktop caches repair

Wrong icons, missing fonts, menu entries gone.

Risk: Low.

1. Clear thumbnail and icon caches
2. Rebuild font cache
3. Update desktop menu database
4. Refresh icon theme caches

### `search` - File search index rebuild

locate/desktop search misses files.

Risk: Low.

1. Rebuild locate database
2. Reset GNOME tracker index
3. Restart KDE baloo index
