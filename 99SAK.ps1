<#
.SYNOPSIS
    99SAK v3 - Swiss Army Knife for IT.
    Portable, admin-elevated Windows toolkit for IT professionals, help desk
    and network engineers. Zero dependencies. Windows 10/11, PowerShell 5.1+.

.DESCRIPTION
    Interactive menu by default. Also scriptable:
        99SAK.bat                     interactive menu
        99SAK.bat flow dns            run a fix flow in its own window
        99SAK.bat run A7,G3           run commands by code, then exit
        99SAK.bat run G6,G7 -Save     same, and save each command's output to a file
        99SAK.bat report              write the HTML system report
        99SAK.bat download brave      download one program by id
        99SAK.bat status              exit 0 when online, 1 when offline
        99SAK.bat list                print every command code
        99SAK.bat selftest            non-destructive self test

.NOTES
    Developer: Salah Eddine Medkour - https://salaheddinemedkour.me
    Source:    https://github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife
    License:   MIT
#>
param(
    [Parameter(Position = 0)][string]$Verb = '',
    [Parameter(Position = 1)][string]$Target = '',
    [switch]$SelfTest,
    [switch]$SameWindow,
    [switch]$Save
)

$script:Version = '3.0.0'
$script:RootDir = $PSScriptRoot

# ---------------------------------------------------------------------------
# Bootstrap - modules
# ---------------------------------------------------------------------------

foreach ($Name in 'UI', 'Logging', 'Safety', 'Diagnostics', 'Flows', 'Downloads', 'Fun', 'Workflows') {
    $path = Join-Path $script:RootDir "modules\$Name.psm1"
    if (Test-Path $path) {
        Import-Module $path -DisableNameChecking -Force
    } else {
        Write-Host ("  [WARN] Module not found: {0}" -f $path) -ForegroundColor Yellow
    }
}

# ---------------------------------------------------------------------------
# Global session state
# ---------------------------------------------------------------------------

$script:SessionStart  = Get-Date
$script:SessionID     = [System.Guid]::NewGuid().ToString().Substring(0, 8).ToUpper()
$script:ActionCount   = 0
$script:ErrorCount    = 0
$script:CmdHistory    = [System.Collections.ArrayList]@()
$script:ConsecutiveInvalidCount = 0
$script:TaskCount = 0

Initialize-UI -Version $script:Version
Initialize-Logging -ScriptRoot $script:RootDir -SessionID $script:SessionID
Initialize-Downloads -CatalogPath (Join-Path $script:RootDir 'data\downloads.json')

