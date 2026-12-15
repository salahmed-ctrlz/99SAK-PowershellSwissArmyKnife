<#
.SYNOPSIS
    Flows.psm1 - One-click fix flows for common IT problems (99SAK v3).

    A flow is an ordered batch of related repair commands. Each flow is
    compiled into a standalone runner script and launched in its own
    elevated PowerShell window, so the main menu stays usable and the
    technician can watch every step, its result and the final summary.

    Steps are real scriptblocks (parse-checked with the module) and are
    serialized into the runner with .ToString().
#>

# ---------------------------------------------------------------------------
# Flow catalog
# ---------------------------------------------------------------------------

$script:FlowCatalog = @(
    [ordered]@{
        Id = 'network'; Name = 'Network connectivity repair'; Risk = 'Moderate'; Reboot = $true; Online = $false
        Desc = 'No internet, limited connectivity, APIPA address, broken stack after VPN/malware removal.'
        Steps = @(
            @{ L = 'Snapshot current network config'; S = { ipconfig /all | Out-File (Join-Path $FlowOut 'network_before.txt') -Encoding UTF8; "Saved to $FlowOut" } }
            @{ L = 'Release DHCP lease';             S = { ipconfig /release | Out-Null } }
            @{ L = 'Flush DNS resolver cache';       S = { ipconfig /flushdns } }
            @{ L = 'Clear ARP cache';                S = { netsh interface ip delete arpcache } }
            @{ L = 'Reset WinHTTP proxy';            S = { netsh winhttp reset proxy } }
            @{ L = 'Reset Winsock catalog';          S = { netsh winsock reset } }
            @{ L = 'Reset TCP/IP stack (IPv4/IPv6)'; S = { netsh int ipv4 reset | Out-Null; netsh int ipv6 reset | Out-Null; 'TCP/IP reset done' } }
            @{ L = 'Restart physical adapters';      S = { Get-NetAdapter -Physical | Where-Object Status -ne 'Disabled' | Restart-NetAdapter -Confirm:$false; Start-Sleep -Seconds 6; 'Adapters restarted' } }
            @{ L = 'Renew DHCP lease';               S = { ipconfig /renew | Select-String 'IPv4|Gateway' } }
            @{ L = 'Register DNS';                   S = { ipconfig /registerdns | Out-Null; 'Registration requested' } }
            @{ L = 'Test connectivity';              S = { Test-FlowInternet } }
        )
    }
    [ordered]@{
        Id = 'dns'; Name = 'DNS resolution repair'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Sites do not load but ping by IP works, wrong or stale records, NETBIOS name issues.'
        Steps = @(
            @{ L = 'Show configured DNS servers';    S = { Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object ServerAddresses | ForEach-Object { '{0}: {1}' -f $_.InterfaceAlias, ($_.ServerAddresses -join ', ') } } }
            @{ L = 'Flush DNS resolver cache';       S = { ipconfig /flushdns } }
            @{ L = 'Purge and reload NetBIOS cache'; S = { nbtstat -R | Out-Null; nbtstat -RR | Out-Null; 'NetBIOS cache reloaded' } }
            @{ L = 'Clear ARP cache';                S = { netsh interface ip delete arpcache } }
            @{ L = 'Register DNS';                   S = { ipconfig /registerdns | Out-Null; 'Registration requested' } }
            @{ L = 'Compare current DNS with public resolvers'; S = {
                foreach ($srv in @($null, '1.1.1.1', '8.8.8.8')) {
                    $label = if ($srv) { $srv } else { 'system DNS' }
                    try {
                        $sw = [Diagnostics.Stopwatch]::StartNew()
                        if ($srv) { $null = Resolve-DnsName www.microsoft.com -Server $srv -DnsOnly -ErrorAction Stop }
                        else { $null = Resolve-DnsName www.microsoft.com -DnsOnly -ErrorAction Stop }
                        '{0,-12} OK  {1} ms' -f $label, $sw.ElapsedMilliseconds
                    } catch { '{0,-12} FAILED' -f $label }
                }
            } }
            @{ L = 'Check hosts file for overrides'; S = {
                $h = Get-Content "$env:SystemRoot\System32\drivers\etc\hosts" | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() }
                if ($h) { 'Active hosts entries (review these):'; $h } else { 'Hosts file has no active entries' }
            } }
        )
    }
    [ordered]@{
        Id = 'slow'; Name = 'Slow PC tune-up'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Sluggish machine, low disk space, bloated caches. Cleans safely, never touches user files.'
        Steps = @(
            @{ L = 'Top resource consumers'; S = { Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 5 | ForEach-Object { '{0,-28} {1,8:N0} MB RAM' -f $_.ProcessName, ($_.WorkingSet64 / 1MB) } } }
            @{ L = 'Startup entries count'; S = { $n = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue).Count; "$n startup entries (review in Debloat > Startup cleaner)" } }
            @{ L = 'Clean user temp'; S = { $b = Get-FolderSize $env:TEMP; Get-ChildItem $env:TEMP -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue; 'Freed about {0:N0} MB' -f (($b - (Get-FolderSize $env:TEMP)) / 1MB) } }
            @{ L = 'Clean Windows temp'; S = { $p = "$env:SystemRoot\Temp"; $b = Get-FolderSize $p; Get-ChildItem $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue; 'Freed about {0:N0} MB' -f (($b - (Get-FolderSize $p)) / 1MB) } }
            @{ L = 'Clean thumbnail cache'; S = { Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue; 'Done (locked files are skipped)' } }
            @{ L = 'Clean Windows Update download cache'; S = { Stop-Service wuauserv -Force -ErrorAction SilentlyContinue; Remove-Item "$env:SystemRoot\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue; Start-Service wuauserv -ErrorAction SilentlyContinue; 'Done' } }
            @{ L = 'Clean Delivery Optimization cache'; S = { try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; 'Done' } catch { 'Not available on this build' } } }
            @{ L = 'Component store cleanup (DISM)'; S = { DISM /Online /Cleanup-Image /StartComponentCleanup /NoRestart | Select-Object -Last 2 } }
            @{ L = 'Optimize system drive (TRIM or defrag)'; S = { Optimize-Volume -DriveLetter $env:SystemDrive.TrimEnd(':') -Verbose 4>&1 | Select-Object -Last 3 | ForEach-Object { "$_" } } }
            @{ L = 'Leave Power Saver plan if active'; S = { $a = powercfg /getactivescheme; if ($a -match 'a1841308-3541-4fab-bc81-f71556f20b4a') { powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; 'Switched to Balanced' } else { "Active: $a" } } }
            @{ L = 'Free space on system drive'; S = { $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"; '{0:N1} GB free of {1:N1} GB' -f ($d.FreeSpace / 1GB), ($d.Size / 1GB) } }
        )
    }
    [ordered]@{
        Id = 'directx'; Name = 'DirectX and gaming repair'; Risk = 'Low'; Reboot = $true; Online = $true
        Desc = 'Games crash on launch, missing d3dx9/xinput/MSVCP DLLs, shader stutter, outdated GPU driver.'
        Steps = @(
            @{ L = 'Save DxDiag report'; S = { $f = Join-Path $FlowOut 'dxdiag.txt'; Start-Process dxdiag.exe -ArgumentList "/t `"$f`"" -Wait; if (Test-Path $f) { "Saved $f"; Select-String -Path $f -Pattern 'DirectX Version|Card name|Driver Version|Driver Date' | Select-Object -First 6 | ForEach-Object { $_.Line.Trim() } } } }
            @{ L = 'Check GPU driver age'; S = { Get-CimInstance Win32_VideoController | ForEach-Object { $age = if ($_.DriverDate) { ((Get-Date) - $_.DriverDate).Days } else { -1 }; '{0}: driver {1}, {2} days old{3}' -f $_.Name, $_.DriverVersion, $age, $(if ($age -gt 365) { '  -> UPDATE RECOMMENDED from the GPU vendor' } else { '' }) } } }
            @{ L = 'Clear DirectX and GPU shader caches'; S = {
                $paths = @("$env:LOCALAPPDATA\D3DSCache", "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache", "$env:LOCALAPPDATA\AMD\DxCache", "$env:LOCALAPPDATA\AMD\DxcCache", "$env:LOCALAPPDATA\Intel\ShaderCache")
                foreach ($p in $paths) { if (Test-Path $p) { Get-ChildItem $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue; "Cleared $p" } }
            } }
            @{ L = 'Install DirectX End-User Runtime (legacy d3dx/xinput DLLs)'; S = {
                $f = Save-Url 'https://download.microsoft.com/download/1/7/1/1718CCC4-6315-4D8E-9543-8E28A4E18C4C/dxwebsetup.exe' 'dxwebsetup.exe'
                Assert-MicrosoftSigned $f
                $p = Start-Process $f -ArgumentList '/Q' -Wait -PassThru; "dxwebsetup exit code $($p.ExitCode)"
            } }
            @{ L = 'Install or repair Visual C++ 2015-2022 runtimes (x64 + x86)'; S = {
                foreach ($arch in @('x64', 'x86')) {
                    $f = Save-Url "https://aka.ms/vs/17/release/vc_redist.$arch.exe" "vc_redist.$arch.exe"
                    Assert-MicrosoftSigned $f
                    $p = Start-Process $f -ArgumentList '/install /quiet /norestart' -Wait -PassThru
                    $msg = switch ($p.ExitCode) { 0 { 'installed' } 1638 { 'newer version already present' } 3010 { 'installed, reboot required' } default { "exit $($p.ExitCode)" } }
                    "VC++ $arch : $msg"
                }
            } }
            @{ L = 'Enable Game Mode'; S = { New-Item 'HKCU:\Software\Microsoft\GameBar' -Force | Out-Null; Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -Value 1 -Type DWord; 'Game Mode on' } }
            @{ L = 'Verify system files used by DirectX (SFC)'; S = { sfc /scannow | Where-Object { $_ -match 'Windows Resource Protection' } } }
        )
    }
    [ordered]@{
        Id = 'update'; Name = 'Windows Update reset'; Risk = 'Moderate'; Reboot = $true; Online = $false
        Desc = 'Updates stuck downloading, failing with 0x8024/0x8007 errors, or never finishing.'
        Steps = @(
            @{ L = 'Stop update services'; S = { foreach ($s in 'wuauserv', 'bits', 'cryptsvc', 'msiserver', 'usosvc') { Stop-Service $s -Force -ErrorAction SilentlyContinue }; 'Stopped wuauserv, bits, cryptsvc, msiserver, usosvc' } }
            @{ L = 'Rename SoftwareDistribution'; S = { $p = "$env:SystemRoot\SoftwareDistribution"; Remove-Item "$p.old" -Recurse -Force -ErrorAction SilentlyContinue; Rename-Item $p 'SoftwareDistribution.old' -ErrorAction Stop; 'Renamed to SoftwareDistribution.old' } }
            @{ L = 'Rename catroot2'; S = { $p = "$env:SystemRoot\System32\catroot2"; Remove-Item "$p.old" -Recurse -Force -ErrorAction SilentlyContinue; Rename-Item $p 'catroot2.old' -ErrorAction Stop; 'Renamed to catroot2.old' } }
            @{ L = 'Reset BITS queue'; S = { Remove-Item "$env:ALLUSERSPROFILE\Microsoft\Network\Downloader\qmgr*.dat" -Force -ErrorAction SilentlyContinue; 'BITS queue cleared' } }
            @{ L = 'Start update services'; S = { foreach ($s in 'cryptsvc', 'bits', 'wuauserv', 'usosvc') { Start-Service $s -ErrorAction SilentlyContinue }; Get-Service wuauserv, bits, cryptsvc | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Status } } }
            @{ L = 'Trigger update scan'; S = { Start-Process UsoClient.exe -ArgumentList 'StartScan' -WindowStyle Hidden; 'Scan requested - check Settings > Windows Update' } }
        )
    }
    [ordered]@{
        Id = 'printer'; Name = 'Printer and spooler repair'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Jobs stuck in queue, printer shows offline or Error, spooler keeps stopping.'
        Steps = @(
            @{ L = 'Stop Print Spooler'; S = { Stop-Service Spooler -Force; 'Stopped' } }
            @{ L = 'Clear stuck print jobs'; S = { $n = @(Get-ChildItem "$env:SystemRoot\System32\spool\PRINTERS" -Force -ErrorAction SilentlyContinue).Count; Remove-Item "$env:SystemRoot\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue; "$n spool file(s) removed" } }
            @{ L = 'Set spooler to Automatic and start'; S = { Set-Service Spooler -StartupType Automatic; Start-Service Spooler; (Get-Service Spooler).Status } }
            @{ L = 'Printer status'; S = { Get-Printer -ErrorAction SilentlyContinue | ForEach-Object { '{0,-40} {1,-12} {2}' -f $_.Name, $_.PrinterStatus, $_.PortName } } }
        )
    }
    [ordered]@{
        Id = 'audio'; Name = 'Audio repair'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'No sound, "No audio output device is installed", crackling after driver update.'
        Steps = @(
            @{ L = 'Restart audio services'; S = { Restart-Service AudioEndpointBuilder -Force; Restart-Service Audiosrv -Force; Get-Service Audiosrv, AudioEndpointBuilder | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Status } } }
            @{ L = 'Rescan hardware'; S = { pnputil /scan-devices | Select-Object -Last 1 } }
            @{ L = 'Audio device status'; S = { Get-PnpDevice -Class AudioEndpoint, MEDIA -ErrorAction SilentlyContinue | Where-Object Present | ForEach-Object { '{0,-8} {1}' -f $_.Status, $_.FriendlyName } } }
        )
    }
    [ordered]@{
        Id = 'store'; Name = 'Microsoft Store and apps repair'; Risk = 'Low'; Reboot = $false; Online = $true
        Desc = 'Store will not open, app downloads stuck, built-in apps crash on launch.'
        Steps = @(
            @{ L = 'Reset Store cache (wsreset)'; S = { $p = Start-Process wsreset.exe -PassThru; Start-Sleep -Seconds 20; if (-not $p.HasExited) { $p | Stop-Process -Force -ErrorAction SilentlyContinue }; Get-Process WinStore.App -ErrorAction SilentlyContinue | Stop-Process -Force; 'Store cache reset' } }
            @{ L = 'Restart Store install service'; S = { Restart-Service InstallService -Force -ErrorAction SilentlyContinue; (Get-Service InstallService).Status } }
            @{ L = 'Re-register Microsoft Store'; S = { Get-AppxPackage -AllUsers Microsoft.WindowsStore | ForEach-Object { Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction Stop }; 'Re-registered' } }
            @{ L = 'Re-register App Installer (winget)'; S = { Get-AppxPackage -AllUsers Microsoft.DesktopAppInstaller | ForEach-Object { Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue }; 'Done' } }
        )
    }
    [ordered]@{
        Id = 'explorer'; Name = 'Explorer, taskbar and Start menu repair'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Frozen taskbar, Start menu not opening, blank or wrong icons, Explorer hangs.'
        Steps = @(
            @{ L = 'Stop Explorer'; S = { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1; 'Stopped' } }
            @{ L = 'Rebuild icon cache'; S = { Remove-Item "$env:LOCALAPPDATA\IconCache.db" -Force -ErrorAction SilentlyContinue; Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter 'iconcache_*.db' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue; 'Icon cache removed' } }
            @{ L = 'Restart Start menu and shell hosts'; S = { 'StartMenuExperienceHost', 'ShellExperienceHost', 'SearchHost', 'SearchApp' | ForEach-Object { Stop-Process -Name $_ -Force -ErrorAction SilentlyContinue }; 'Restarted' } }
            @{ L = 'Re-register Start menu package'; S = { Get-AppxPackage -AllUsers Microsoft.Windows.StartMenuExperienceHost, Microsoft.Windows.ShellExperienceHost -ErrorAction SilentlyContinue | ForEach-Object { Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue }; 'Done' } }
            @{ L = 'Start Explorer'; S = { Start-Process explorer.exe; 'Started' } }
        )
    }
    [ordered]@{
        Id = 'time'; Name = 'Time and clock sync repair'; Risk = 'Low'; Reboot = $false; Online = $true
        Desc = 'Clock drifts, certificate errors in browsers, Kerberos/domain logon failures from time skew.'
        Steps = @(
            @{ L = 'Enable and start Windows Time'; S = { Set-Service W32Time -StartupType Automatic; Start-Service W32Time -ErrorAction SilentlyContinue; (Get-Service W32Time).Status } }
            @{ L = 'Configure time source'; S = {
                if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { w32tm /config /syncfromflags:domhier /update; 'Domain member: syncing from domain hierarchy' }
                else { w32tm /config /manualpeerlist:'time.windows.com,0x9 pool.ntp.org,0x9' /syncfromflags:manual /update; 'Workgroup: time.windows.com + pool.ntp.org' }
            } }
            @{ L = 'Force resync'; S = { Restart-Service W32Time; Start-Sleep -Seconds 2; w32tm /resync /force } }
            @{ L = 'Show status'; S = { w32tm /query /status | Select-String 'Source|Last Successful|Stratum' } }
        )
    }
    [ordered]@{
        Id = 'search'; Name = 'Windows Search index rebuild'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Start/Outlook search returns nothing or misses files, SearchIndexer high CPU.'
        Steps = @(
            @{ L = 'Stop Windows Search'; S = { Stop-Service WSearch -Force; 'Stopped' } }
            @{ L = 'Delete index database'; S = { $d = "$env:ProgramData\Microsoft\Search\Data\Applications\Windows"; Get-ChildItem $d -Include 'Windows.edb', 'Windows.db', 'Windows-gather.db', 'Windows-usn.db' -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue; 'Index files removed' } }
            @{ L = 'Mark index for rebuild'; S = { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Search' -Name SetupCompletedSuccessfully -Value 0 -ErrorAction SilentlyContinue; 'Flag set' } }
            @{ L = 'Start Windows Search'; S = { Set-Service WSearch -StartupType Automatic; Start-Service WSearch; 'Started - indexing runs in the background' } }
        )
    }
    [ordered]@{
        Id = 'disk'; Name = 'Disk check (online scan)'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Corrupted files, "drive needs to be scanned" prompts, suspected failing disk.'
        Steps = @(
            @{ L = 'Physical disk health'; S = { Get-PhysicalDisk | ForEach-Object { '{0,-36} {1,-8} {2}' -f $_.FriendlyName, $_.MediaType, $_.HealthStatus } } }
            @{ L = 'SMART failure prediction'; S = { try { Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop | ForEach-Object { '{0}: predict failure = {1}' -f $_.InstanceName, $_.PredictFailure } } catch { 'Not exposed by this controller' } } }
            @{ L = 'Online scan of system volume'; S = { Repair-Volume -DriveLetter $env:SystemDrive.TrimEnd(':') -Scan } }
            @{ L = 'Fix found issues without reboot (spot fix)'; S = { $r = Repair-Volume -DriveLetter $env:SystemDrive.TrimEnd(':') -SpotFix -ErrorAction SilentlyContinue; if ($r) { $r } else { 'Nothing to fix online' } } }
        )
    }
    [ordered]@{
        Id = 'integrity'; Name = 'System file integrity repair'; Risk = 'Low'; Reboot = $true; Online = $true
        Desc = 'Random crashes, broken Windows features, failed updates, corrupted system DLLs.'
        Steps = @(
            @{ L = 'DISM check health'; S = { DISM /Online /Cleanup-Image /CheckHealth | Select-Object -Last 2 } }
            @{ L = 'DISM restore health (uses Windows Update)'; S = { DISM /Online /Cleanup-Image /RestoreHealth | Select-Object -Last 2 } }
            @{ L = 'SFC scan and repair'; S = { sfc /scannow | Where-Object { $_ -match 'Windows Resource Protection|Verification' } } }
        )
    }
    [ordered]@{
        Id = 'bluetooth'; Name = 'Bluetooth repair'; Risk = 'Low'; Reboot = $false; Online = $false
        Desc = 'Bluetooth toggle missing, devices will not pair or reconnect.'
        Steps = @(
            @{ L = 'Restart Bluetooth services'; S = { Get-Service bthserv, BTAGService, BluetoothUserService* -ErrorAction SilentlyContinue | ForEach-Object { Restart-Service $_.Name -Force -ErrorAction SilentlyContinue; '{0}: {1}' -f $_.Name, (Get-Service $_.Name).Status } } }
            @{ L = 'Rescan hardware'; S = { pnputil /scan-devices | Select-Object -Last 1 } }
            @{ L = 'Bluetooth device status'; S = { Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | Where-Object Present | ForEach-Object { '{0,-8} {1}' -f $_.Status, $_.FriendlyName } } }
        )
    }
)

function Get-FlowCatalog { return $script:FlowCatalog }

function Get-Flow {
    param([string]$Id)
    return ($script:FlowCatalog | Where-Object { $_.Id -eq $Id.ToLower() } | Select-Object -First 1)
}

# ---------------------------------------------------------------------------
# Runner generation
# ---------------------------------------------------------------------------

$script:RunnerHeader = @'
# Generated by 99SAK - fix flow runner. Safe to delete.
param()
$ErrorActionPreference = 'Continue'   # native tools write to stderr; steps use -ErrorAction Stop where it matters
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

function Write-FlowLog([string]$m) { try { Add-Content -Path $FlowLog -Value ('{0}  [FLOW]  [{1}]  {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $FlowId, $m) } catch {} }

function Get-FolderSize([string]$p) {
    $s = (Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if ($s) { return $s } else { return 0 }
}

function Save-Url([string]$Url, [string]$Name) {
    $dest = Join-Path $FlowOut $Name
    try { Invoke-WebRequest -Uri $Url -OutFile $dest -UseBasicParsing -ErrorAction Stop }
    catch {
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        if (Test-Path $curl) { & $curl -L -s -o $dest $Url } else { throw }
    }
    if (-not (Test-Path $dest)) { throw "Download failed: $Url" }
    return $dest
}

function Assert-MicrosoftSigned([string]$File) {
    $sig = Get-AuthenticodeSignature -FilePath $File
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
        throw "Signature check failed for $File ($($sig.Status))"
    }
}

function Test-FlowInternet {
    $ok = $false
    $c = New-Object Net.Sockets.TcpClient
    try { $iar = $c.BeginConnect('1.1.1.1', 443, $null, $null); $ok = $iar.AsyncWaitHandle.WaitOne(3000, $false) -and $c.Connected } catch {} finally { $c.Close() }
    $dns = $false
    try { $null = [Net.Dns]::GetHostAddresses('www.microsoft.com'); $dns = $true } catch {}
    if ($ok -and $dns) { 'Internet OK (IP and DNS)' }
    elseif ($ok) { throw 'IP reachable but DNS failing - run the dns flow' }
    else { throw 'Still offline - a reboot is required to finish the stack reset' }
}

$script:Results = New-Object System.Collections.ArrayList

function Invoke-FlowStep([int]$N, [int]$Total, [string]$Label, [scriptblock]$Body) {
    Write-Host ''
    Write-Host ('  [{0}/{1}] {2}' -f $N, $Total, $Label) -ForegroundColor White
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $out = & $Body 2>&1
        foreach ($line in @($out)) { if ("$line".Trim()) { Write-Host ('         ' + "$line".Trim()) -ForegroundColor DarkGray } }
        $sw.Stop()
        Write-Host ('         OK  ({0:N1} s)' -f $sw.Elapsed.TotalSeconds) -ForegroundColor Green
        $null = $script:Results.Add([pscustomobject]@{ Step = $Label; Status = 'OK'; Detail = '' })
        Write-FlowLog "OK    $Label"
    } catch {
        $sw.Stop()
        $msg = ($_.Exception.Message -replace '\r?\n', ' ')
        Write-Host ('         FAILED  {0}' -f $msg) -ForegroundColor Red
        $null = $script:Results.Add([pscustomobject]@{ Step = $Label; Status = 'FAIL'; Detail = $msg })
        Write-FlowLog "FAIL  $Label - $msg"
    }
}
'@

function New-FlowRunner {
    <#
        Builds the runner .ps1 for a flow and returns its path.
    #>
    param([Parameter(Mandatory)]$Flow, [string]$LogDir, [string]$OutDir)
    $tempDir = Join-Path $env:TEMP '99SAK'
    if (-not (Test-Path $tempDir)) { New-Item $tempDir -ItemType Directory -Force | Out-Null }
    if (-not $OutDir) { $OutDir = Get-OutputFolder }
    if (-not $LogDir) { $LogDir = $tempDir }
    $path = Join-Path $tempDir ('flow-{0}-{1}.ps1' -f $Flow.Id, (Get-Date -Format 'yyyyMMdd-HHmmss'))

    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $sb = New-Object System.Text.StringBuilder
    $null = $sb.AppendLine($script:RunnerHeader)
    $null = $sb.AppendLine(('$FlowId  = {0}' -f (& $q $Flow.Id)))
    $null = $sb.AppendLine(('$FlowOut = {0}' -f (& $q $OutDir)))
    $null = $sb.AppendLine(('$FlowLog = {0}' -f (& $q (Join-Path $LogDir ('{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))))))
    $null = $sb.AppendLine(('$Host.UI.RawUI.WindowTitle = {0}' -f (& $q ("99SAK flow: " + $Flow.Name))))
    $null = $sb.AppendLine('Clear-Host')
    $null = $sb.AppendLine("Write-Host ''")
    $null = $sb.AppendLine(('Write-Host {0} -ForegroundColor Cyan' -f (& $q ('  99SAK FIX FLOW  ' + $Flow.Name.ToUpper()))))
    $null = $sb.AppendLine(('Write-Host {0} -ForegroundColor DarkGray' -f (& $q ('  ' + $Flow.Desc))))
    $null = $sb.AppendLine(('Write-Host {0} -ForegroundColor DarkGray' -f (& $q ('  ' + ('-' * 76)))))
    $null = $sb.AppendLine('Write-FlowLog ''Flow started''')

    if ($Flow.Risk -ne 'Low') {
        $null = $sb.AppendLine(@'
Write-Host ''
Write-Host '  Creating a System Restore point first...' -ForegroundColor DarkGray
try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue; Checkpoint-Computer -Description ("99SAK flow " + $FlowId) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Write-Host '  Restore point created.' -ForegroundColor Green }
catch { Write-Host ('  Restore point skipped: ' + $_.Exception.Message) -ForegroundColor Yellow }
'@)
    }
    if ($Flow.Online) {
        $null = $sb.AppendLine(@'
$probe = New-Object Net.Sockets.TcpClient
$online = $false
try { $iar = $probe.BeginConnect('1.1.1.1', 443, $null, $null); $online = $iar.AsyncWaitHandle.WaitOne(2500, $false) -and $probe.Connected } catch {} finally { $probe.Close() }
if (-not $online) { Write-Host '  Note: this machine looks OFFLINE. Steps that download files will fail; run the network flow first.' -ForegroundColor Yellow }
'@)
    }

    $total = $Flow.Steps.Count
    $i = 0
    foreach ($st in $Flow.Steps) {
        $i++
        $null = $sb.AppendLine(('Invoke-FlowStep {0} {1} {2} {{{3}}}' -f $i, $total, (& $q $st.L), $st.S.ToString()))
    }

    $reboot = if ($Flow.Reboot) { '$true' } else { '$false' }
    $null = $sb.AppendLine(@"
`$ok   = @(`$script:Results | Where-Object Status -eq 'OK').Count
`$fail = @(`$script:Results | Where-Object Status -eq 'FAIL').Count
Write-Host ''
Write-Host ('  ' + ('-' * 76)) -ForegroundColor DarkGray
Write-Host ('  Finished: {0} OK, {1} failed' -f `$ok, `$fail) -ForegroundColor `$(if (`$fail -eq 0) { 'Green' } else { 'Yellow' })
foreach (`$r in `$script:Results | Where-Object Status -eq 'FAIL') { Write-Host ('   - {0}: {1}' -f `$r.Step, `$r.Detail) -ForegroundColor Yellow }
if ($reboot) { Write-Host '  A reboot is recommended to complete this flow.' -ForegroundColor Yellow }
Write-FlowLog ("Flow finished: {0} OK, {1} failed" -f `$ok, `$fail)
Write-Host ''
Read-Host '  Press Enter to close this window' | Out-Null
"@)

    [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    return $path
}

function Start-FixFlow {
    <#
        Launches a flow in a new elevated window (default) or in the current
        console with -SameWindow. Returns the runner path.
    #>
    param([Parameter(Mandatory)][string]$Id, [switch]$SameWindow, [string]$LogDir)
    $flow = Get-Flow -Id $Id
    if (-not $flow) { throw "Unknown flow '$Id'. Available: $(($script:FlowCatalog | ForEach-Object Id) -join ', ')" }
    $runner = New-FlowRunner -Flow $flow -LogDir $LogDir
    Log-Event ("Fix flow launched: {0}" -f $flow.Id) 'WORKFLOW'
    if ($SameWindow) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runner
    } else {
        $exe = (Get-Process -Id $PID).Path
        if (-not $exe) { $exe = 'powershell.exe' }
        Start-Process -FilePath $exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $runner) | Out-Null
    }
    return $runner
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------

function Show-FlowDetails {
    param($Flow)
    Write-Host ''
    Write-Host ('  ' + $Flow.Name) -ForegroundColor White
    Write-Host ('  ' + $Flow.Desc) -ForegroundColor DarkGray
    Write-Host ('  Risk: {0}   Reboot: {1}   Needs internet: {2}' -f $Flow.Risk, $(if ($Flow.Reboot) { 'recommended' } else { 'no' }), $(if ($Flow.Online) { 'for some steps' } else { 'no' })) -ForegroundColor DarkGray
    Write-Host ''
    $i = 1
    foreach ($s in $Flow.Steps) { Write-Host ('    {0,2}. {1}' -f $i, $s.L) -ForegroundColor Gray; $i++ }
}

function Show-FlowMenu {
    param([string]$LogDir)
    while ($true) {
        Show-MiniHeader -Breadcrumbs @('Main', 'Fix Flows')
        Write-SectionLabel 'One-click fix flows'
        Write-Host '  Each flow runs a batch of related fixes in a separate window, with a log and summary.' -ForegroundColor DarkGray
        Write-Host '  Command line:  99SAK.bat flow <id>     e.g.  99SAK.bat flow dns' -ForegroundColor DarkGray
        Write-Host ''
        $i = 1
        foreach ($f in $script:FlowCatalog) {
            $badge = '{0,-10} {1}' -f $f.Id, $(if ($f.Risk -ne 'Low') { "[$($f.Risk) risk]" } else { '' })
            Write-Option -Key ([string]$i) -Description ($f.Name.PadRight(42)) -Badge $badge
            $i++
        }
        Write-KeyHints @('# preview and run', 'B back', 'Ctrl+B exit')
        $c = (Read-InputWithBossKey 'Flow').ToUpper()
        if ($c -eq 'B' -or $c -eq '') { return }
        $flow = $null
        if ($c -match '^\d+$' -and [int]$c -ge 1 -and [int]$c -le $script:FlowCatalog.Count) { $flow = $script:FlowCatalog[[int]$c - 1] }
        else { $flow = Get-Flow -Id $c }
        if (-not $flow) { continue }

        Show-MiniHeader -Breadcrumbs @('Main', 'Fix Flows', $flow.Name)
        Show-FlowDetails -Flow $flow
        Write-Host ''
        if (Read-YesNo 'Run this flow in a new window?' $true) {
            $r = Start-FixFlow -Id $flow.Id -LogDir $LogDir
            Write-StatusLine ("Flow started in a new window. Runner: {0}" -f $r) 'OK'
            Track-Action ("Fix flow: {0}" -f $flow.Id)
            Pause-ForUser
        }
    }
}

Export-ModuleMember -Function * -Variable FlowCatalog