# Track-* are global so module functions (diagnostics, downloads, flows) can
# record actions in the same session counters and history.
function global:Add-ToHistory {
    param([string]$Entry)
    if (-not $Entry) { return }
    $null = $script:CmdHistory.Insert(0, ('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $Entry))
    if ($script:CmdHistory.Count -gt 25) { $script:CmdHistory.RemoveAt(25) }
}

function global:Track-Action {
    param([string]$Label)
    $script:ActionCount++
    Add-ToHistory $Label
    Log-Event $Label 'ACTION'
}

function global:Track-Error {
    param([string]$Label)
    $script:ErrorCount++
    Log-Event $Label 'ERROR'
}

# ---------------------------------------------------------------------------
# Data helpers
# ---------------------------------------------------------------------------

function Get-DataFile {
    param([string]$Name)
    $path = Join-Path $script:RootDir "data\$Name"
    if (Test-Path $path) {
        return (Get-Content $path -Raw | ConvertFrom-Json)
    }
    return $null
}

# ---------------------------------------------------------------------------
# Command history
# ---------------------------------------------------------------------------

function Show-CommandHistory {
    Show-MiniHeader -Breadcrumbs @('Main', 'History')
    Write-SectionLabel 'This session'
    Write-Host ''
    if ($script:CmdHistory.Count -eq 0) {
        Write-Host '  (no commands run this session)' -ForegroundColor DarkGray
    } else {
        $i = 1
        foreach ($entry in $script:CmdHistory) {
            Write-Host ("  {0,2}.  {1}" -f $i, $entry) -ForegroundColor Gray
            $i++
        }
    }
    Pause-ForUser
}

# ===========================================================================
# NETWORKING FUNCTIONS
# ===========================================================================

function Net-ShowAdapters {
    Get-NetAdapter | Select-Object Name, Status, LinkSpeed, MacAddress |
        Format-Table -AutoSize
}

function Net-EnableAdapter {
    $n = Read-InputWithBossKey 'Adapter name'
    if (-not $n) { return }
    try { Enable-NetAdapter -Name $n -Confirm:$false -ErrorAction Stop; Write-Host "  Enabled: $n" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red; Track-Error "Enable adapter: $_" }
    Track-Action "Enabled adapter: $n"
}

function Net-DisableAdapter {
    $n = Read-InputWithBossKey 'Adapter name'
    if (-not $n) { return }
    if (-not (Confirm-Action "Disable adapter '$n'?")) { return }
    try { Disable-NetAdapter -Name $n -Confirm:$false -ErrorAction Stop; Write-Host "  Disabled: $n" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red; Track-Error "Disable adapter: $_" }
    Track-Action "Disabled adapter: $n"
}

function Net-RestartAdapter {
    $n = Read-InputWithBossKey 'Adapter name'
    if (-not $n) { return }
    try { Restart-NetAdapter -Name $n -Confirm:$false -ErrorAction Stop; Write-Host "  Restarted: $n" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Restarted adapter: $n"
}

function Net-ShowIPConfig {
    ipconfig /all
    Track-Action 'ipconfig /all'
}

function Net-ReleaseRenew {
    if (-not (Confirm-Action 'Release and renew IP address?')) { return }
    Write-Host '  Releasing...' -ForegroundColor DarkGray
    ipconfig /release | Out-Null
    Start-Sleep -Seconds 1
    Write-Host '  Renewing...' -ForegroundColor DarkGray
    ipconfig /renew
    Write-Host '  Done.' -ForegroundColor Green
    Track-Action 'Released and renewed IP'
}

function Net-FlushDNS {
    ipconfig /flushdns | Out-Null
    Write-Host '  DNS cache flushed.' -ForegroundColor Green
    Track-Action 'Flushed DNS cache'
}

function Net-SetDNS {
    param([string]$Label, [string[]]$Servers)
    $adapters = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' }
    if (-not $adapters) { Write-Host '  No active adapters found.' -ForegroundColor Yellow; return }
    Write-Host '  Active adapters:' -ForegroundColor DarkGray
    $adapters | ForEach-Object { Write-Host ("    {0}" -f $_.Name) -ForegroundColor Gray }
    $iface = Read-InputWithBossKey ('Adapter name (Enter for ' + $adapters[0].Name + ')')
    if (-not $iface) { $iface = $adapters[0].Name }
    if (-not (Confirm-Action "Set DNS to $Label on '$iface'?")) { return }
    New-SafetyRestorePoint -Description "SetDNS-$Label"
    try {
        Set-DnsClientServerAddress -InterfaceAlias $iface -ServerAddresses $Servers -ErrorAction Stop
        Write-Host ("  DNS set to {0}: {1}" -f $Label, ($Servers -join ', ')) -ForegroundColor Green
    } catch {
        Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
        Track-Error "Set DNS failed: $_"
    }
    Track-Action "Set DNS to $Label on $iface"
}

function Net-SetCustomDNS {
    $iface = Read-InputWithBossKey 'Adapter name'
    $pri   = Read-InputWithBossKey 'Primary DNS'
    $sec   = Read-InputWithBossKey 'Secondary DNS (Enter to skip)'
    if (-not $iface -or -not $pri) { return }
    $servers = if ($sec) { @($pri, $sec) } else { @($pri) }
    if (-not (Confirm-Action ("Set DNS on '{0}' to {1}?" -f $iface, ($servers -join ', ')))) { return }
    try {
        Set-DnsClientServerAddress -InterfaceAlias $iface -ServerAddresses $servers -ErrorAction Stop
        Write-Host ("  DNS set on {0}: {1}" -f $iface, ($servers -join ', ')) -ForegroundColor Green
    } catch {
        Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
    Track-Action "Set custom DNS on $iface"
}

function Net-DNSBenchmark {
    Write-Host ''
    Write-Host '  Testing DNS response latency...' -ForegroundColor DarkGray
    Write-Host ''
    $tests = @(
        @{ Label = 'Google (8.8.8.8)';      Server = '8.8.8.8'   }
        @{ Label = 'Cloudflare (1.1.1.1)';  Server = '1.1.1.1'   }
        @{ Label = 'OpenDNS (208.67.222.222)'; Server = '208.67.222.222' }
        @{ Label = 'Quad9 (9.9.9.9)';       Server = '9.9.9.9'   }
    )
    $results = @()
    foreach ($t in $tests) {
        try {
            $sw  = [System.Diagnostics.Stopwatch]::StartNew()
            $null = Resolve-DnsName -Name 'www.google.com' -Server $t.Server -Type A -ErrorAction Stop
            $sw.Stop()
            $ms = $sw.ElapsedMilliseconds
            $results += [PSCustomObject]@{ DNS = $t.Label; 'ms' = $ms }
            Write-Host ("  {0,-38}  {1} ms" -f $t.Label, $ms) -ForegroundColor Gray
        } catch {
            Write-Host ("  {0,-38}  FAILED" -f $t.Label) -ForegroundColor Red
            $results += [PSCustomObject]@{ DNS = $t.Label; 'ms' = 99999 }
        }
    }
    $best = $results | Sort-Object 'ms' | Select-Object -First 1
    Write-Host ''
    Write-Host ("  Fastest: {0}" -f $best.DNS) -ForegroundColor Green
    Track-Action 'DNS benchmark'
}

function Net-ShowConnections {
    Get-NetTCPConnection |
        Select-Object LocalAddress, LocalPort, RemoteAddress, RemotePort, State |
        Sort-Object State |
        Format-Table -AutoSize
    Track-Action 'Listed active TCP connections'
}

function Net-ShowListeningPorts {
    Get-NetTCPConnection -State Listen |
        Select-Object LocalAddress, LocalPort,
            @{ Name='Process'; Expression={
                try { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).Name } catch { '?' }
            }} |
        Sort-Object LocalPort |
        Format-Table -AutoSize
    Track-Action 'Listed listening ports'
}

function Net-ScanCommonPorts {
    $t = Read-InputWithBossKey 'Target host or IP'
    if (-not $t) { return }
    Write-Host ("  Scanning common ports on {0}..." -f $t) -ForegroundColor DarkGray
    $ports = @(21,22,23,25,53,80,135,139,443,445,1433,3306,3389,5900,8080)
    foreach ($p in $ports) {
        $r = Test-NetConnection -ComputerName $t -Port $p -WarningAction SilentlyContinue
        $state  = if ($r.TcpTestSucceeded) { 'OPEN  ' } else { 'closed' }
        $fcolor = if ($r.TcpTestSucceeded) { 'Yellow' } else { 'DarkGray' }
        Write-Host ("  {0,-6}  {1}" -f $p, $state) -ForegroundColor $fcolor
    }
    Track-Action "Port scan: $t"
}

function Net-CheckBadPorts {
    $data = Get-DataFile 'bad_ports.json'
    if (-not $data) { Write-Host '  bad_ports.json not found.' -ForegroundColor Yellow; return }
    Write-Host '  Checking listening ports against known bad-port list...' -ForegroundColor DarkGray
    Write-Host ''
    $listening = Get-NetTCPConnection -State Listen |
        Select-Object -ExpandProperty LocalPort -Unique
    $found = $false
    foreach ($port in ($data.PSObject.Properties)) {
        if ($listening -contains [int]$port.Name) {
            Write-Host ("  [OPEN]  Port {0,-6}  {1}" -f $port.Name, $port.Value) -ForegroundColor Red
            $found = $true
        }
    }
    if (-not $found) {
        Write-Host '  No flagged ports are currently listening.' -ForegroundColor Green
    }
    Track-Action 'Checked listening ports vs bad_ports.json'
}

function Net-ResetTCPIP {
    if (-not (Confirm-Action 'Reset TCP/IP stack? A reboot will be required.')) { return }
    New-SafetyRestorePoint -Description 'Reset-TCPIP'
    netsh int ip reset
    Track-Action 'Reset TCP/IP stack'
    Write-Host '  TCP/IP reset complete. Reboot required.' -ForegroundColor Yellow
}

function Net-ResetWinsock {
    if (-not (Confirm-Action 'Reset Winsock catalog? A reboot will be required.')) { return }
    New-SafetyRestorePoint -Description 'Reset-Winsock'
    netsh winsock reset
    Track-Action 'Reset Winsock'
    Write-Host '  Winsock reset complete. Reboot required.' -ForegroundColor Yellow
}

function Net-ShowARP    { arp -a; Track-Action 'Viewed ARP table' }
function Net-ShowRoutes { route print; Track-Action 'Viewed routing table' }

function Net-AddRoute {
    $dest    = Read-InputWithBossKey 'Destination (e.g. 192.168.2.0)'
    $mask    = Read-InputWithBossKey 'Mask (e.g. 255.255.255.0)'
    $gateway = Read-InputWithBossKey 'Gateway'
    if (-not $dest -or -not $mask -or -not $gateway) { return }
    route add $dest mask $mask $gateway
    Track-Action "Added route $dest via $gateway"
}

function Net-RemoveRoute {
    $dest = Read-InputWithBossKey 'Destination to remove'
    if (-not $dest) { return }
    route delete $dest
    Track-Action "Removed route $dest"
}

function Net-Ping {
    $t = Read-InputWithBossKey 'Target host or IP'
    if (-not $t) { return }
    Test-Connection -ComputerName $t -Count 4 |
        Select-Object Address, ResponseTime, StatusCode |
        Format-Table -AutoSize
    Track-Action "Ping: $t"
}

function Net-Traceroute {
    $t = Read-InputWithBossKey 'Target host or IP'
    if (-not $t) { return }
    tracert $t
    Track-Action "Traceroute: $t"
}

function Net-LANScan {
    Write-Host '  Scanning local /24 subnet via ARP...' -ForegroundColor DarkGray
    Write-Host ''
    try {
        $localIP = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                    Where-Object { $_.IPAddress -notmatch '^127\.' -and $_.PrefixOrigin -ne 'WellKnown' } |
                    Select-Object -First 1)
        if (-not $localIP) { Write-Host '  Could not determine local IP.' -ForegroundColor Yellow; return }
        $base = ($localIP.IPAddress -split '\.')[ 0..2] -join '.'
        Write-Host ("  Base: {0}.0/24  (pinging 1-254, this may take a moment...)" -f $base) -ForegroundColor DarkGray
        Write-Host ''
        1..254 | ForEach-Object {
            $ip = "$base.$_"
            $r  = Test-Connection -ComputerName $ip -Count 1 -TimeToLive 64 -Quiet -ErrorAction SilentlyContinue
            if ($r) {
                $hostname = try { [System.Net.Dns]::GetHostEntry($ip).HostName } catch { 'unknown' }
                Write-Host ("  {0,-16}  {1}" -f $ip, $hostname) -ForegroundColor Gray
            }
        }
    } catch {
        Write-Host ("  Scan failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
    Track-Action 'LAN device scan'
}

function Net-DNSLookup {
    $d = Read-InputWithBossKey 'Domain or IP'
    if (-not $d) { return }
    nslookup $d
    Track-Action "DNS lookup: $d"
}

function Net-ShowWiFiProfiles { netsh wlan show profiles; Track-Action 'Listed WiFi profiles' }

function Net-ShowWiFiPasswords {
    if (-not (Confirm-Action 'Display saved WiFi passwords?')) { return }
    $profiles = netsh wlan show profiles | Select-String ':\s+(.+)$' |
        ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() }
    foreach ($p in $profiles) {
        Write-Host ''
        Write-Host ("  Profile: {0}" -f $p) -ForegroundColor White
        try {
            $detail = netsh wlan show profile name="$p" key=clear
            $pw     = $detail | Select-String 'Key Content\s+:\s+(.+)$'
            if ($pw) {
                Write-Host ("  Password: {0}" -f $pw.Matches[0].Groups[1].Value.Trim()) -ForegroundColor Yellow
            } else {
                Write-Host '  Password: (not stored or open network)' -ForegroundColor DarkGray
            }
        } catch {}
    }
    Track-Action 'Viewed WiFi passwords'
}

function Net-WiFiSignal {
    $info = netsh wlan show interfaces
    $info
    Track-Action 'Checked WiFi signal'
}

function Net-ExportNetworkInfo {
    $out = Join-Path (Get-OutputFolder) "network_info_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    $data = @()
    $data += "=== ipconfig /all ===" ; $data += (ipconfig /all)
    $data += '' ; $data += "=== Active TCP Connections ==="
    $data += (Get-NetTCPConnection | Select-Object LocalAddress,LocalPort,RemoteAddress,RemotePort,State |
              Format-Table -AutoSize | Out-String)
    $data += "=== Routing Table ===" ; $data += (route print)
    $data += '' ; $data += "=== ARP ===" ; $data += (arp -a)
    $data | Out-File -FilePath $out -Encoding UTF8 -Force
    Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Exported network info to $out"
}

# ===========================================================================
# SYSTEM MAINTENANCE FUNCTIONS
# ===========================================================================

function Sys-ShowInfo {
    Get-ComputerInfo | Select-Object CsName, WindowsProductName, WindowsVersion,
        OsArchitecture, CsTotalPhysicalMemory, OsHardwareAbstractionLayer |
        Format-List
    Track-Action 'Viewed system info'
}

function Sys-ShowDiskUsage {
    Get-PSDrive -PSProvider FileSystem |
        Select-Object Name,
            @{ N='Used GB';  E={ [math]::Round($_.Used  / 1GB, 2) } },
            @{ N='Free GB';  E={ [math]::Round($_.Free  / 1GB, 2) } },
            @{ N='Total GB'; E={ [math]::Round(($_.Used + $_.Free) / 1GB, 2) } },
            Root |
        Format-Table -AutoSize
    Track-Action 'Viewed disk usage'
}

function Sys-ShowTempSizes {
    $dirs = @($env:TEMP, "$env:windir\Temp")
    foreach ($d in $dirs) {
        if (Test-Path $d) {
            $size = (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue |
                     Measure-Object -Property Length -Sum).Sum
            Write-Host ("  {0,-30}  {1} MB" -f $d, [math]::Round($size / 1MB, 1)) -ForegroundColor Gray
        }
    }
    Track-Action 'Checked temp sizes'
}

function Sys-ShowUptime {
    try {
        $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $span = (Get-Date) - $os.LastBootUpTime
        Write-Host ("  Last boot:  {0}" -f $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm:ss')) -ForegroundColor Gray
        Write-Host ("  Uptime:     {0}d {1}h {2}m" -f $span.Days, $span.Hours, $span.Minutes) -ForegroundColor Gray
        Write-Host ("  RAM total:  {0} GB" -f [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)) -ForegroundColor Gray
        Write-Host ("  RAM free:   {0} GB" -f [math]::Round($os.FreePhysicalMemory  / 1MB, 1)) -ForegroundColor Gray
    } catch {
        Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
    Track-Action 'Viewed uptime / hardware'
}

function Sys-CleanUserTemp {
    if (-not (Confirm-Action 'Clean user temp folder?')) { return }
    $t = $env:TEMP
    Get-ChildItem $t -Recurse -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '  User temp cleaned.' -ForegroundColor Green
    Track-Action 'Cleaned user temp'
}

function Sys-CleanSystemTemp {
    if (-not (Confirm-Action 'Clean system temp folder?')) { return }
    $t = "$env:windir\Temp"
    Get-ChildItem $t -Recurse -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '  System temp cleaned.' -ForegroundColor Green
    Track-Action 'Cleaned system temp'
}

function Sys-EmptyRecycleBin {
    if (-not (Confirm-Action 'Empty the Recycle Bin?')) { return }
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    Write-Host '  Recycle Bin emptied.' -ForegroundColor Green
    Track-Action 'Emptied Recycle Bin'
}

function Sys-ClearWUCache {
    if (-not (Confirm-Action 'Clear Windows Update download cache? WU service will be temporarily stopped.')) { return }
    Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
    Remove-Item "$env:SystemRoot\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
    Start-Service wuauserv -ErrorAction SilentlyContinue
    Write-Host '  Windows Update cache cleared.' -ForegroundColor Green
    Track-Action 'Cleared Windows Update cache'
}

function Sys-ClearThumbnailCache {
    if (-not (Confirm-Action 'Clear thumbnail cache?')) { return }
    $path = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
    Get-ChildItem $path -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Host '  Thumbnail cache cleared.' -ForegroundColor Green
    Track-Action 'Cleared thumbnail cache'
}

function Sys-ClearAllCaches {
    if (-not (Confirm-Action 'Clear all caches (temp, WU, thumbnail, DNS)?')) { return }
    Write-Host '  Clearing user temp...'       -ForegroundColor DarkGray
    Get-ChildItem $env:TEMP -Recurse -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '  Clearing system temp...'     -ForegroundColor DarkGray
    Get-ChildItem "$env:windir\Temp" -Recurse -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '  Flushing DNS...'             -ForegroundColor DarkGray
    ipconfig /flushdns | Out-Null
    Write-Host '  Clearing thumbnail cache...' -ForegroundColor DarkGray
    $tcPath = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
    Get-ChildItem $tcPath -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Host '  Done.' -ForegroundColor Green
    Track-Action 'Cleared all caches'
}

function Sys-CheckDisk {
    $d = Read-InputWithBossKey 'Drive letter (default C:)'
    if (-not $d) { $d = 'C:' }
    chkdsk $d
    Track-Action "chkdsk $d"
}

function Sys-RunSFC {
    if (-not (Confirm-Action 'Run SFC /scannow? This may take several minutes.')) { return }
    sfc /scannow
    Track-Action 'Ran sfc /scannow'
}

function Sys-RunDISM {
    if (-not (Confirm-Action 'Run DISM /Online /Cleanup-Image /RestoreHealth? This may take 15-30 minutes.')) { return }
    DISM /Online /Cleanup-Image /RestoreHealth
    Track-Action 'Ran DISM RestoreHealth'
}

function Sys-ScheduleMemDiag {
    if (-not (Confirm-Action 'Schedule Windows Memory Diagnostic on next reboot?')) { return }
    mdsched.exe
    Track-Action 'Scheduled memory diagnostic'
}

function Sys-ListServices {
    Get-Service | Where-Object { $_.Status -eq 'Running' } |
        Select-Object Name, DisplayName, Status |
        Sort-Object Name |
        Format-Table -AutoSize
    Track-Action 'Listed running services'
}

function Sys-StartService {
    $s = Read-InputWithBossKey 'Service name'
    if (-not $s) { return }
    try { Start-Service -Name $s -ErrorAction Stop; Write-Host "  Started: $s" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Started service: $s"
}

function Sys-StopService {
    $s = Read-InputWithBossKey 'Service name'
    if (-not $s) { return }
    if (-not (Confirm-Action "Stop service '$s'?")) { return }
    try { Stop-Service -Name $s -Force -ErrorAction Stop; Write-Host "  Stopped: $s" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Stopped service: $s"
}

function Sys-RestartService {
    $s = Read-InputWithBossKey 'Service name'
    if (-not $s) { return }
    try { Restart-Service -Name $s -Force -ErrorAction Stop; Write-Host "  Restarted: $s" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Restarted service: $s"
}

function Sys-ListStartupApps {
    Write-Host '  Registry startup (HKCU):' -ForegroundColor DarkGray
    Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue |
        Select-Object -Property * -ExcludeProperty PS* | Format-List
    Write-Host '  Registry startup (HKLM):' -ForegroundColor DarkGray
    Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue |
        Select-Object -Property * -ExcludeProperty PS* | Format-List
    Track-Action 'Listed startup apps'
}

function Sys-ListScheduledTasks {
    schtasks /Query /FO LIST /V 2>&1 | Select-Object -First 100
    Track-Action 'Listed scheduled tasks'
}

function Sys-WUStatus {
    Write-Host '  Windows Update service:' -ForegroundColor DarkGray
    Get-Service -Name wuauserv | Select-Object Name, Status, StartType | Format-List
    $a = Read-InputWithBossKey 'Action: start / stop / status (Enter = status)'
    switch ($a.ToLower()) {
        'start' { Start-Service wuauserv -ErrorAction SilentlyContinue; Write-Host '  WU service started.' -ForegroundColor Green }
        'stop'  { Stop-Service  wuauserv -Force -ErrorAction SilentlyContinue; Write-Host '  WU service stopped.' -ForegroundColor Yellow }
    }
    Track-Action "WU action: $a"
}

function Sys-PowerPlanManager {
    Write-Host '  Available power plans:' -ForegroundColor DarkGray
    powercfg /list
    Write-Host ''
    $plans = @{
        'B' = @{ Name = 'Balanced';          GUID = '381b4222-f694-41f0-9685-ff5bb260df2e' }
        'P' = @{ Name = 'High Performance';  GUID = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
        'S' = @{ Name = 'Power Saver';       GUID = 'a1841308-3541-4fab-bc81-f71556f20b4a' }
    }
    Write-Host '  Quick select: B=Balanced  P=High Performance  S=Power Saver' -ForegroundColor DarkGray
    $sel = (Read-InputWithBossKey 'Choice or paste GUID').ToUpper()
    if ($plans.ContainsKey($sel)) {
        powercfg /setactive $plans[$sel].GUID
        Write-Host ("  Power plan set to: {0}" -f $plans[$sel].Name) -ForegroundColor Green
        Track-Action ("Set power plan: {0}" -f $plans[$sel].Name)
    } elseif ($sel.Length -eq 36) {
        powercfg /setactive $sel
        Write-Host "  Power plan set." -ForegroundColor Green
        Track-Action "Set power plan: $sel"
    } else {
        Write-Host '  No change.' -ForegroundColor DarkGray
    }
}

function Sys-Defrag {
    $d = Read-InputWithBossKey 'Drive letter (default C:)'
    if (-not $d) { $d = 'C:' }
    Optimize-Volume -DriveLetter $d.TrimEnd(':') -Defrag -Verbose
    Track-Action "Defrag: $d"
}

function Sys-BatteryReport {
    $out = Join-Path (Get-OutputFolder) "battery_report_$(Get-Date -Format 'yyyyMMdd').html"
    powercfg /batteryreport /output $out 2>&1
    Write-Host ("  Report saved: {0}" -f $out) -ForegroundColor Green
    Track-Action 'Generated battery report'
}

function Sys-EnergyReport {
    $out = Join-Path (Get-OutputFolder) "energy_report_$(Get-Date -Format 'yyyyMMdd').html"
    powercfg /energy /output $out 2>&1
    Write-Host ("  Report saved: {0}" -f $out) -ForegroundColor Green
    Track-Action 'Generated energy report'
}

function Sys-CreateRestorePoint {
    $desc = Read-InputWithBossKey 'Label (Enter for default)'
    if (-not $desc) { $desc = '99SAK Manual Checkpoint' }
    New-SafetyRestorePoint -Description $desc
    Track-Action "Created restore point: $desc"
}

function Sys-ExportInfo {
    $out = Join-Path (Get-OutputFolder) "sysinfo_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Get-ComputerInfo | Out-File $out -Encoding UTF8 -Force
    Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Exported system info to $out"
}

function Sys-Reboot {
    if (-not (Confirm-Action 'Reboot the system NOW?')) { return }
    Restart-Computer -Force
}

function Sys-Shutdown {
    if (-not (Confirm-Action 'Shutdown the system NOW?')) { return }
    Stop-Computer -Force
}

# ===========================================================================
# SECURITY & PRIVACY FUNCTIONS
# ===========================================================================

function Sec-EnableFirewall {
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True
    Write-Host '  Firewall enabled on all profiles.' -ForegroundColor Green
    Track-Action 'Enabled firewall'
}

function Sec-DisableFirewall {
    if (-not (Confirm-Action 'Disable Windows Firewall on all profiles?')) { return }
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False
    Write-Host '  Firewall disabled.' -ForegroundColor Yellow
    Track-Action 'Disabled firewall'
}

function Sec-ShowFirewallRules {
    Get-NetFirewallRule |
        Where-Object { $_.Enabled -eq 'True' } |
        Select-Object Name, DisplayName, Direction, Action, Profile |
        Format-Table -AutoSize
    Track-Action 'Listed firewall rules'
}

function Sec-ResetFirewall {
    if (-not (Confirm-Action 'Reset firewall to default policy?')) { return }
    netsh advfirewall reset
    Write-Host '  Firewall reset to defaults.' -ForegroundColor Green
    Track-Action 'Reset firewall to defaults'
}

function Sec-BlockHost {
    $h = Read-InputWithBossKey 'Host to block (e.g. ads.example.com)'
    if (-not $h) { return }
    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
    $entry = "0.0.0.0 $h"
    $current = Get-Content $hostsPath
    if ($current -contains $entry) {
        Write-Host '  Host already blocked.' -ForegroundColor Yellow
    } else {
        Add-Content -Path $hostsPath -Value $entry
        Write-Host ("  Blocked: {0}" -f $h) -ForegroundColor Green
    }
    Track-Action "Blocked host: $h"
}

function Sec-UnblockHost {
    $h = Read-InputWithBossKey 'Host to unblock'
    if (-not $h) { return }
    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
    (Get-Content $hostsPath) |
        Where-Object { $_ -notmatch [regex]::Escape($h) } |
        Set-Content $hostsPath
    Write-Host ("  Unblocked: {0}" -f $h) -ForegroundColor Green
    Track-Action "Unblocked host: $h"
}

function Sec-ViewHosts {
    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
    Get-Content $hostsPath | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() -ne '' }
    Track-Action 'Viewed hosts file'
}

function Sec-DefenderStatus {
    try { Get-MpComputerStatus | Format-List }
    catch { Write-Host '  Defender not available on this system.' -ForegroundColor Yellow }
    Track-Action 'Viewed Defender status'
}

function Sec-DefenderQuickScan {
    if (-not (Confirm-Action 'Run Defender quick scan?')) { return }
    try { Start-MpScan -ScanType QuickScan -ErrorAction Stop; Write-Host '  Quick scan started.' -ForegroundColor Green }
    catch { Write-Host '  Defender scan failed or not available.' -ForegroundColor Yellow }
    Track-Action 'Ran Defender quick scan'
}

function Sec-DefenderFullScan {
    if (-not (Confirm-Action 'Run Defender full scan? This will take a long time.')) { return }
    try { Start-MpScan -ScanType FullScan -ErrorAction Stop; Write-Host '  Full scan started.' -ForegroundColor Green }
    catch { Write-Host '  Defender scan failed or not available.' -ForegroundColor Yellow }
    Track-Action 'Ran Defender full scan'
}

function Sec-UpdateDefender {
    try { Update-MpSignature -ErrorAction Stop; Write-Host '  Signatures updated.' -ForegroundColor Green }
    catch { Write-Host '  Update failed or Defender not available.' -ForegroundColor Yellow }
    Track-Action 'Updated Defender signatures'
}

function Sec-ShowUsers {
    Get-LocalUser | Select-Object Name, Enabled, PasswordLastSet, LastLogon |
        Format-Table -AutoSize
    Track-Action 'Listed local users'
}

function Sec-LockWorkstation {
    rundll32.exe user32.dll,LockWorkStation
    Track-Action 'Locked workstation'
}

function Sec-UACInfo {
    $val = (Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System' `
            -Name ConsentPromptBehaviorAdmin -ErrorAction SilentlyContinue).ConsentPromptBehaviorAdmin
    $levels = @{
        0 = 'Never notify'
        1 = 'Notify only for app changes (no dimming)'
        2 = 'Notify for app changes (dimming on)'
        5 = 'Default - notify only when apps try to make changes'
    }
    $levelDesc = if ($levels.ContainsKey($val)) { $levels[$val] } else { 'Unknown' }
    Write-Host ("  Current UAC level: {0} - {1}" -f $val, $levelDesc) -ForegroundColor Gray
    Write-Host '  To change, open User Account Control settings:' -ForegroundColor DarkGray
    $open = Read-InputWithBossKey 'Open UAC settings? (Y/N)'
    if ($open.ToUpper() -eq 'Y') { Start-Process useraccountcontrolsettings.exe }
    Track-Action 'Viewed UAC level'
}

function Sec-PasswordPolicy {
    net accounts
    Track-Action 'Viewed password policy'
}

function Sec-DisableDiagTrack {
    if (-not (Confirm-Action 'Disable Connected User Experiences (DiagTrack) service?')) { return }
    Stop-Service -Name DiagTrack -ErrorAction SilentlyContinue
    Set-Service  -Name DiagTrack -StartupType Disabled -ErrorAction SilentlyContinue
    Write-Host '  DiagTrack disabled.' -ForegroundColor Green
    Track-Action 'Disabled DiagTrack'
}

function Sec-ClearRecentFiles {
    $path = Join-Path $env:APPDATA 'Microsoft\Windows\Recent'
    Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Host '  Recent files cleared.' -ForegroundColor Green
    Track-Action 'Cleared recent files'
}

function Sec-ClearClipboard {
    try { [System.Windows.Forms.Clipboard]::Clear() } catch { cmd /c 'echo off | clip' }
    Write-Host '  Clipboard cleared.' -ForegroundColor Green
    Track-Action 'Cleared clipboard'
}

function Sec-ListeningPorts {
    Get-NetTCPConnection -State Listen |
        Select-Object LocalAddress, LocalPort,
            @{ Name='Process'; Expression={
                try { (Get-Process -Id $_.OwningProcess -EA SilentlyContinue).Name } catch { '?' }
            }} |
        Sort-Object LocalPort |
        Format-Table -AutoSize
    Track-Action 'Listed listening ports (security view)'
}

function Sec-TopProcesses {
    Get-Process | Sort-Object CPU -Descending | Select-Object -First 25 |
        Select-Object Name, Id, CPU, WorkingSet64 |
        Format-Table -AutoSize
    Track-Action 'Listed top processes'
}

function Sec-CheckUnsigned {
    Write-Host '  Checking running processes for unsigned executables...' -ForegroundColor DarkGray
    Write-Host ''
    Get-Process | Where-Object { $_.Path } | ForEach-Object {
        $sig = Get-AuthenticodeSignature -FilePath $_.Path -ErrorAction SilentlyContinue
        if ($sig -and $sig.Status -ne 'Valid') {
            Write-Host ("  {0,-30}  {1}  {2}" -f $_.Name, $sig.Status, $_.Path) -ForegroundColor Yellow
        }
    }
    Write-Host '  Scan complete.' -ForegroundColor Green
    Track-Action 'Checked unsigned processes'
}

function Sec-SecurityAudit {
    Write-Host ''
    Write-Host '  Running security audit...' -ForegroundColor DarkGray
    Write-Host ''
    $score  = 100
    $issues = @()

    # Firewall
    $fw = Get-NetFirewallProfile -ErrorAction SilentlyContinue
    if ($fw | Where-Object { $_.Enabled -eq $false }) {
        $issues += 'Firewall is disabled on one or more profiles'
        $score  -= 20
        Write-StatusLine 'Firewall: DISABLED on at least one profile' 'ERROR'
    } else {
        Write-StatusLine 'Firewall: enabled on all profiles' 'OK'
    }

    # Defender
    try {
        $def = Get-MpComputerStatus -ErrorAction Stop
        if ($def.RealTimeProtectionEnabled) {
            Write-StatusLine 'Defender real-time protection: enabled' 'OK'
        } else {
            $issues += 'Defender real-time protection is disabled'
            $score  -= 20
            Write-StatusLine 'Defender real-time protection: DISABLED' 'ERROR'
        }
        $sigAge = ((Get-Date) - $def.AntivirusSignatureLastUpdated).Days
        if ($sigAge -gt 3) {
            $issues += "Defender signatures are $sigAge days old"
            $score  -= 10
            Write-StatusLine ("Defender signatures: {0} days old" -f $sigAge) 'WARN'
        } else {
            Write-StatusLine ("Defender signatures: {0} days old" -f $sigAge) 'OK'
        }
    } catch {
        Write-StatusLine 'Defender: not available' 'WARN'
        $score -= 10
    }

    # Guest account
    $guest = Get-LocalUser -Name Guest -ErrorAction SilentlyContinue
    if ($guest -and $guest.Enabled) {
        $issues += 'Guest account is enabled'
        $score  -= 10
        Write-StatusLine 'Guest account: ENABLED' 'WARN'
    } else {
        Write-StatusLine 'Guest account: disabled' 'OK'
    }

    # RDP
    $rdp = (Get-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' `
            -Name fDenyTSConnections -ErrorAction SilentlyContinue).fDenyTSConnections
    if ($rdp -eq 0) {
        $issues += 'RDP is enabled'
        $score  -= 10
        Write-StatusLine 'RDP: ENABLED (ensure NLA is enforced)' 'WARN'
    } else {
        Write-StatusLine 'RDP: disabled' 'OK'
    }

    # Auto-login
    $autoLogon = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' `
                  -Name AutoAdminLogon -ErrorAction SilentlyContinue).AutoAdminLogon
    if ($autoLogon -eq '1') {
        $issues += 'Auto-login is enabled'
        $score  -= 15
        Write-StatusLine 'Auto-login: ENABLED' 'ERROR'
    } else {
        Write-StatusLine 'Auto-login: disabled' 'OK'
    }

    Write-Host ''
    Write-Divider -Char '-'
    Write-Host ("  Security score: {0}/100" -f [Math]::Max($score, 0)) -ForegroundColor $(if ($score -ge 80) { 'Green' } elseif ($score -ge 50) { 'Yellow' } else { 'Red' })

    if ($issues.Count -gt 0) {
        Write-Host '  Issues found:' -ForegroundColor Yellow
        foreach ($i in $issues) { Write-Host ("    - {0}" -f $i) -ForegroundColor Gray }
    }

    $save = Read-InputWithBossKey 'Save audit report? (Y/N)'
    if ($save.ToUpper() -eq 'Y') {
        $out = Join-Path (Get-OutputFolder) "99SAK_security_audit_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
        $report = @("Security Audit - $(Get-Date)", "Score: $score/100", '', 'Issues:')
        $issues | ForEach-Object { $report += "  - $_" }
        $report | Out-File $out -Encoding UTF8
        Write-Host ("  Report saved: {0}" -f $out) -ForegroundColor Green
    }
    Track-Action "Security audit (score: $score)"
}

function Sec-RDPStatus {
    $val = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' `
            -Name fDenyTSConnections -EA SilentlyContinue).fDenyTSConnections
    $state = if ($val -eq 0) { 'ENABLED' } else { 'disabled' }
    Write-Host ("  RDP: {0}" -f $state) -ForegroundColor $(if ($val -eq 0) { 'Yellow' } else { 'Green' })
    Track-Action 'Viewed RDP status'
}

function Sec-ToggleRDP {
    $action = Read-InputWithBossKey 'Enable or disable RDP? (E/D)'
    $enable = $action.ToUpper() -eq 'E'
    if (-not (Confirm-Action ("$(if ($enable) {'Enable'} else {'Disable'}) Remote Desktop?"))) { return }
    New-SafetyRestorePoint -Description "Toggle-RDP-$(if ($enable) {'On'} else {'Off'})"
    Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' `
        -Name fDenyTSConnections -Value ([int](-not $enable))
    if ($enable) {
        Enable-NetFirewallRule -DisplayGroup 'Remote Desktop' -ErrorAction SilentlyContinue
    } else {
        Disable-NetFirewallRule -DisplayGroup 'Remote Desktop' -ErrorAction SilentlyContinue
    }
    Write-Host ("  RDP {0}." -f $(if ($enable) { 'enabled' } else { 'disabled' })) -ForegroundColor Green
    Track-Action "Toggled RDP: $(if ($enable) {'On'} else {'Off'})"
}

function Sec-SetRDPPort {
    $p = Read-InputWithBossKey 'New RDP port (default 3389)'
    if (-not $p) { return }
    New-SafetyRestorePoint -Description 'RDP-Port-Change'
    Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' `
        -Name PortNumber -Value ([int]$p) -ErrorAction SilentlyContinue
    Write-Host ("  RDP port set to: {0}" -f $p) -ForegroundColor Green
    Write-Host '  Update your firewall rules accordingly.' -ForegroundColor Yellow
    Track-Action "Set RDP port: $p"
}

function Sec-BitLockerStatus {
    try { Get-BitLockerVolume | Select-Object MountPoint, EncryptionMethod, ProtectionStatus | Format-Table -AutoSize }
    catch { Write-Host '  BitLocker is not available on this system.' -ForegroundColor Yellow }
    Track-Action 'Checked BitLocker status'
}

function Sec-ActivationStatus { slmgr /xpr; Track-Action 'Checked activation status' }

# ===========================================================================
# UTILITIES FUNCTIONS
# ===========================================================================

function Util-Screenshot {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp    = New-Object System.Drawing.Bitmap($screen.Width, $screen.Height)
    $gfx    = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
    $out = Join-Path (Get-OutputFolder) "screenshot_$(Get-Date -Format 'yyyyMMdd_HHmmss').png"
    $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $gfx.Dispose(); $bmp.Dispose()
    Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Screenshot: $out"
}

function Util-ListPrograms {
    $paths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $paths | ForEach-Object {
        Get-ItemProperty $_ -ErrorAction SilentlyContinue |
            Select-Object DisplayName, DisplayVersion, Publisher, InstallDate
    } |
    Where-Object { $_.DisplayName } |
    Sort-Object DisplayName |
    Format-Table -AutoSize
    Track-Action 'Listed installed programs'
}

function Util-CreateAdmin {
    $name = Read-InputWithBossKey 'New username'
    if (-not $name) { return }
    $pw = Read-Host -AsSecureString 'Password'
    try {
        New-LocalUser -Name $name -Password $pw -PasswordNeverExpires:$true -ErrorAction Stop
        Add-LocalGroupMember -Group 'Administrators' -Member $name -ErrorAction Stop
        Write-Host ("  Created admin user: {0}" -f $name) -ForegroundColor Green
    } catch {
        Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
    Track-Action "Created local admin: $name"
}

function Util-RemoveUser {
    $name = Read-InputWithBossKey 'Username to remove'
    if (-not $name) { return }
    if (-not (Confirm-Action "Remove local user '$name'?")) { return }
    try { Remove-LocalUser -Name $name -ErrorAction Stop; Write-Host "  Removed: $name" -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Removed user: $name"
}

function Util-ChangePassword {
    $name = Read-InputWithBossKey 'Username'
    if (-not $name) { return }
    $pw = Read-Host -AsSecureString 'New password'
    try { Set-LocalUser -Name $name -Password $pw -ErrorAction Stop; Write-Host '  Password changed.' -ForegroundColor Green }
    catch { Write-Host ("  Failed: {0}" -f $_.Exception.Message) -ForegroundColor Red }
    Track-Action "Changed password for: $name"
}

function Util-TopProcesses {
    Get-Process | Sort-Object CPU -Descending | Select-Object -First 25 |
        Select-Object Name, Id,
            @{ N='CPU (s)'; E={ [math]::Round($_.CPU, 1) } },
            @{ N='RAM (MB)'; E={ [math]::Round($_.WorkingSet64 / 1MB, 1) } } |
        Format-Table -AutoSize
    Track-Action 'Listed top processes'
}

function Util-KillProcess {
    $name = Read-InputWithBossKey 'Process name'
    if (-not $name) { return }
    if (-not (Confirm-Action "Kill all processes named '$name'?")) { return }
    Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Host '  Done.' -ForegroundColor Green
    Track-Action "Killed process: $name"
}

function Util-RestartExplorer {
    if (-not (Confirm-Action 'Restart Windows Explorer? Desktop will briefly disappear.')) { return }
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Start-Process explorer
    Write-Host '  Explorer restarted.' -ForegroundColor Green
    Track-Action 'Restarted Explorer'
}

function Util-SetTimezone {
    tzutil /l
    $tz = Read-InputWithBossKey 'Timezone ID from above list'
    if (-not $tz) { return }
    tzutil /s $tz
    Write-Host ("  Timezone set: {0}" -f $tz) -ForegroundColor Green
    Track-Action "Set timezone: $tz"
}

function Util-EventLogs {
    Write-Host '  Most recent 30 System errors/warnings:' -ForegroundColor DarkGray
    Write-Host ''
    try {
        Get-WinEvent -LogName System -MaxEvents 30 -ErrorAction Stop |
            Where-Object { $_.Level -le 3 } |
            Select-Object TimeCreated, LevelDisplayName, Id, Message |
            ForEach-Object {
                Write-Host ("  {0}  [{1}]  {2}" -f $_.TimeCreated.ToString('yyyy-MM-dd HH:mm'), $_.LevelDisplayName.PadRight(7), $_.Message.Substring(0, [Math]::Min(60, $_.Message.Length))) `
                    -ForegroundColor $(if ($_.Level -eq 2) { 'Red' } else { 'Yellow' })
            }
    } catch {
        Get-EventLog -LogName System -Newest 30 -EntryType Error,Warning |
            Format-Table -AutoSize
    }
    $save = Read-InputWithBossKey 'Save to .txt? (Y/N)'
    if ($save.ToUpper() -eq 'Y') {
        $out = Join-Path (Get-OutputFolder) "event_log_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
        Get-WinEvent -LogName System -MaxEvents 200 |
            Where-Object { $_.Level -le 3 } |
            Select-Object TimeCreated, LevelDisplayName, Id, Message |
            Out-File $out -Encoding UTF8
        Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    }
    Track-Action 'Viewed event logs'
}

function Util-ExportSysInfo {
    $out = Join-Path (Get-OutputFolder) "sysinfo_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Get-ComputerInfo | Out-File $out -Encoding UTF8 -Force
    Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Exported system info: $out"
}

function Util-DisablePnP {
    Get-PnpDevice | Select-Object -First 30 | Format-Table -AutoSize
    $dev = Read-InputWithBossKey 'Device InstanceId'
    if (-not $dev) { return }
    Disable-PnpDevice -InstanceId $dev -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host '  Device disabled.' -ForegroundColor Green
    Track-Action "Disabled PnP device: $dev"
}

function Util-EjectCD {
    try { (New-Object -ComObject WMPlayer.OCX).cdromCollection.Item(0).Eject() }
    catch { Write-Host '  No optical drive found or WMPlayer unavailable.' -ForegroundColor Yellow }
    Track-Action 'Ejected CD/DVD'
}

function Util-MountISO {
    $p = Read-InputWithBossKey 'Path to ISO'
    if (-not $p) { return }
    Mount-DiskImage -ImagePath $p -ErrorAction SilentlyContinue
    Write-Host ("  Mounted: {0}" -f $p) -ForegroundColor Green
    Track-Action "Mounted ISO: $p"
}

function Util-DismountISO {
    $p = Read-InputWithBossKey 'Path to ISO'
    if (-not $p) { return }
    Dismount-DiskImage -ImagePath $p -ErrorAction SilentlyContinue
    Write-Host ("  Dismounted: {0}" -f $p) -ForegroundColor Green
    Track-Action "Dismounted ISO: $p"
}

function Util-OpenRegistry {
    Start-Process regedit
    Track-Action 'Opened Registry Editor'
}

function Util-BackupRegistry {
    $out = Join-Path (Get-OutputFolder) "registry_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss').reg"
    reg export HKLM $out /y 2>&1
    Write-Host ("  Registry backup saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Backed up registry: $out"
}

function Util-RestoreRegistry {
    $file = Read-InputWithBossKey 'Path to .reg file'
    if (-not $file) { return }
    if (-not (Confirm-Action "Import registry from '$file'?")) { return }
    reg import $file
    Track-Action "Imported registry: $file"
}

# ===========================================================================
# MISC FUNCTIONS
# ===========================================================================

function Misc-ShowSMBShares {
    Get-SmbShare | Select-Object Name, Path, Description | Format-Table -AutoSize
    Track-Action 'Listed SMB shares'
}

function Misc-NewSMBShare {
    $name = Read-InputWithBossKey 'Share name'
    $path = Read-InputWithBossKey 'Path to share'
    if (-not $name -or -not $path) { return }
    $access = (Read-InputWithBossKey 'Everyone gets: R = read-only (default), C = change').ToUpper()
    try {
        if ($access -eq 'C') {
            New-SmbShare -Name $name -Path $path -FullAccess 'Administrators' -ChangeAccess 'Everyone' -ErrorAction Stop | Out-Null
        } else {
            New-SmbShare -Name $name -Path $path -FullAccess 'Administrators' -ReadAccess 'Everyone' -ErrorAction Stop | Out-Null
        }
        Write-Host ("  Share created: {0} -> {1}  (Administrators: full, Everyone: {2})" -f $name, $path, $(if ($access -eq 'C') { 'change' } else { 'read' })) -ForegroundColor Green
    } catch { Write-StatusLine $_.Exception.Message 'ERROR'; return }
    Track-Action "Created SMB share: $name"
}

function Misc-RemoveSMBShare {
    $name = Read-InputWithBossKey 'Share name to remove'
    if (-not $name) { return }
    if (-not (Confirm-Action "Remove share '$name'?")) { return }
    Remove-SmbShare -Name $name -Force -ErrorAction SilentlyContinue
    Write-Host '  Share removed.' -ForegroundColor Green
    Track-Action "Removed SMB share: $name"
}

function Misc-MapDrive {
    $letter = Read-InputWithBossKey 'Drive letter (e.g. Z:)'
    $path   = Read-InputWithBossKey 'Network path (\\server\share)'
    if (-not $letter -or -not $path) { return }
    New-PSDrive -Name $letter.TrimEnd(':') -PSProvider FileSystem -Root $path -Persist -ErrorAction SilentlyContinue
    Write-Host ("  Mapped {0} to {1}" -f $letter, $path) -ForegroundColor Green
    Track-Action "Mapped drive $letter to $path"
}

function Misc-UnmapDrive {
    $letter = Read-InputWithBossKey 'Drive letter to remove (e.g. Z:)'
    if (-not $letter) { return }
    Remove-PSDrive -Name $letter.TrimEnd(':') -Force -ErrorAction SilentlyContinue
    net use $letter /delete /y 2>&1 | Out-Null
    Write-Host ("  Removed: {0}" -f $letter) -ForegroundColor Green
    Track-Action "Unmapped drive: $letter"
}

function Misc-SyncTime {
    w32tm /resync
    Write-Host '  Time synchronized.' -ForegroundColor Green
    Track-Action 'Synced system time'
}

function Misc-ExportARP {
    $out = Join-Path (Get-OutputFolder) "arp_cache_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    arp -a | Out-File $out -Encoding UTF8
    Write-Host ("  ARP cache saved: {0}" -f $out) -ForegroundColor Green
    Track-Action "Exported ARP cache: $out"
}

function Misc-ToggleHibernate {
    $a = Read-InputWithBossKey 'on / off / status'
    switch ($a.ToLower()) {
        'on'     { powercfg -h on;  Write-Host '  Hibernate enabled.'  -ForegroundColor Green  }
        'off'    { powercfg -h off; Write-Host '  Hibernate disabled.' -ForegroundColor Yellow }
        default  { powercfg /availablesleepstates }
    }
    Track-Action "Toggle hibernate: $a"
}

function Misc-BackupAll {
    $zip = Join-Path (Get-OutputFolder) "99SAK_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss').zip"
    Compress-Archive -Path "$script:RootDir\*" -DestinationPath $zip -Force
    Write-Host ("  Backup created: {0}" -f $zip) -ForegroundColor Green
    Track-Action "Created full backup: $zip"
}

# ===========================================================================
# DEBLOAT FUNCTIONS
# ===========================================================================

function Debloat-ListBloatware {
    $data = Get-DataFile 'debloat_list.json'
    if (-not $data) { Write-Host '  debloat_list.json not found.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host ('  {0,-40}  {1,-10}  {2}' -f 'App', 'Risk', 'Status') -ForegroundColor White
    Write-Divider -Char '-'
    foreach ($app in $data.apps) {
        $installed = $null -ne (Get-AppxPackage -Name $app.packageName -ErrorAction SilentlyContinue)
        $status    = if ($installed) { 'Installed' } else { 'Not found' }
        $color     = if ($installed) { 'Yellow'    } else { 'DarkGray'  }
        Write-Host ('  {0,-40}  {1,-10}  {2}' -f $app.name, $app.risk, $status) -ForegroundColor $color
    }
    Track-Action 'Listed bloatware apps'
}

function Debloat-RemoveByCategory {
    param([string]$Category)
    $data = Get-DataFile 'debloat_list.json'
    if (-not $data) { Write-Host '  debloat_list.json not found.' -ForegroundColor Yellow; return }
    $targets = $data.apps | Where-Object { $_.category -eq $Category }
    if (-not $targets) { Write-Host "  No apps in category: $Category" -ForegroundColor Yellow; return }
    if (-not (Confirm-Action ("Remove {0} app(s) in category '{1}'? A restore point will be created." -f $targets.Count, $Category))) { return }
    New-SafetyRestorePoint -Description "Debloat-$Category"
    foreach ($app in $targets) {
        $pkg = Get-AppxPackage -Name $app.packageName -ErrorAction SilentlyContinue
        if ($pkg) {
            try {
                Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
                Write-StatusLine ("Removed: {0}" -f $app.name) 'OK'
            } catch {
                Write-StatusLine ("Failed: {0} - {1}" -f $app.name, $_.Exception.Message) 'WARN'
            }
        } else {
            Write-StatusLine ("Not installed: {0}" -f $app.name) 'INFO'
        }
    }
    Track-Action "Debloat category: $Category"
}

function Debloat-RemoveOneDrive {
    if (-not (Confirm-Action 'Remove OneDrive? This will uninstall OneDrive from this user. Files in OneDrive folder will NOT be deleted.')) { return }
    New-SafetyRestorePoint -Description 'Remove-OneDrive'
    try {
        # Stop OneDrive processes
        Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 2

        # Uninstall
        $odu = "$env:SystemRoot\SysWOW64\OneDriveSetup.exe"
        if (-not (Test-Path $odu)) { $odu = "$env:SystemRoot\System32\OneDriveSetup.exe" }
        if (Test-Path $odu) {
            Start-Process $odu -ArgumentList '/uninstall' -Wait
            Write-StatusLine 'OneDrive uninstalled' 'OK'
        } else {
            Write-StatusLine 'OneDrive setup not found - may already be removed' 'WARN'
        }

        # Remove AppX package
        $pkg = Get-AppxPackage -Name 'Microsoft.OneDriveSync' -ErrorAction SilentlyContinue
        if ($pkg) { Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction SilentlyContinue }

        # Remove from Explorer sidebar (registry)
        $paths = @(
            'HKCR:\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
            'HKCR:\Wow6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        )
        foreach ($rp in $paths) {
            if (Test-Path $rp) {
                Set-ItemProperty $rp -Name 'System.IsPinnedToNameSpaceTree' -Value 0 -ErrorAction SilentlyContinue
            }
        }

        Write-Host '  OneDrive removed.' -ForegroundColor Green
    } catch {
        Write-Host ("  Partial failure: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
    }
    Track-Action 'Removed OneDrive'
}

function Debloat-TelemetryServices {
    $data = Get-DataFile 'debloat_list.json'
    if (-not $data) { return }
    Write-Host ''
    Write-Host ('  {0,-20}  {1,-40}  {2}' -f 'Service', 'Display Name', 'Status') -ForegroundColor White
    Write-Divider -Char '-'
    foreach ($svc in $data.services) {
        $s = Get-Service -Name $svc.name -ErrorAction SilentlyContinue
        $st = if ($s) { $s.Status } else { 'Not found' }
        Write-Host ('  {0,-20}  {1,-40}  {2}' -f $svc.name, $svc.displayName, $st) -ForegroundColor Gray
    }
    Write-Host ''
    $svcName = Read-InputWithBossKey 'Service name to disable (Enter to skip)'
    if ($svcName) {
        if (-not (Confirm-Action "Disable service '$svcName'?")) { return }
        try {
            Stop-Service -Name $svcName -Force -ErrorAction Stop
            Set-Service  -Name $svcName -StartupType Disabled -ErrorAction Stop
            Write-StatusLine "Disabled: $svcName" 'OK'
        } catch {
            Write-StatusLine "Failed: $svcName - $($_.Exception.Message)" 'WARN'
        }
        Track-Action "Disabled service: $svcName"
    }
}

function Debloat-StartupCleaner {
    Write-Host '  Startup entries:' -ForegroundColor DarkGray
    Write-Host ''

    $entries = @()

    # Registry HKCU
    $hkcu = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -EA SilentlyContinue
    if ($hkcu) {
        $hkcu.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object {
            $entries += [PSCustomObject]@{ Source='HKCU Run'; Name=$_.Name; Command=$_.Value }
        }
    }

    # Registry HKLM
    $hklm = Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run' -EA SilentlyContinue
    if ($hklm) {
        $hklm.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object {
            $entries += [PSCustomObject]@{ Source='HKLM Run'; Name=$_.Name; Command=$_.Value }
        }
    }

    $i = 1
    foreach ($e in $entries) {
        Write-Host ("  {0,2}.  [{1}]  {2,-30}  {3}" -f $i, $e.Source, $e.Name, (([string]$e.Command).Substring(0, [Math]::Min(50, ([string]$e.Command).Length)))) -ForegroundColor Gray
        $i++
    }

    $save = Read-InputWithBossKey 'Export startup list to .txt? (Y/N)'
    if ($save.ToUpper() -eq 'Y') {
        $out = Join-Path (Get-OutputFolder) "startup_apps_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
        $entries | Format-Table -AutoSize | Out-File $out -Encoding UTF8
        Write-Host ("  Saved: {0}" -f $out) -ForegroundColor Green
    }
    Track-Action 'Viewed startup apps'
}

function Debloat-VisualPerformance {
    param([switch]$Restore)
    if ($Restore) {
        if (-not (Confirm-Action 'Restore default visual effects?')) { return }
        $regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'
        Set-ItemProperty $regPath -Name VisualFXSetting -Value 0 -ErrorAction SilentlyContinue
        Write-Host '  Visual effects restored to defaults.' -ForegroundColor Green
        Track-Action 'Restored visual effects'
    } else {
        if (-not (Confirm-Action 'Set Windows to Performance mode (disables animations/transparency)?')) { return }
        $regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'
        if (-not (Test-Path $regPath)) { New-Item $regPath -Force | Out-Null }
        Set-ItemProperty $regPath -Name VisualFXSetting -Value 2 -ErrorAction SilentlyContinue


        Write-Host '  Performance mode applied.' -ForegroundColor Green
        Write-Host '  Log out and back in or restart Explorer to see full effect.' -ForegroundColor DarkGray
        Track-Action 'Set visual effects to performance mode'
    }
}

function Debloat-DisableBingSearch {
    if (-not (Confirm-Action 'Disable Bing search results in Start menu?')) { return }
    New-SafetyRestorePoint -Description 'Disable-BingSearch'
    $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'
    if (-not (Test-Path $path)) { New-Item $path -Force | Out-Null }
    Set-ItemProperty $path -Name BingSearchEnabled -Value 0 -ErrorAction SilentlyContinue
    Set-ItemProperty $path -Name CortanaConsent    -Value 0 -ErrorAction SilentlyContinue
    Write-Host '  Bing search disabled in Start menu.' -ForegroundColor Green
    Track-Action 'Disabled Bing search in Start menu'
}

function Debloat-ApplyRegistryTweaks {
    $data = Get-DataFile 'debloat_list.json'
    if (-not $data -or -not $data.registryTweaks) { return }
    Write-Host ''
    $i = 1
    foreach ($t in $data.registryTweaks) {
        Write-Host ("  {0,2}.  [{1}]  {2}" -f $i, $t.risk, $t.name) -ForegroundColor Gray
        Write-Host ("        {0}" -f $t.description) -ForegroundColor DarkGray
        $i++
    }
    Write-Host ''
    $sel = Read-InputWithBossKey 'Apply all? (Y) or number to apply single'
    if ($sel.ToUpper() -eq 'Y') {
        if (-not (Confirm-Action 'Apply all registry tweaks? A restore point will be created.')) { return }
        New-SafetyRestorePoint -Description 'RegistryTweaks'
        foreach ($t in $data.registryTweaks) {
            try {
                if (-not (Test-Path $t.path)) { New-Item $t.path -Force | Out-Null }
                Set-ItemProperty -Path $t.path -Name $t.key -Value $t.value -ErrorAction Stop
                Write-StatusLine $t.name 'OK'
            } catch {
                Write-StatusLine ("$($t.name): {0}" -f $_.Exception.Message) 'WARN'
            }
        }
        Track-Action 'Applied all registry tweaks'
    } elseif ($sel -match '^\d+$') {
        $idx = [int]$sel - 1
        if ($idx -ge 0 -and $idx -lt $data.registryTweaks.Count) {
            $t = $data.registryTweaks[$idx]
            if (-not (Confirm-Action "Apply: $($t.name)?")) { return }
            New-SafetyRestorePoint -Description "RegTweak-$($t.name)"
            try {
                if (-not (Test-Path $t.path)) { New-Item $t.path -Force | Out-Null }
                Set-ItemProperty -Path $t.path -Name $t.key -Value $t.value -ErrorAction Stop
                Write-StatusLine $t.name 'OK'
            } catch {
                Write-StatusLine ("$($t.name): {0}" -f $_.Exception.Message) 'WARN'
            }
            Track-Action "Registry tweak: $($t.name)"
        }
    }
}

# ===========================================================================
# V3 ADDITIONS - NETWORKING
# ===========================================================================

function Net-ResetDNSToDHCP {
    $adapters = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' }
    if (-not $adapters) { Write-Host '  No active adapters found.' -ForegroundColor Yellow; return }
    $adapters | ForEach-Object { Write-Host ("    {0}" -f $_.Name) -ForegroundColor Gray }
    $iface = Read-InputWithBossKey ('Adapter name (Enter for ' + $adapters[0].Name + ')')
    if (-not $iface) { $iface = $adapters[0].Name }
    if (-not (Confirm-Action "Reset DNS on '$iface' back to automatic (DHCP)?")) { return }
    try {
        Set-DnsClientServerAddress -InterfaceAlias $iface -ResetServerAddresses -ErrorAction Stop
        ipconfig /flushdns | Out-Null
        Write-StatusLine "DNS on $iface reset to DHCP-provided servers" 'OK'
    } catch { Write-StatusLine $_.Exception.Message 'ERROR'; Track-Error "Reset DNS: $_" }
    Track-Action "Reset DNS to DHCP on $iface"
}

function Net-PublicIP {
    try {
        $ip4 = (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 8 -ErrorAction Stop)
        Write-KeyValue 'Public IPv4' $ip4 -ValueColor Green
    } catch { Write-KeyValue 'Public IPv4' 'unavailable (offline or blocked)' -ValueColor Yellow }
    try {
        $ip6 = (Invoke-RestMethod -Uri 'https://api64.ipify.org' -TimeoutSec 8 -ErrorAction Stop)
        if ($ip6 -and $ip6 -ne $ip4) { Write-KeyValue 'Public IPv6' $ip6 -ValueColor Green }
    } catch {}
    Track-Action 'Public IP lookup'
}

function Net-SpeedTest {
    Write-Host '  Measuring against speed.cloudflare.com (about 25 MB down, 5 MB up)...' -ForegroundColor DarkGray
    try {
        $lat = @()
        for ($i = 0; $i -lt 5; $i++) { $l = Test-TcpEndpoint -HostName 'speed.cloudflare.com' -Port 443 -TimeoutMs 3000; if ($l -ge 0) { $lat += $l } }
        if ($lat.Count) { Write-KeyValue 'Latency' ('{0} ms (min {1}, jitter {2})' -f [int]($lat | Measure-Object -Average).Average, ($lat | Measure-Object -Minimum).Minimum, (($lat | Measure-Object -Maximum).Maximum - ($lat | Measure-Object -Minimum).Minimum)) }
        $wc = New-Object System.Net.WebClient
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $data = $wc.DownloadData('https://speed.cloudflare.com/__down?bytes=25000000')
        $sw.Stop()
        $down = ($data.Length * 8 / 1e6) / $sw.Elapsed.TotalSeconds
        Write-KeyValue 'Download' ('{0:N1} Mbps' -f $down) -ValueColor Green
        $payload = New-Object byte[] 5000000
        $sw.Restart()
        $null = $wc.UploadData('https://speed.cloudflare.com/__up', 'POST', $payload)
        $sw.Stop()
        $up = ($payload.Length * 8 / 1e6) / $sw.Elapsed.TotalSeconds
        Write-KeyValue 'Upload' ('{0:N1} Mbps' -f $up) -ValueColor Green
        $wc.Dispose()
        Track-Action ('Speed test: {0:N1} down / {1:N1} up Mbps' -f $down, $up)
    } catch {
        Write-StatusLine ("Speed test failed: {0}" -f $_.Exception.Message) 'ERROR'
        Track-Error "Speed test: $_"
    }
}

function Net-TestPort {
    $t = Read-InputWithBossKey 'Host or IP'
    if (-not $t) { return }
    $p = Read-InputWithBossKey 'TCP port'
    if ($p -notmatch '^\d+$') { return }
    $ms = Test-TcpEndpoint -HostName $t -Port ([int]$p) -TimeoutMs 3000
    if ($ms -ge 0) { Write-StatusLine ("{0}:{1} is OPEN ({2} ms)" -f $t, $p, $ms) 'OK' }
    else { Write-StatusLine ("{0}:{1} is closed, filtered or unreachable" -f $t, $p) 'WARN' }
    Track-Action "Port test $t`:$p"
}

function Net-PingMonitor {
    $t = Read-InputWithBossKey 'Target (Enter for 1.1.1.1)'
    if (-not $t) { $t = '1.1.1.1' }
    $n = Read-InputWithBossKey 'Number of pings (Enter for 30)'
    if ($n -notmatch '^\d+$') { $n = 30 }
    $times = @(); $lost = 0
    $ping = New-Object System.Net.NetworkInformation.Ping
    Write-Host '  Press any key to stop early.' -ForegroundColor DarkGray
    for ($i = 1; $i -le [int]$n; $i++) {
        try { $r = $ping.Send($t, 2000) } catch { $r = $null }
        if ($r -and $r.Status -eq 'Success') {
            $times += $r.RoundtripTime
            Write-Host ("  {0,3}  reply from {1}  {2} ms" -f $i, $r.Address, $r.RoundtripTime) -ForegroundColor Gray
        } else {
            $lost++
            Write-Host ("  {0,3}  timeout" -f $i) -ForegroundColor Red
        }
        if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); break }
        Start-Sleep -Milliseconds 700
    }
    $sent = $times.Count + $lost
    Write-Divider
    if ($times.Count -gt 0) {
        $jit = 0
        for ($j = 1; $j -lt $times.Count; $j++) { $jit += [Math]::Abs($times[$j] - $times[$j - 1]) }
        if ($times.Count -gt 1) { $jit = $jit / ($times.Count - 1) }
        Write-Host ("  Sent {0}, lost {1} ({2:N0}%)  min {3} / avg {4:N0} / max {5} ms  jitter {6:N1} ms" -f $sent, $lost, (100 * $lost / [Math]::Max(1, $sent)), ($times | Measure-Object -Minimum).Minimum, ($times | Measure-Object -Average).Average, ($times | Measure-Object -Maximum).Maximum, $jit) -ForegroundColor $(if ($lost -eq 0) { 'Green' } else { 'Yellow' })
    } else { Write-Host '  All packets lost.' -ForegroundColor Red }
    Track-Action "Ping monitor $t ($lost lost)"
}

function Net-MTUDiscover {
    $t = Read-InputWithBossKey 'Target (Enter for 1.1.1.1)'
    if (-not $t) { $t = '1.1.1.1' }
    Write-Host '  Searching the largest unfragmented payload...' -ForegroundColor DarkGray
    $lo = 500; $hi = 1472; $best = 0
    $ping = New-Object System.Net.NetworkInformation.Ping
    $opt = New-Object System.Net.NetworkInformation.PingOptions(64, $true)
    while ($lo -le $hi) {
        $mid = [int](($lo + $hi) / 2)
        $ok = $false
        try { $ok = ($ping.Send($t, 2000, (New-Object byte[] $mid), $opt).Status -eq 'Success') } catch {}
        if ($ok) { $best = $mid; $lo = $mid + 1 } else { $hi = $mid - 1 }
    }
    if ($best -gt 0) { Write-StatusLine ("Max payload {0} bytes -> path MTU {1}" -f $best, ($best + 28)) 'OK' }
    else { Write-StatusLine 'Target did not answer ICMP' 'WARN' }
    Track-Action "MTU discovery $t"
}

function Net-ShowDNSCache {
    Get-DnsClientCache -ErrorAction SilentlyContinue | Select-Object -First 60 Entry, Type, Data, TimeToLive | Format-Table -AutoSize
    Track-Action 'Viewed DNS cache'
}

function Net-ProxyStatus {
    Write-SectionLabel 'WinHTTP (system services)'
    netsh winhttp show proxy
    Write-SectionLabel 'User (WinINET / browsers)'
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    Write-KeyValue 'Proxy enabled' $(if ($ie.ProxyEnable -eq 1) { 'YES' } else { 'no' })
    Write-KeyValue 'Proxy server' ([string]$ie.ProxyServer)
    Write-KeyValue 'Auto-config URL' ([string]$ie.AutoConfigURL)
    Track-Action 'Viewed proxy settings'
}

function Net-ResetProxy {
    if (-not (Confirm-Action 'Remove WinHTTP and user proxy settings (malware often sets these)?')) { return }
    netsh winhttp reset proxy | Out-Null
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty $k -Name ProxyEnable -Value 0 -ErrorAction SilentlyContinue
    Remove-ItemProperty $k -Name ProxyServer, AutoConfigURL -ErrorAction SilentlyContinue
    Write-StatusLine 'Proxy settings cleared' 'OK'
    Track-Action 'Reset proxy settings'
}

function Net-SetNetworkProfile {
    Get-NetConnectionProfile | ForEach-Object { Write-Host ("  {0,-30} {1,-12} {2}" -f $_.InterfaceAlias, $_.NetworkCategory, $_.Name) -ForegroundColor Gray }
    $iface = Read-InputWithBossKey 'Interface alias'
    if (-not $iface) { return }
    $cat = (Read-InputWithBossKey 'Private or Public? (P/U)').ToUpper()
    $val = if ($cat -eq 'P') { 'Private' } elseif ($cat -eq 'U') { 'Public' } else { return }
    try { Set-NetConnectionProfile -InterfaceAlias $iface -NetworkCategory $val -ErrorAction Stop; Write-StatusLine "$iface set to $val" 'OK' }
    catch { Write-StatusLine $_.Exception.Message 'ERROR' }
    Track-Action "Network profile $iface -> $val"
}

function Net-WlanReport {
    netsh wlan show wlanreport | Out-Null
    $f = Join-Path $env:ProgramData 'Microsoft\Windows\WlanReport\wlan-report-latest.html'
    if (Test-Path $f) { Write-StatusLine "Report: $f" 'OK'; Start-Process $f }
    else { Write-StatusLine 'No Wi-Fi report produced (no wireless adapter?)' 'WARN' }
    Track-Action 'Wi-Fi report'
}

# ===========================================================================
# V3 ADDITIONS - SYSTEM
# ===========================================================================

function Sys-GPUpdate { gpupdate /force; Track-Action 'gpupdate /force' }

function Sys-GPResult {
    $out = Join-Path (Get-OutputFolder) ("gpresult_{0}.html" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    gpresult /h $out /f | Out-Null
    if (Test-Path $out) { Write-StatusLine "Saved $out" 'OK'; Start-Process $out } else { Write-StatusLine 'gpresult produced no report' 'WARN' }
    Track-Action 'gpresult report'
}

function Sys-LargestFiles {
    $p = Read-InputWithBossKey ("Folder to scan (Enter for {0}\)" -f $env:SystemDrive)
    if (-not $p) { $p = "$env:SystemDrive\" }
    Write-Host '  Scanning, this can take a minute on large drives...' -ForegroundColor DarkGray
    Get-ChildItem -Path $p -Recurse -File -Force -ErrorAction SilentlyContinue |
        Sort-Object Length -Descending | Select-Object -First 25 |
        ForEach-Object { Write-Host ('  {0,10}  {1}' -f (Format-Bytes $_.Length), $_.FullName) -ForegroundColor Gray }
    Track-Action "Largest files in $p"
}

function Sys-ComponentCleanup {
    if (-not (Confirm-Action 'Run DISM component store cleanup (frees WinSxS space, cannot uninstall older updates afterwards)?')) { return }
    DISM /Online /Cleanup-Image /StartComponentCleanup
    Track-Action 'DISM StartComponentCleanup'
}

function Sys-DiskCleanup { Start-Process cleanmgr.exe -ArgumentList "/d $($env:SystemDrive.TrimEnd(':')) /VERYLOWDISK"; Track-Action 'Disk Cleanup launched' }

function Sys-WUScan {
    Start-Process UsoClient.exe -ArgumentList 'StartScan' -WindowStyle Hidden
    Write-StatusLine 'Windows Update scan requested. Progress shows in Settings > Windows Update.' 'OK'
    Track-Action 'Windows Update scan'
}

function Sys-Reliability { Start-Process perfmon.exe -ArgumentList '/rel'; Track-Action 'Opened Reliability Monitor' }

function Sys-RebootToFirmware {
    if (-not (Confirm-Action 'Reboot straight into UEFI/BIOS setup in 10 seconds?')) { return }
    shutdown /r /fw /t 10
    if ($LASTEXITCODE -ne 0) { Write-StatusLine 'Firmware reboot not supported (legacy BIOS?)' 'WARN' }
    Track-Action 'Reboot to firmware'
}

function Sys-RebootToRecovery {
    if (-not (Confirm-Action 'Reboot into Advanced Startup (WinRE: Safe Mode, System Restore, command prompt) in 10 seconds?')) { return }
    shutdown /r /o /t 10
    Track-Action 'Reboot to WinRE'
}

# ===========================================================================
# V3 ADDITIONS - SECURITY
# ===========================================================================

function Sec-LocalAdmins {
    try {
        Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop |
            ForEach-Object { Write-Host ('  {0,-40} {1,-10} {2}' -f $_.Name, $_.ObjectClass, $_.PrincipalSource) -ForegroundColor Gray }
    } catch { net localgroup administrators }
    Track-Action 'Listed local administrators'
}

function Sec-FailedLogons {
    Write-Host '  Failed logons (event 4625) in the last 24 hours:' -ForegroundColor DarkGray
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625; StartTime = (Get-Date).AddDays(-1) } -MaxEvents 500 -ErrorAction Stop
        $ev | ForEach-Object {
            [PSCustomObject]@{ User = $_.Properties[5].Value; Source = $_.Properties[19].Value; Type = $_.Properties[10].Value }
        } | Group-Object User, Source | Sort-Object Count -Descending | Select-Object -First 15 |
            ForEach-Object { Write-Host ('  {0,5}x  {1}' -f $_.Count, $_.Name) -ForegroundColor Yellow }
        Write-StatusLine ("{0} failed logon events" -f $ev.Count) $(if ($ev.Count -gt 20) { 'WARN' } else { 'INFO' })
    } catch { Write-StatusLine 'No failed logons recorded (or auditing disabled)' 'OK' }
    Track-Action 'Failed logon review'
}

function Sec-DefenderExclusions {
    try {
        $p = Get-MpPreference -ErrorAction Stop
        $any = $false
        foreach ($k in 'ExclusionPath', 'ExclusionProcess', 'ExclusionExtension', 'ExclusionIpAddress') {
            foreach ($v in @($p.$k)) { if ($v) { $any = $true; Write-StatusLine ("{0}: {1}" -f $k, $v) 'WARN' } }
        }
        if (-not $any) { Write-StatusLine 'No Defender exclusions configured' 'OK' }
        else { Write-Host '  Unexpected exclusions are a common malware persistence trick. Verify each one.' -ForegroundColor DarkGray }
    } catch { Write-StatusLine 'Defender preferences unavailable' 'WARN' }
    Track-Action 'Defender exclusions'
}

function Sec-ThirdPartyTasks {
    Write-Host '  Scheduled tasks outside \Microsoft\ (review for persistence):' -ForegroundColor DarkGray
    Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' } |
        ForEach-Object {
            $act = ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)".Trim() }) -join '; '
            Write-Host ('  {0,-45} {1}' -f ($_.TaskPath + $_.TaskName), $act) -ForegroundColor Gray
        }
    Track-Action 'Third-party scheduled tasks'
}

function Sec-SMBv1 {
    $cfg = Get-SmbServerConfiguration -ErrorAction SilentlyContinue
    if ($cfg -and $cfg.EnableSMB1Protocol) {
        Write-StatusLine 'SMBv1 server is ENABLED (WannaCry-era protocol)' 'ERROR'
        if (Confirm-Action 'Disable SMBv1 server now?') {
            Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force
            Write-StatusLine 'SMBv1 disabled' 'OK'
            Track-Action 'Disabled SMBv1'
        }
    } else { Write-StatusLine 'SMBv1 server is disabled' 'OK' }
    Track-Action 'SMBv1 check'
}

function Sec-RecentInstalls {
    Write-Host '  Programs installed in the last 14 days:' -ForegroundColor DarkGray
    $cut = (Get-Date).AddDays(-14).ToString('yyyyMMdd')
    @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*') |
        ForEach-Object { Get-ItemProperty $_ -ErrorAction SilentlyContinue } |
        Where-Object { $_.DisplayName -and $_.InstallDate -and $_.InstallDate -ge $cut } |
        Sort-Object InstallDate -Descending |
        ForEach-Object { Write-Host ('  {0}  {1,-45} {2}' -f $_.InstallDate, $_.DisplayName, $_.Publisher) -ForegroundColor Gray }
    Track-Action 'Recent installs'
}

# ===========================================================================
# V3 ADDITIONS - UTILITIES
# ===========================================================================

function Util-QuickLaunch {
    $tools = [ordered]@{
        '1' = @('Device Manager', 'devmgmt.msc');      '2' = @('Computer Management', 'compmgmt.msc')
        '3' = @('Services', 'services.msc');            '4' = @('Event Viewer', 'eventvwr.msc')
        '5' = @('Disk Management', 'diskmgmt.msc');     '6' = @('Network Connections', 'ncpa.cpl')
        '7' = @('Programs and Features', 'appwiz.cpl'); '8' = @('System Properties', 'sysdm.cpl')
        '9' = @('System Information', 'msinfo32.exe');  '10' = @('Task Scheduler', 'taskschd.msc')
        '11' = @('Local Users and Groups', 'lusrmgr.msc'); '12' = @('Group Policy Editor', 'gpedit.msc')
        '13' = @('Resource Monitor', 'resmon.exe');     '14' = @('Firewall (advanced)', 'wf.msc')
        '15' = @('Certificates (machine)', 'certlm.msc'); '16' = @('Power Options', 'powercfg.cpl')
    }
    $items = foreach ($k in $tools.Keys) { @{ Key = $k; Desc = $tools[$k][0]; Badge = '' } }
    Write-OptionColumns -Items @($items) -ColWidth 40
    $c = Read-InputWithBossKey 'Open which'
    if ($tools.Contains($c)) {
        try { Start-Process $tools[$c][1] -ErrorAction Stop; Track-Action ("Opened {0}" -f $tools[$c][0]) }
        catch { Write-StatusLine ("{0} is not available on this edition" -f $tools[$c][0]) 'WARN' }
    }
}

function Util-PasswordGen {
    $len = Read-InputWithBossKey 'Length (Enter for 20)'
    if ($len -notmatch '^\d+$' -or [int]$len -lt 8) { $len = 20 }
    $set = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_=+?'.ToCharArray()
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] ([int]$len)
    $rng.GetBytes($bytes)
    $pw = -join ($bytes | ForEach-Object { $set[$_ % $set.Length] })
    Write-Host ''
    Write-Host ("  {0}" -f $pw) -ForegroundColor Green
    try { Set-Clipboard -Value $pw; Write-Host '  Copied to clipboard.' -ForegroundColor DarkGray } catch {}
    Track-Action 'Generated password'
}

function Util-FileHash {
    $f = Read-InputWithBossKey 'File path'
    if (-not $f -or -not (Test-Path $f)) { return }
    foreach ($alg in 'SHA256', 'SHA1', 'MD5') { Write-KeyValue $alg (Get-FileHash -Path $f -Algorithm $alg).Hash -KeyWidth 8 }
    $sig = Get-AuthenticodeSignature -FilePath $f -ErrorAction SilentlyContinue
    if ($sig -and $sig.Status -ne 'UnknownError') { Write-KeyValue 'Signed' ("{0} {1}" -f $sig.Status, $(if ($sig.SignerCertificate) { $sig.SignerCertificate.Subject } else { '' })) -KeyWidth 8 }
    Track-Action "Hashed $f"
}

function Util-DesktopShortcut {
    $lnkPath = Join-Path ([Environment]::GetFolderPath('Desktop')) '99SAK.lnk'
    try {
        $shell = New-Object -ComObject WScript.Shell
        $lnk = $shell.CreateShortcut($lnkPath)
        $lnk.TargetPath = Join-Path $script:RootDir '99SAK.bat'
        $lnk.WorkingDirectory = $script:RootDir
        $lnk.Description = '99SAK - Swiss Army Knife for IT'
        $lnk.IconLocation = "$env:SystemRoot\System32\imageres.dll,109"
        $lnk.Save()
        Write-StatusLine "Shortcut created: $lnkPath" 'OK'
    } catch { Write-StatusLine $_.Exception.Message 'ERROR' }
    Track-Action 'Created desktop shortcut'
}

function Util-OpenReports { Start-Process explorer.exe (Get-OutputFolder); Track-Action 'Opened reports folder' }

# ===========================================================================
# COMMAND INDEX
# Single source of truth: menus, search, direct jump (A7), -List and docs
# are all generated from this table. Grp = section heading in the menu.
# ===========================================================================

$script:CommandIndex = @(
    # A - Networking
    @{ Cat='A'; Num='1';  Grp='Adapters';            Desc='Show network adapters';                   Fn={ Net-ShowAdapters } }
    @{ Cat='A'; Num='2';  Grp='Adapters';            Desc='Enable a network adapter';                Fn={ Net-EnableAdapter } }
    @{ Cat='A'; Num='3';  Grp='Adapters';            Desc='Disable a network adapter';               Fn={ Net-DisableAdapter } }
    @{ Cat='A'; Num='4';  Grp='Adapters';            Desc='Restart a network adapter';               Fn={ Net-RestartAdapter } }
    @{ Cat='A'; Num='5';  Grp='IP and DNS';          Desc='Full IP configuration (ipconfig /all)';   Fn={ Net-ShowIPConfig } }
    @{ Cat='A'; Num='6';  Grp='IP and DNS';          Desc='Release and renew DHCP lease';            Fn={ Net-ReleaseRenew } }
    @{ Cat='A'; Num='7';  Grp='IP and DNS';          Desc='Flush DNS cache';                         Fn={ Net-FlushDNS } }
    @{ Cat='A'; Num='8';  Grp='IP and DNS';          Desc='Show DNS cache entries';                  Fn={ Net-ShowDNSCache } }
    @{ Cat='A'; Num='9';  Grp='IP and DNS';          Desc='Set DNS: Cloudflare 1.1.1.1';             Fn={ Net-SetDNS 'Cloudflare' @('1.1.1.1','1.0.0.1') } }
    @{ Cat='A'; Num='10'; Grp='IP and DNS';          Desc='Set DNS: Google 8.8.8.8';                 Fn={ Net-SetDNS 'Google' @('8.8.8.8','8.8.4.4') } }
    @{ Cat='A'; Num='11'; Grp='IP and DNS';          Desc='Set DNS: Quad9 9.9.9.9 (malware blocking)'; Fn={ Net-SetDNS 'Quad9' @('9.9.9.9','149.112.112.112') } }
    @{ Cat='A'; Num='12'; Grp='IP and DNS';          Desc='Set DNS: OpenDNS';                        Fn={ Net-SetDNS 'OpenDNS' @('208.67.222.222','208.67.220.220') } }
    @{ Cat='A'; Num='13'; Grp='IP and DNS';          Desc='Set custom DNS servers';                  Fn={ Net-SetCustomDNS } }
    @{ Cat='A'; Num='14'; Grp='IP and DNS';          Desc='Reset DNS to automatic (DHCP)';           Fn={ Net-ResetDNSToDHCP } }
    @{ Cat='A'; Num='15'; Grp='IP and DNS';          Desc='DNS latency benchmark';                   Fn={ Net-DNSBenchmark } }
    @{ Cat='A'; Num='16'; Grp='Testing';             Desc='Ping a host';                             Fn={ Net-Ping } }
    @{ Cat='A'; Num='17'; Grp='Testing';             Desc='Ping monitor (loss, jitter, stats)';      Fn={ Net-PingMonitor } }
    @{ Cat='A'; Num='18'; Grp='Testing';             Desc='Traceroute';                              Fn={ Net-Traceroute } }
    @{ Cat='A'; Num='19'; Grp='Testing';             Desc='Test a TCP port';                         Fn={ Net-TestPort } }
    @{ Cat='A'; Num='20'; Grp='Testing';             Desc='Internet speed test';                     Fn={ Net-SpeedTest } }
    @{ Cat='A'; Num='21'; Grp='Testing';             Desc='Public IP address';                       Fn={ Net-PublicIP } }
    @{ Cat='A'; Num='22'; Grp='Testing';             Desc='Path MTU discovery';                      Fn={ Net-MTUDiscover } }
    @{ Cat='A'; Num='23'; Grp='Testing';             Desc='DNS / nslookup query';                    Fn={ Net-DNSLookup } }
    @{ Cat='A'; Num='24'; Grp='Testing';             Desc='LAN device scanner (/24)';                Fn={ Net-LANScan } }
    @{ Cat='A'; Num='25'; Grp='Connections and ports'; Desc='Active TCP connections';                Fn={ Net-ShowConnections } }
    @{ Cat='A'; Num='26'; Grp='Connections and ports'; Desc='Listening ports with process';          Fn={ Net-ShowListeningPorts } }
    @{ Cat='A'; Num='27'; Grp='Connections and ports'; Desc='Scan common ports on a host';           Fn={ Net-ScanCommonPorts } }
    @{ Cat='A'; Num='28'; Grp='Connections and ports'; Desc='Check listening ports vs risky list';   Fn={ Net-CheckBadPorts } }
    @{ Cat='A'; Num='29'; Grp='Stack and routing';   Desc='Reset TCP/IP stack';                      Fn={ Net-ResetTCPIP } }
    @{ Cat='A'; Num='30'; Grp='Stack and routing';   Desc='Reset Winsock catalog';                   Fn={ Net-ResetWinsock } }
    @{ Cat='A'; Num='31'; Grp='Stack and routing';   Desc='Show proxy settings';                     Fn={ Net-ProxyStatus } }
    @{ Cat='A'; Num='32'; Grp='Stack and routing';   Desc='Clear proxy settings';                    Fn={ Net-ResetProxy } }
    @{ Cat='A'; Num='33'; Grp='Stack and routing';   Desc='Set network profile Private/Public';      Fn={ Net-SetNetworkProfile } }
    @{ Cat='A'; Num='34'; Grp='Stack and routing';   Desc='ARP table';                               Fn={ Net-ShowARP } }
    @{ Cat='A'; Num='35'; Grp='Stack and routing';   Desc='Routing table';                           Fn={ Net-ShowRoutes } }
    @{ Cat='A'; Num='36'; Grp='Stack and routing';   Desc='Add a static route';                      Fn={ Net-AddRoute } }
    @{ Cat='A'; Num='37'; Grp='Stack and routing';   Desc='Remove a static route';                   Fn={ Net-RemoveRoute } }
    @{ Cat='A'; Num='38'; Grp='Wi-Fi and export';    Desc='Saved Wi-Fi profiles';                    Fn={ Net-ShowWiFiProfiles } }
    @{ Cat='A'; Num='39'; Grp='Wi-Fi and export';    Desc='Saved Wi-Fi passwords';                   Fn={ Net-ShowWiFiPasswords } }
    @{ Cat='A'; Num='40'; Grp='Wi-Fi and export';    Desc='Wi-Fi signal and interface';              Fn={ Net-WiFiSignal } }
    @{ Cat='A'; Num='41'; Grp='Wi-Fi and export';    Desc='Wi-Fi history report (HTML)';             Fn={ Net-WlanReport } }
    @{ Cat='A'; Num='42'; Grp='Wi-Fi and export';    Desc='Export network info to .txt';             Fn={ Net-ExportNetworkInfo } }
    # B - System
    @{ Cat='B'; Num='1';  Grp='Information';         Desc='System info';                             Fn={ Sys-ShowInfo } }
    @{ Cat='B'; Num='2';  Grp='Information';         Desc='Disk usage (all drives)';                 Fn={ Sys-ShowDiskUsage } }
    @{ Cat='B'; Num='3';  Grp='Information';         Desc='Temp folder sizes';                       Fn={ Sys-ShowTempSizes } }
    @{ Cat='B'; Num='4';  Grp='Information';         Desc='Uptime and memory';                       Fn={ Sys-ShowUptime } }
    @{ Cat='B'; Num='5';  Grp='Information';         Desc='Largest files in a folder';               Fn={ Sys-LargestFiles } }
    @{ Cat='B'; Num='6';  Grp='Cleanup';             Desc='Clean user temp';                         Fn={ Sys-CleanUserTemp } }
    @{ Cat='B'; Num='7';  Grp='Cleanup';             Desc='Clean system temp';                       Fn={ Sys-CleanSystemTemp } }
    @{ Cat='B'; Num='8';  Grp='Cleanup';             Desc='Empty Recycle Bin';                       Fn={ Sys-EmptyRecycleBin } }
    @{ Cat='B'; Num='9';  Grp='Cleanup';             Desc='Clear Windows Update cache';              Fn={ Sys-ClearWUCache } }
    @{ Cat='B'; Num='10'; Grp='Cleanup';             Desc='Clear thumbnail cache';                   Fn={ Sys-ClearThumbnailCache } }
    @{ Cat='B'; Num='11'; Grp='Cleanup';             Desc='Clear all caches';                        Fn={ Sys-ClearAllCaches } }
    @{ Cat='B'; Num='12'; Grp='Cleanup';             Desc='Component store cleanup (WinSxS)';        Fn={ Sys-ComponentCleanup }; Live=$true }
    @{ Cat='B'; Num='13'; Grp='Cleanup';             Desc='Disk Cleanup (cleanmgr)';                 Fn={ Sys-DiskCleanup } }
    @{ Cat='B'; Num='14'; Grp='Repair';              Desc='Check disk (chkdsk)';                     Fn={ Sys-CheckDisk }; Live=$true }
    @{ Cat='B'; Num='15'; Grp='Repair';              Desc='SFC /scannow';                            Fn={ Sys-RunSFC }; Live=$true }
    @{ Cat='B'; Num='16'; Grp='Repair';              Desc='DISM RestoreHealth';                      Fn={ Sys-RunDISM }; Live=$true }
    @{ Cat='B'; Num='17'; Grp='Repair';              Desc='Schedule memory diagnostic';              Fn={ Sys-ScheduleMemDiag } }
    @{ Cat='B'; Num='18'; Grp='Repair';              Desc='Reliability Monitor';                     Fn={ Sys-Reliability } }
    @{ Cat='B'; Num='19'; Grp='Services';            Desc='List running services';                   Fn={ Sys-ListServices } }
    @{ Cat='B'; Num='20'; Grp='Services';            Desc='Start a service';                         Fn={ Sys-StartService } }
    @{ Cat='B'; Num='21'; Grp='Services';            Desc='Stop a service';                          Fn={ Sys-StopService } }
    @{ Cat='B'; Num='22'; Grp='Services';            Desc='Restart a service';                       Fn={ Sys-RestartService } }
    @{ Cat='B'; Num='23'; Grp='Startup, updates, policy'; Desc='Startup apps (registry)';            Fn={ Sys-ListStartupApps } }
    @{ Cat='B'; Num='24'; Grp='Startup, updates, policy'; Desc='Scheduled tasks';                    Fn={ Sys-ListScheduledTasks } }
    @{ Cat='B'; Num='25'; Grp='Startup, updates, policy'; Desc='Windows Update service status';      Fn={ Sys-WUStatus } }
    @{ Cat='B'; Num='26'; Grp='Startup, updates, policy'; Desc='Scan for Windows updates now';       Fn={ Sys-WUScan } }
    @{ Cat='B'; Num='27'; Grp='Startup, updates, policy'; Desc='Group Policy update (gpupdate /force)'; Fn={ Sys-GPUpdate } }
    @{ Cat='B'; Num='28'; Grp='Startup, updates, policy'; Desc='Group Policy result report (HTML)';  Fn={ Sys-GPResult } }
    @{ Cat='B'; Num='29'; Grp='Power and storage';   Desc='Power plan manager';                      Fn={ Sys-PowerPlanManager } }
    @{ Cat='B'; Num='30'; Grp='Power and storage';   Desc='Optimize / defrag a drive';               Fn={ Sys-Defrag } }
    @{ Cat='B'; Num='31'; Grp='Power and storage';   Desc='Battery report (HTML)';                   Fn={ Sys-BatteryReport } }
    @{ Cat='B'; Num='32'; Grp='Power and storage';   Desc='Energy efficiency report (HTML)';         Fn={ Sys-EnergyReport } }
    @{ Cat='B'; Num='33'; Grp='System control';      Desc='Create a restore point';                  Fn={ Sys-CreateRestorePoint } }
    @{ Cat='B'; Num='34'; Grp='System control';      Desc='Export system info to .txt';              Fn={ Sys-ExportInfo } }
    @{ Cat='B'; Num='35'; Grp='System control';      Desc='Reboot into UEFI/BIOS setup';             Fn={ Sys-RebootToFirmware } }
    @{ Cat='B'; Num='36'; Grp='System control';      Desc='Reboot into Advanced Startup (WinRE)';    Fn={ Sys-RebootToRecovery } }
    @{ Cat='B'; Num='37'; Grp='System control';      Desc='Reboot now';                              Fn={ Sys-Reboot } }
    @{ Cat='B'; Num='38'; Grp='System control';      Desc='Shut down now';                           Fn={ Sys-Shutdown } }
    # C - Security
    @{ Cat='C'; Num='1';  Grp='Audit';               Desc='Security audit (scored)';                 Fn={ Sec-SecurityAudit } }
    @{ Cat='C'; Num='2';  Grp='Audit';               Desc='Local administrators';                    Fn={ Sec-LocalAdmins } }
    @{ Cat='C'; Num='3';  Grp='Audit';               Desc='Failed logons (24 h)';                    Fn={ Sec-FailedLogons } }
    @{ Cat='C'; Num='4';  Grp='Audit';               Desc='Programs installed in last 14 days';      Fn={ Sec-RecentInstalls } }
    @{ Cat='C'; Num='5';  Grp='Audit';               Desc='Third-party scheduled tasks';             Fn={ Sec-ThirdPartyTasks } }
    @{ Cat='C'; Num='6';  Grp='Audit';               Desc='Unsigned running processes';              Fn={ Sec-CheckUnsigned } }
    @{ Cat='C'; Num='7';  Grp='Audit';               Desc='Listening ports with process';            Fn={ Sec-ListeningPorts } }
    @{ Cat='C'; Num='8';  Grp='Audit';               Desc='Top processes by CPU';                    Fn={ Sec-TopProcesses } }
    @{ Cat='C'; Num='9';  Grp='Defender';            Desc='Defender status';                         Fn={ Sec-DefenderStatus } }
    @{ Cat='C'; Num='10'; Grp='Defender';            Desc='Defender quick scan';                     Fn={ Sec-DefenderQuickScan } }
    @{ Cat='C'; Num='11'; Grp='Defender';            Desc='Defender full scan';                      Fn={ Sec-DefenderFullScan } }
    @{ Cat='C'; Num='12'; Grp='Defender';            Desc='Update Defender signatures';              Fn={ Sec-UpdateDefender } }
    @{ Cat='C'; Num='13'; Grp='Defender';            Desc='Defender exclusions (persistence check)';  Fn={ Sec-DefenderExclusions } }
    @{ Cat='C'; Num='14'; Grp='Firewall';            Desc='Enable firewall (all profiles)';          Fn={ Sec-EnableFirewall } }
    @{ Cat='C'; Num='15'; Grp='Firewall';            Desc='Disable firewall';                        Fn={ Sec-DisableFirewall } }
    @{ Cat='C'; Num='16'; Grp='Firewall';            Desc='Active firewall rules';                   Fn={ Sec-ShowFirewallRules } }
    @{ Cat='C'; Num='17'; Grp='Firewall';            Desc='Reset firewall to defaults';              Fn={ Sec-ResetFirewall } }
    @{ Cat='C'; Num='18'; Grp='Hosts file';          Desc='Block a host';                            Fn={ Sec-BlockHost } }
    @{ Cat='C'; Num='19'; Grp='Hosts file';          Desc='Unblock a host';                          Fn={ Sec-UnblockHost } }
    @{ Cat='C'; Num='20'; Grp='Hosts file';          Desc='View hosts entries';                      Fn={ Sec-ViewHosts } }
    @{ Cat='C'; Num='21'; Grp='Accounts';            Desc='Local user accounts';                     Fn={ Sec-ShowUsers } }
    @{ Cat='C'; Num='22'; Grp='Accounts';            Desc='Lock workstation';                        Fn={ Sec-LockWorkstation } }
    @{ Cat='C'; Num='23'; Grp='Accounts';            Desc='UAC level';                               Fn={ Sec-UACInfo } }
    @{ Cat='C'; Num='24'; Grp='Accounts';            Desc='Password policy';                         Fn={ Sec-PasswordPolicy } }
    @{ Cat='C'; Num='25'; Grp='Privacy';             Desc='Disable DiagTrack telemetry';             Fn={ Sec-DisableDiagTrack } }
    @{ Cat='C'; Num='26'; Grp='Privacy';             Desc='Clear recent files list';                 Fn={ Sec-ClearRecentFiles } }
    @{ Cat='C'; Num='27'; Grp='Privacy';             Desc='Clear clipboard';                         Fn={ Sec-ClearClipboard } }
    @{ Cat='C'; Num='28'; Grp='Remote access and encryption'; Desc='SMBv1 check / disable';          Fn={ Sec-SMBv1 } }
    @{ Cat='C'; Num='29'; Grp='Remote access and encryption'; Desc='RDP status';                     Fn={ Sec-RDPStatus } }
    @{ Cat='C'; Num='30'; Grp='Remote access and encryption'; Desc='Enable or disable RDP';          Fn={ Sec-ToggleRDP } }
    @{ Cat='C'; Num='31'; Grp='Remote access and encryption'; Desc='Change RDP port';                Fn={ Sec-SetRDPPort } }
    @{ Cat='C'; Num='32'; Grp='Remote access and encryption'; Desc='BitLocker status';               Fn={ Sec-BitLockerStatus } }
    @{ Cat='C'; Num='33'; Grp='Remote access and encryption'; Desc='Windows activation status';      Fn={ Sec-ActivationStatus } }
    # D - Utilities
    @{ Cat='D'; Num='1';  Grp='Quick access';        Desc='Admin consoles quick launcher';           Fn={ Util-QuickLaunch } }
    @{ Cat='D'; Num='2';  Grp='Quick access';        Desc='Open 99SAK reports folder';               Fn={ Util-OpenReports } }
    @{ Cat='D'; Num='3';  Grp='Quick access';        Desc='Create 99SAK desktop shortcut';           Fn={ Util-DesktopShortcut } }
    @{ Cat='D'; Num='4';  Grp='Programs and processes'; Desc='Installed programs';                   Fn={ Util-ListPrograms } }
    @{ Cat='D'; Num='5';  Grp='Programs and processes'; Desc='Top processes (CPU/RAM)';              Fn={ Util-TopProcesses } }
    @{ Cat='D'; Num='6';  Grp='Programs and processes'; Desc='Kill a process by name';               Fn={ Util-KillProcess } }
    @{ Cat='D'; Num='7';  Grp='Programs and processes'; Desc='Restart Windows Explorer';             Fn={ Util-RestartExplorer } }
    @{ Cat='D'; Num='8';  Grp='Users';               Desc='Create a local administrator';            Fn={ Util-CreateAdmin } }
    @{ Cat='D'; Num='9';  Grp='Users';               Desc='Remove a local user';                     Fn={ Util-RemoveUser } }
    @{ Cat='D'; Num='10'; Grp='Users';               Desc='Change a local user password';            Fn={ Util-ChangePassword } }
    @{ Cat='D'; Num='11'; Grp='Tools';               Desc='Generate a strong password';              Fn={ Util-PasswordGen } }
    @{ Cat='D'; Num='12'; Grp='Tools';               Desc='Hash and signature of a file';            Fn={ Util-FileHash } }
    @{ Cat='D'; Num='13'; Grp='Tools';               Desc='Screenshot to reports folder';            Fn={ Util-Screenshot } }
    @{ Cat='D'; Num='14'; Grp='Tools';               Desc='Set time zone';                           Fn={ Util-SetTimezone } }
    @{ Cat='D'; Num='15'; Grp='Tools';               Desc='Recent system event errors';              Fn={ Util-EventLogs } }
    @{ Cat='D'; Num='16'; Grp='Tools';               Desc='Export full system info';                 Fn={ Util-ExportSysInfo } }
    @{ Cat='D'; Num='17'; Grp='Devices and media';   Desc='Disable a PnP device';                    Fn={ Util-DisablePnP } }
    @{ Cat='D'; Num='18'; Grp='Devices and media';   Desc='Eject CD/DVD';                            Fn={ Util-EjectCD } }
    @{ Cat='D'; Num='19'; Grp='Devices and media';   Desc='Mount ISO';                               Fn={ Util-MountISO } }
    @{ Cat='D'; Num='20'; Grp='Devices and media';   Desc='Dismount ISO';                            Fn={ Util-DismountISO } }
    @{ Cat='D'; Num='21'; Grp='Registry';            Desc='Open Registry Editor';                    Fn={ Util-OpenRegistry } }
    @{ Cat='D'; Num='22'; Grp='Registry';            Desc='Back up HKLM to .reg';                    Fn={ Util-BackupRegistry } }
    @{ Cat='D'; Num='23'; Grp='Registry';            Desc='Import a .reg file';                      Fn={ Util-RestoreRegistry } }
    # E - Shares, drives and time
    @{ Cat='E'; Num='1';  Grp='Shares and drives';   Desc='Show SMB shares';                         Fn={ Misc-ShowSMBShares } }
    @{ Cat='E'; Num='2';  Grp='Shares and drives';   Desc='Create an SMB share';                     Fn={ Misc-NewSMBShare } }
    @{ Cat='E'; Num='3';  Grp='Shares and drives';   Desc='Remove an SMB share';                     Fn={ Misc-RemoveSMBShare } }
    @{ Cat='E'; Num='4';  Grp='Shares and drives';   Desc='Map a network drive';                     Fn={ Misc-MapDrive } }
    @{ Cat='E'; Num='5';  Grp='Shares and drives';   Desc='Unmap a network drive';                   Fn={ Misc-UnmapDrive } }
    @{ Cat='E'; Num='6';  Grp='Time, power, backup'; Desc='Sync system time';                        Fn={ Misc-SyncTime } }
    @{ Cat='E'; Num='7';  Grp='Time, power, backup'; Desc='Export ARP cache';                        Fn={ Misc-ExportARP } }
    @{ Cat='E'; Num='8';  Grp='Time, power, backup'; Desc='Hibernate on / off';                      Fn={ Misc-ToggleHibernate } }
    @{ Cat='E'; Num='9';  Grp='Time, power, backup'; Desc='Back up the 99SAK folder to .zip';        Fn={ Misc-BackupAll } }
    # F - Debloat
    @{ Cat='F'; Num='1';  Grp='Preinstalled apps';   Desc='List bloatware with status';              Fn={ Debloat-ListBloatware } }
    @{ Cat='F'; Num='2';  Grp='Preinstalled apps';   Desc='Remove Xbox components';                  Fn={ Debloat-RemoveByCategory 'Xbox' } }
    @{ Cat='F'; Num='3';  Grp='Preinstalled apps';   Desc='Remove games (Candy Crush, etc.)';        Fn={ Debloat-RemoveByCategory 'Games' } }
    @{ Cat='F'; Num='4';  Grp='Preinstalled apps';   Desc='Remove productivity bloat';               Fn={ Debloat-RemoveByCategory 'Productivity' } }
    @{ Cat='F'; Num='5';  Grp='Preinstalled apps';   Desc='Remove Cortana and Tips';                 Fn={ Debloat-RemoveByCategory 'System' } }
    @{ Cat='F'; Num='6';  Grp='Preinstalled apps';   Desc='Remove media apps';                       Fn={ Debloat-RemoveByCategory 'Media' } }
    @{ Cat='F'; Num='7';  Grp='Preinstalled apps';   Desc='Remove OneDrive';                         Fn={ Debloat-RemoveOneDrive } }
    @{ Cat='F'; Num='8';  Grp='Services and startup'; Desc='Telemetry services';                     Fn={ Debloat-TelemetryServices } }
    @{ Cat='F'; Num='9';  Grp='Services and startup'; Desc='Startup app review and export';          Fn={ Debloat-StartupCleaner } }
    @{ Cat='F'; Num='10'; Grp='Performance and tweaks'; Desc='Visual effects: performance mode';     Fn={ Debloat-VisualPerformance } }
    @{ Cat='F'; Num='11'; Grp='Performance and tweaks'; Desc='Visual effects: restore defaults';     Fn={ Debloat-VisualPerformance -Restore } }
    @{ Cat='F'; Num='12'; Grp='Performance and tweaks'; Desc='Disable Bing in Start search';         Fn={ Debloat-DisableBingSearch } }
    @{ Cat='F'; Num='13'; Grp='Performance and tweaks'; Desc='Apply curated registry tweaks';        Fn={ Debloat-ApplyRegistryTweaks } }
    # G - Diagnostics and stats
    @{ Cat='G'; Num='1';  Grp='Live';                Desc='Live performance dashboard';              Fn={ Diag-LiveDashboard } }
    @{ Cat='G'; Num='2';  Grp='Live';                Desc='Online / offline connectivity check';     Fn={ Diag-Connectivity } }
    @{ Cat='G'; Num='3';  Grp='Live';                Desc='Quick health score';                      Fn={ Diag-HealthScore } }
    @{ Cat='G'; Num='4';  Grp='Live';                Desc='Top CPU and memory consumers';            Fn={ Diag-TopConsumers } }
    @{ Cat='G'; Num='5';  Grp='Live';                Desc='Network throughput sample';               Fn={ Diag-NetThroughput } }
    @{ Cat='G'; Num='6';  Grp='Hardware';            Desc='Hardware inventory and serial number';    Fn={ Diag-Hardware } }
    @{ Cat='G'; Num='7';  Grp='Hardware';            Desc='Storage health (SMART, wear, temp)';      Fn={ Diag-StorageHealth } }
    @{ Cat='G'; Num='8';  Grp='Hardware';            Desc='Battery health and wear';                 Fn={ Diag-Battery } }
    @{ Cat='G'; Num='9';  Grp='Hardware';            Desc='Thermal zones';                           Fn={ Diag-Thermal } }
    @{ Cat='G'; Num='10'; Grp='Hardware';            Desc='Devices with problems';                   Fn={ Diag-ProblemDevices } }
    @{ Cat='G'; Num='11'; Grp='History';             Desc='Crash, BSOD and shutdown history';        Fn={ Diag-CrashHistory } }
    @{ Cat='G'; Num='12'; Grp='History';             Desc='Boot performance';                        Fn={ Diag-BootPerformance } }
    @{ Cat='G'; Num='13'; Grp='History';             Desc='Recently installed updates';              Fn={ Diag-RecentUpdates } }
    @{ Cat='G'; Num='14'; Grp='History';             Desc='Pending reboot check';                    Fn={ Diag-PendingReboot } }
    @{ Cat='G'; Num='15'; Grp='Reports';             Desc='Windows license and product key';         Fn={ Diag-License } }
    @{ Cat='G'; Num='16'; Grp='Reports';             Desc='Full HTML system report';                 Fn={ Diag-HtmlReport } }
)

# Flows (K) and software (S) are appended from their catalogs so they show up
# in search, direct jump and -List as well.
function Add-CatalogCommands {
    $n = 1
    foreach ($f in (Get-FlowCatalog)) {
        $id = $f.Id
        $script:CommandIndex += @{ Cat='K'; Num=[string]$n; Grp='Fix flows'; Desc=("Fix flow: {0}" -f $f.Name); Fn=[scriptblock]::Create("Invoke-FlowFromIndex '$id'") }
        $n++
    }
    $n = 1
    foreach ($it in (Get-DownloadCatalog)) {
        $id = $it.id
        $script:CommandIndex += @{ Cat='S'; Num=[string]$n; Grp=$it.category; Desc=("Download {0}" -f $it.name); Fn=[scriptblock]::Create("Invoke-DownloadFromIndex '$id'"); Live=$true }
        $n++
    }
}

function Invoke-FlowFromIndex {
    param([string]$Id)
    $flow = Get-Flow -Id $Id
    Show-FlowDetails -Flow $flow
    Write-Host ''
    if (Read-YesNo 'Run this flow in a new window?' $true) {
        $r = Start-FixFlow -Id $Id -LogDir (Join-Path $script:RootDir 'Logs')
        Write-StatusLine "Flow started in a new window ($r)" 'OK'
        Track-Action "Fix flow: $Id"
    }
}

function Invoke-DownloadFromIndex {
    param([string]$Id)
    $it = Get-DownloadCatalog | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if ($it) { Start-DownloadBatch -Items @($it) }
}

# ===========================================================================
# CATEGORIES
# ===========================================================================

$script:Categories = [ordered]@{
    'A' = @{ Name = 'Networking';             Hint = 'adapters, DNS, ports, speed, Wi-Fi' }
    'B' = @{ Name = 'System Maintenance';     Hint = 'cleanup, repair, services, power' }
    'C' = @{ Name = 'Security and Privacy';   Hint = 'audit, Defender, firewall, RDP' }
    'D' = @{ Name = 'Utilities';              Hint = 'consoles, users, tools, registry' }
    'E' = @{ Name = 'Shares, Drives, Time';   Hint = 'SMB, mapped drives, time sync' }
    'F' = @{ Name = 'Debloat and Tweaks';     Hint = 'bloatware, telemetry, startup' }
    'G' = @{ Name = 'Diagnostics and Stats';  Hint = 'live stats, hardware, health score' }
    'K' = @{ Name = 'Fix Flows';              Hint = 'one-click repair batches'; Menu = 'Flows' }
    'S' = @{ Name = 'Software Downloads';     Hint = 'official installers, no browser'; Menu = 'Downloads' }
    'W' = @{ Name = 'Safety Workflows';       Hint = 'guided repair with reports'; Menu = 'Workflows' }
}

function Get-CategoryCount {
    param([string]$Cat)
    return @($script:CommandIndex | Where-Object { $_.Cat -eq $Cat }).Count
}

# ===========================================================================
# EXECUTION
# ===========================================================================

$script:LastCommand = $null

function Invoke-IndexedCommand {
    param([Parameter(Mandatory)]$Entry)
    $script:LastCommand = $Entry
    Show-MiniHeader -Breadcrumbs @('Main', $script:Categories[$Entry.Cat].Name, ("{0}{1}  {2}" -f $Entry.Cat, $Entry.Num, $Entry.Desc))
    Write-Host ''
    Invoke-CapturedCommand -Entry $Entry
    $script:ConsecutiveInvalidCount = 0
    $script:TaskCount++
    if (($script:TaskCount % 3) -eq 0) { Show-RandomQuote }
    Test-Achievements -Actions $script:ActionCount -Category $Entry.Cat
    Reset-HeaderStats
}

# ---------------------------------------------------------------------------
# Output capture: while a command runs, a thin Write-Host proxy records every
# line it prints and pipeline output (tables, native tools such as ipconfig)
# is rendered to text, so the exact on-screen result can be saved to a file.
# ---------------------------------------------------------------------------

$global:SAKCapture = $null
$script:LastOutput = $null

function global:Write-Host {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true, ValueFromRemainingArguments = $true)][object]$Object,
        [switch]$NoNewline,
        [object]$Separator = ' ',
        [ConsoleColor]$ForegroundColor,
        [ConsoleColor]$BackgroundColor
    )
    process {
        if ($Object -is [System.Collections.IList] -and $Object.Count -eq 1) { $Object = $Object[0]; $PSBoundParameters['Object'] = $Object }
        $cap = $global:SAKCapture
        if ($null -ne $cap -and $cap.Length -lt 4MB) {
            $text = if ($null -eq $Object) { '' } elseif ($Object -is [System.Collections.IEnumerable] -and $Object -isnot [string]) { ($Object | ForEach-Object { "$_" }) -join "$Separator" } else { "$Object" }
            [void]$cap.Append($text)
            if (-not $NoNewline) { [void]$cap.AppendLine() }
        }
        Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters
    }
}

function Invoke-CapturedCommand {
    param([Parameter(Mandatory)]$Entry)
    $global:SAKCapture = New-Object System.Text.StringBuilder
    $started = Get-Date
    $width = [Math]::Max(80, (Get-ConsoleWidth))
    try {
        if ($Entry.Live) {
            # Long-running native tools (SFC, DISM, chkdsk, downloads) keep their live
            # progress and prompts on screen; only 99SAK's own lines are recorded.
            & $Entry.Fn
        } else {
            & $Entry.Fn 2>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ } } |
                Out-String -Stream -Width $width |
                ForEach-Object { Write-Host $_ }
        }
    } catch {
        Write-StatusLine ("Command failed: {0}" -f ($_.Exception.Message -replace '\r?\n', ' ')) 'ERROR'
        Track-Error ("{0}{1} {2}: {3}" -f $Entry.Cat, $Entry.Num, $Entry.Desc, $_.Exception.Message)
    } finally {
        $script:LastOutput = [PSCustomObject]@{ Entry = $Entry; Text = $global:SAKCapture.ToString(); Started = $started }
        $global:SAKCapture = $null
    }
}

function Save-CommandOutput {
    <#
        Writes the captured output of the last command to the reports folder
        (or -Destination) with a header. Returns the saved path, or $null.
    #>
    param([string]$Destination)
    $o = $script:LastOutput
    if (-not $o) { Write-StatusLine 'No command output to save yet.' 'WARN'; return $null }
    $e = $o.Entry
    if (-not $Destination) {
        $slug = ($e.Desc -replace '[^A-Za-z0-9]+', '_').Trim('_')
        if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40) }
        $Destination = Join-Path (Get-OutputFolder) ('{0}{1}_{2}_{3}.txt' -f $e.Cat, $e.Num, $slug, $o.Started.ToString('yyyyMMdd_HHmmss'))
    }
    # Progress redraws use carriage returns; keep only the final state of each line
    $body = ($o.Text -split "\r?\n") | ForEach-Object { ($_ -split "`r")[-1].TrimEnd() }
    $header = @(
        '99SAK command output'
        ('Command:  {0}{1}  {2}' -f $e.Cat, $e.Num, $e.Desc)
        ('Category: {0}' -f $script:Categories[$e.Cat].Name)
        ('Run at:   {0}' -f $o.Started.ToString('yyyy-MM-dd HH:mm:ss'))
        ('Host:     {0}   User: {1}   99SAK v{2}' -f $env:COMPUTERNAME, $env:USERNAME, $script:Version)
        $(if ($e.Live) { 'Note:     live tool output (progress bars) is shown on screen only; 99SAK status lines are below.' })
        ('-' * 78)
    ) | Where-Object { $_ }
    ($header + $body) | Out-File -FilePath $Destination -Encoding UTF8 -Force
    Log-Event ("Saved output of {0}{1} to {2}" -f $e.Cat, $e.Num, $Destination) 'ACTION'
    return $Destination
}

function Find-CommandByCode {
    # Accepts "A7", "a 7", "A-7", "a.7"
    param([string]$Code)
    if ($Code -match '^\s*([A-Za-z])\s*[-. ]?\s*(\d{1,3})\s*$') {
        $c = $Matches[1].ToUpper(); $n = [string][int]$Matches[2]
        return ($script:CommandIndex | Where-Object { $_.Cat -eq $c -and $_.Num -eq $n } | Select-Object -First 1)
    }
    return $null
}

function Find-Commands {
    param([string]$Text)
    $words = $Text.ToLower() -split '\s+' | Where-Object { $_ }
    return @($script:CommandIndex | Where-Object {
        $hay = ('{0} {1} {2}' -f $_.Desc, $_.Grp, $script:Categories[$_.Cat].Name).ToLower()
        $ok = $true
        foreach ($w in $words) { if ($hay -notlike "*$w*") { $ok = $false; break } }
        $ok
    })
}

function Handle-InvalidChoice {
    $script:ConsecutiveInvalidCount++
    if ($script:ConsecutiveInvalidCount -ge 3) {
        $script:ConsecutiveInvalidCount = 0
        Show-FakeProgressBar
    } elseif ($script:ConsecutiveInvalidCount -eq 2) {
        Show-InvalidChoiceMessage
    } else {
        Write-Host '  Not a menu option. Type ? for help or / to search.' -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 900
    }
}

function Wait-AfterCommand {
    <# Returns 'R' to repeat, 'B' to go back, '' to stay. 'S' saves the output and asks again. #>
    while ($true) {
        Write-Host ''
        Write-KeyHints @('Enter continue', 'S save output to file', 'R run again', 'B back to main')
        $a = (Read-InputWithBossKey '').ToUpper()
        if ($a -ne 'S') { return $a }
        $f = Save-CommandOutput
        if ($f) {
            Write-StatusLine "Output saved: $f" 'OK'
            if (Read-YesNo 'Open it now?' $false) { Start-Process notepad.exe -ArgumentList "`"$f`"" }
        }
    }
}

# ===========================================================================
# SEARCH AND HELP
# ===========================================================================

function Show-SearchMode {
    param([string]$Query)
    if (-not $Query) {
        Show-MiniHeader -Breadcrumbs @('Main', 'Search')
        Write-Host '  Search every command, flow and download. Example: dns, wifi, defender, chrome' -ForegroundColor DarkGray
        $Query = Read-InputWithBossKey 'Search'
        if (-not $Query) { return }
    }
    $hits = Find-Commands -Text $Query
    Show-MiniHeader -Breadcrumbs @('Main', 'Search', $Query)
    if ($hits.Count -eq 0) {
        Write-Host ("  No results for '{0}'." -f $Query) -ForegroundColor Yellow
        Pause-ForUser
        return
    }
    Write-Host ("  {0} result(s) for '{1}'" -f $hits.Count, $Query) -ForegroundColor DarkGray
    Write-Host ''
    $i = 1
    foreach ($m in $hits | Select-Object -First 40) {
        Write-Option -Key ([string]$i) -Description ('{0,-5} {1}' -f ($m.Cat + $m.Num), $m.Desc) -Badge ('  ' + $script:Categories[$m.Cat].Name)
        $i++
    }
    Write-KeyHints @('# run', 'Enter cancel')
    $sel = Read-InputWithBossKey 'Run'
    if ($sel -match '^\d+$') {
        $idx = [int]$sel - 1
        if ($idx -ge 0 -and $idx -lt $hits.Count) {
            Invoke-IndexedCommand -Entry $hits[$idx]
            $null = Wait-AfterCommand
        }
    }
}

function Show-Help {
    Show-MiniHeader -Breadcrumbs @('Main', 'Help')
    Write-SectionLabel 'Navigation'
    $rows = @(
        @('A..G, K, S, W', 'Open a category'),
        @('A7  or  a 7', 'Run command 7 of category A directly, from any menu'),
        @('/  or  /dns', 'Search all commands, flows and downloads'),
        @('any word', 'Typing a word that is not a menu key searches for it'),
        @('R', 'Repeat the last command'),
        @('S (after a command)', 'Save that command''s full output to a .txt file'),
        @('H', 'Command history for this session'),
        @('L', 'Logs and reports'),
        @('?  or  F1', 'This help'),
        @('B  or  Esc', 'Back'),
        @('Q', 'Quit with session summary'),
        @('Ctrl+B', 'Boss Key: exit immediately from anywhere')
    )
    foreach ($r in $rows) { Write-KeyValue $r[0] $r[1] -KeyWidth 18 }
    Write-SectionLabel 'Command line'
    $cli = @(
        @('99SAK.bat', 'Interactive menu (asks for admin rights)'),
        @('99SAK.bat flow dns', 'Run a fix flow in its own window'),
        @('99SAK.bat run A7,G3', 'Run commands by code, then exit'),
        @('99SAK.bat run G6 -Save', 'Same, and save each output to a .txt file'),
        @('99SAK.bat report', 'Write the HTML system report and exit'),
        @('99SAK.bat download brave', 'Download one program by id'),
        @('99SAK.bat list', 'Print every command code'),
        @('99SAK.bat selftest', 'Non-destructive self test (CI)')
    )
    foreach ($r in $cli) { Write-KeyValue $r[0] $r[1] -KeyWidth 28 }
    Write-SectionLabel 'Safety'
    Write-Host '  Anything that changes the system asks you to type YES. Risky changes create a' -ForegroundColor Gray
    Write-Host '  System Restore point first. Every action is logged to Logs\yyyy-MM-dd.log.' -ForegroundColor Gray
    Pause-ForUser
}

# ===========================================================================
# MENUS
# ===========================================================================

function Show-CategoryMenu {
    param([string]$Cat)
    $catInfo = $script:Categories[$Cat]
    switch ($catInfo.Menu) {
        'Flows'     { Show-FlowMenu -LogDir (Join-Path $script:RootDir 'Logs'); return }
        'Downloads' { Show-DownloadMenu; return }
        'Workflows' { Show-WorkflowMenu; return }
    }
    Test-Achievements -Actions -1 -Category $Cat
    $cmds = @($script:CommandIndex | Where-Object { $_.Cat -eq $Cat })

    while ($true) {
        Show-MiniHeader -Breadcrumbs @('Main', $catInfo.Name)
        foreach ($g in ($cmds | Group-Object { $_.Grp } | Sort-Object { [int]($_.Group[0].Num) })) {
            Write-SectionLabel $g.Name
            $cells = @($g.Group | ForEach-Object { @{ Key = $_.Num; Desc = $_.Desc; Badge = '' } })
            Write-OptionColumns -Items $cells -ColWidth 54
        }
        Write-Host ''
        Write-KeyHints @('# run', 'A7 jump', '/ search', 'R repeat', '? help', 'B back')
        $choice = Read-InputWithBossKey $catInfo.Name
        $u = $choice.ToUpper()

        if ($u -eq 'B' -or $choice -eq '') { return }
        if ($u -eq '?') { Show-Help; continue }
        if ($u -eq 'Q') { return }
        if ($u.StartsWith('/')) { Show-SearchMode -Query $choice.Substring(1).Trim(); continue }
        if ($u -eq 'R' -and $script:LastCommand) { $entry = $script:LastCommand }
        elseif ($u -match '^\d+$') { $entry = $cmds | Where-Object { $_.Num -eq [string][int]$u } | Select-Object -First 1 }
        else { $entry = Find-CommandByCode $u }

        if (-not $entry) {
            if (-not (Invoke-EasterEgg $choice)) { Handle-InvalidChoice } else { Pause-ForUser }
            continue
        }
        do {
            Invoke-IndexedCommand -Entry $entry
            $next = Wait-AfterCommand
        } while ($next -eq 'R')
        if ($next -eq 'B') { return }
    }
}

function Show-MainMenu {
    while ($true) {
        Show-Header
        $items = @()
        foreach ($k in $script:Categories.Keys) {
            $count = Get-CategoryCount $k
            $badge = if ($k -eq 'W') { '[guided]' } else { '[{0,2}]' -f $count }
            $items += @{ Key = $k; Desc = ('{0,-22} {1}' -f $script:Categories[$k].Name, $script:Categories[$k].Hint); Badge = $badge }
        }
        foreach ($it in $items) { Write-Option -Key $it.Key -Description $it.Desc -Badge $it.Badge }
        Write-Host ''
        $util = @(
            @{ Key = 'L'; Desc = 'Logs and reports'; Badge = '' },
            @{ Key = 'H'; Desc = 'Command history'; Badge = '' },
            @{ Key = '/'; Desc = 'Search'; Badge = '' },
            @{ Key = '?'; Desc = 'Help and shortcuts'; Badge = '' },
            @{ Key = 'R'; Desc = $(if ($script:LastCommand) { 'Repeat: ' + $script:LastCommand.Desc } else { 'Repeat last command' }); Badge = '' },
            @{ Key = 'Q'; Desc = 'Quit'; Badge = ''; KeyColor = [ConsoleColor]::Red }
        )
        Write-OptionColumns -Items $util -ColWidth 54
        Write-Host ''
        Write-Divider
        Write-Host '  Salah Eddine Medkour  |  salaheddinemedkour.me  |  github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife' -ForegroundColor DarkGray
        Write-Host ('  {0} commands  |  session {1}  |  Ctrl+B boss key' -f $script:CommandIndex.Count, $script:SessionID) -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-InputWithBossKey 'Choice'
        $u = $choice.ToUpper()

        if ($script:Categories.Contains($u)) { Show-CategoryMenu -Cat $u; continue }
        switch ($u) {
            'L' { Show-LogViewer; continue }
            'H' { Show-CommandHistory; continue }
            '?' { Show-Help; continue }
            'Q' {
                Write-SessionSummary -Start $script:SessionStart -Actions $script:ActionCount -Errors $script:ErrorCount -SessionID $script:SessionID
                $ach = Get-AchievementList
                if ($ach.Count -gt 0) { Write-Host ('  Achievements: {0}' -f ($ach -join ', ')) -ForegroundColor Magenta; Write-Host '' }
                return
            }
            'R' {
                if ($script:LastCommand) {
                    do { Invoke-IndexedCommand -Entry $script:LastCommand; $next = Wait-AfterCommand } while ($next -eq 'R')
                }
                continue
            }
            '' { continue }
        }
        if ($u.StartsWith('/')) { Show-SearchMode -Query $choice.Substring(1).Trim(); continue }
        $entry = Find-CommandByCode $u
        if ($entry) {
            do { Invoke-IndexedCommand -Entry $entry; $next = Wait-AfterCommand } while ($next -eq 'R')
            continue
        }
        if (Invoke-EasterEgg $choice) { Pause-ForUser; continue }
        if ($choice.Length -ge 3) { Show-SearchMode -Query $choice; continue }
        Handle-InvalidChoice
    }
}

# ===========================================================================
# SELF-TEST (non-destructive, no elevation, safe for CI)
# ===========================================================================

function Invoke-SelfTest {
    Write-Host ''
    Write-Host (' 99SAK v{0}  self-test' -f $script:Version) -ForegroundColor Cyan
    Write-Divider
    $fail = 0

    foreach ($fn in 'Save-CommandOutput', 'Invoke-CapturedCommand', 'Write-Divider', 'Log-Event', 'Is-Admin', 'Get-OutputFolder', 'Get-ConnectivityStatus', 'New-HtmlSystemReport', 'Start-FixFlow', 'Invoke-SoftwareDownload', 'Invoke-EasterEgg', 'Invoke-HealthCheckWorkflow') {
        if (Get-Command $fn -ErrorAction SilentlyContinue) { Write-StatusLine "Module function: $fn" 'OK' }
        else { Write-StatusLine "Module function MISSING: $fn" 'ERROR'; $fail++ }
    }

    foreach ($f in 'bad_ports.json', 'debloat_list.json', 'downloads.json') {
        $p = Join-Path $script:RootDir "data\$f"
        try { $null = Get-Content $p -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop; Write-StatusLine "Data file: $f" 'OK' }
        catch { Write-StatusLine "Data file invalid or missing: $f" 'ERROR'; $fail++ }
    }

    # Every index entry: unique code and its first command resolves
    $codes = @{}
    $missing = 0
    foreach ($e in $script:CommandIndex) {
        $code = $e.Cat + $e.Num
        if ($codes.ContainsKey($code)) { Write-StatusLine "Duplicate command code $code" 'ERROR'; $fail++ }
        $codes[$code] = $true
        $first = $e.Fn.Ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true) | Select-Object -First 1
        $name = if ($first) { $first.GetCommandName() } else { $null }
        if (-not $name -or -not (Get-Command $name -ErrorAction SilentlyContinue)) {
            Write-StatusLine ("{0}: handler '{1}' not found" -f $code, $name) 'ERROR'; $missing++
        }
    }
    if ($missing -eq 0) { Write-StatusLine ("Command index: {0} commands, all handlers resolve" -f $script:CommandIndex.Count) 'OK' } else { $fail++ }

    # Flows compile to valid PowerShell
    $flowBad = 0
    foreach ($f in (Get-FlowCatalog)) {
        $r = New-FlowRunner -Flow $f -LogDir ([IO.Path]::GetTempPath()) -OutDir ([IO.Path]::GetTempPath())
        $tok = $null; $err = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($r, [ref]$tok, [ref]$err)
        if ($err.Count) { Write-StatusLine ("Flow {0} runner has parse errors" -f $f.Id) 'ERROR'; $flowBad++ }
        Remove-Item $r -Force -ErrorAction SilentlyContinue
    }
    if ($flowBad -eq 0) { Write-StatusLine ("Fix flows: {0} runners generated and parsed" -f @(Get-FlowCatalog).Count) 'OK' } else { $fail++ }

    # Download catalog sanity
    $dlBad = 0
    $ids = @{}
    foreach ($it in (Get-DownloadCatalog)) {
        if (-not $it.id -or $ids.ContainsKey($it.id)) { $dlBad++ }
        $ids[$it.id] = $true
        foreach ($s in $it.sources) {
            $okSrc = switch ($s.type) {
                'direct' { $s.url -like 'https://*' -and $s.file }
                'github' { $s.repo -match '^[\w.-]+/[\w.-]+$' -and $s.asset }
                'scrape' { $s.page -like 'https://*' -and $s.pattern }
                default  { $false }
            }
            if (-not $okSrc) { Write-StatusLine ("Download {0}: invalid {1} source" -f $it.id, $s.type) 'ERROR'; $dlBad++ }
        }
    }
    if ($dlBad -eq 0) { Write-StatusLine ("Download catalog: {0} programs, all sources HTTPS and well-formed" -f $ids.Count) 'OK' } else { $fail++ }

    try { Log-Event 'Self-test log write' 'DEBUG'; Write-StatusLine 'Log engine write' 'OK' } catch { Write-StatusLine 'Log engine failed' 'ERROR'; $fail++ }
    if (Invoke-EasterEgg 'xyzzy') { Write-StatusLine 'Easter egg dispatcher' 'OK' } else { Write-StatusLine 'Easter egg dispatcher' 'ERROR'; $fail++ }

    Write-Divider
    if ($fail -eq 0) { Write-Host '  PASS - all checks passed.' -ForegroundColor Green; return 0 }
    Write-Host ("  FAIL - {0} check group(s) failed." -f $fail) -ForegroundColor Red
    return 1
}

# ===========================================================================
# COMMAND LINE
# ===========================================================================

function Invoke-Cli {
    param([string]$Verb, [string]$Target)
    switch ($Verb.ToLower()) {
        'list' {
            foreach ($k in $script:Categories.Keys) {
                Write-Host ''
                Write-Host ("{0}  {1}" -f $k, $script:Categories[$k].Name) -ForegroundColor Cyan
                $script:CommandIndex | Where-Object { $_.Cat -eq $k } | ForEach-Object { Write-Host ("  {0,-5} {1}" -f ($_.Cat + $_.Num), $_.Desc) }
            }
            return 0
        }
        'flow' {
            if (-not $Target) { Get-FlowCatalog | ForEach-Object { Write-Host ("  {0,-10} {1}" -f $_.Id, $_.Name) }; return 0 }
            $r = Start-FixFlow -Id $Target -SameWindow:$SameWindow -LogDir (Join-Path $script:RootDir 'Logs')
            Write-Host ("  Flow '{0}' launched ({1})" -f $Target, $r) -ForegroundColor Green
            return 0
        }
        'run' {
            $rc = 0
            foreach ($code in ($Target -split '[,; ]+' | Where-Object { $_ })) {
                $e = Find-CommandByCode $code
                if (-not $e) { Write-Host "  Unknown command code: $code" -ForegroundColor Red; $rc = 2; continue }
                Write-Host ("== {0}{1}  {2}" -f $e.Cat, $e.Num, $e.Desc) -ForegroundColor Cyan
                $before = $script:ErrorCount
                Invoke-CapturedCommand -Entry $e
                if ($script:ErrorCount -gt $before) { $rc = 1 }
                if ($Save) {
                    $f = Save-CommandOutput
                    if ($f) { Write-Host "  Output saved: $f" -ForegroundColor Green }
                }
            }
            return $rc
        }
        'report' {
            $out = New-HtmlSystemReport
            Write-Host "  Report: $out" -ForegroundColor Green
            return 0
        }
        'download' {
            $it = Get-DownloadCatalog | Where-Object { $_.id -eq $Target } | Select-Object -First 1
            if (-not $it) { Get-DownloadCatalog | ForEach-Object { Write-Host ("  {0,-14} {1}" -f $_.id, $_.name) }; return 2 }
            $r = Invoke-SoftwareDownload -Item $it
            if ($r) { return 0 } else { return 1 }
        }
        'status' {
            $n = Get-ConnectivityStatus -Force
            Write-Host ("  {0}  {1}" -f $n.State, $(if ($n.LatencyMs -ge 0) { "$($n.LatencyMs) ms" } else { $n.Reason }))
            if ($n.State -eq 'Online') { return 0 } else { return 1 }
        }
        default {
            Write-Host "  Unknown command '$Verb'. Use: list, flow <id>, run <codes>, report, download <id>, status, selftest" -ForegroundColor Yellow
            return 2
        }
    }
}

# ===========================================================================
# ENTRY POINT
# ===========================================================================

Add-CatalogCommands

if ($SelfTest -or $Verb -eq 'selftest') {
    exit (Invoke-SelfTest)
}

if ($Verb -in @('list', 'status', 'help', '-h', '--help', '/?')) {
    if ($Verb -in @('list', 'status')) { exit (Invoke-Cli -Verb $Verb) }
    Write-Host 'Usage: 99SAK.bat [list | flow <id> | run <A7,G3> [-Save] | report | download <id> | status | selftest]'
    exit 0
}

$argString = @($Verb, $Target) -join ' '
if ($SameWindow) { $argString += ' -SameWindow' }
if ($Save) { $argString += ' -Save' }
Ensure-Admin -ScriptPath $PSCommandPath -ArgumentString $argString.Trim()

if ($Verb) {
    $code = Invoke-Cli -Verb $Verb -Target $Target
    exit $code
}

Show-MainMenu
