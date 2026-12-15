<#
.SYNOPSIS
    Diagnostics.psm1 - Connectivity detection, live stats, hardware and
    health diagnostics, health score and HTML system report for 99SAK v3.
    All functions here are read-only: nothing changes system state.
#>

$script:NetCache     = $null
$script:NetCacheTime = [datetime]::MinValue

# ---------------------------------------------------------------------------
# Connectivity detection
# ---------------------------------------------------------------------------

function Test-TcpEndpoint {
    <#
        Opens a TCP connection with a hard timeout. Returns latency in ms,
        or -1 when the endpoint is unreachable.
    #>
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 1500)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return -1 }
        $client.EndConnect($iar)
        $sw.Stop()
        return [int]$sw.ElapsedMilliseconds
    } catch {
        return -1
    } finally {
        $client.Close()
    }
}

function Get-ConnectivityStatus {
    <#
        Fast online/offline probe used by the header (cached for 30 s).
        State: Online | Limited | Offline
    #>
    param([switch]$Force, [int]$MaxAgeSeconds = 30)
    $age = ((Get-Date) - $script:NetCacheTime).TotalSeconds
    if (-not $Force -and $script:NetCache -and $age -lt $MaxAgeSeconds) { return $script:NetCache }

    $r = [PSCustomObject]@{ State = 'Offline'; Reason = 'No network'; LatencyMs = -1; Checked = Get-Date }

    $linkUp = $false
    try { $linkUp = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() } catch {}
    if (-not $linkUp) {
        $r.Reason = 'No active network adapter'
    } else {
        # Raw IP reachability first (does not depend on DNS)
        $lat = Test-TcpEndpoint -HostName '1.1.1.1' -Port 443 -TimeoutMs 1200
        if ($lat -lt 0) { $lat = Test-TcpEndpoint -HostName '8.8.8.8' -Port 53 -TimeoutMs 1200 }
        if ($lat -lt 0) {
            $r.Reason = 'Link up but no internet route'
        } else {
            $dnsOk = $false
            try { $null = [System.Net.Dns]::GetHostAddresses('www.msftconnecttest.com'); $dnsOk = $true } catch {}
            $r.LatencyMs = $lat
            if ($dnsOk) {
                $r.State = 'Online'; $r.Reason = ''
            } else {
                $r.State = 'Limited'; $r.Reason = 'DNS failing'
            }
        }
    }
    $script:NetCache     = $r
    $script:NetCacheTime = Get-Date
    return $r
}

function Test-CaptivePortal {
    # Uses the same probe Windows NCSI uses. Returns $true when a portal intercepts HTTP.
    try {
        $req = [System.Net.WebRequest]::Create('http://www.msftconnecttest.com/connecttest.txt')
        $req.Timeout = 4000
        $req.AllowAutoRedirect = $false
        $resp = $req.GetResponse()
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
        $body = $reader.ReadToEnd()
        $resp.Close()
        return ($body.Trim() -ne 'Microsoft Connect Test')
    } catch [System.Net.WebException] {
        if ($_.Exception.Response) { return $true }
        return $null
    } catch { return $null }
}

function Diag-Connectivity {
    Write-SectionLabel 'Connectivity check'
    Write-Host ''
    $steps = New-Object System.Collections.ArrayList
    $verdict = 'Online'
    $advice  = ''

    # 1. Adapter
    $up = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    if ($up.Count -gt 0) {
        Write-StatusLine ('Adapter up: {0}' -f (($up | ForEach-Object { "$($_.Name) ($($_.LinkSpeed))" }) -join ', ')) 'OK'
    } else {
        Write-StatusLine 'No network adapter is connected (cable unplugged or Wi-Fi off)' 'ERROR'
        $verdict = 'Offline'; $advice = 'Check the cable / Wi-Fi switch, then run flow: network'
    }

    # 2. IP address
    $ipObj = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
             Where-Object { $_.IPAddress -notmatch '^127\.' } | Sort-Object InterfaceMetric | Select-Object -First 1
    if ($ipObj -and $ipObj.IPAddress -like '169.254.*') {
        Write-StatusLine ('APIPA address {0} - DHCP server not reachable' -f $ipObj.IPAddress) 'ERROR'
        if ($verdict -eq 'Online') { $verdict = 'Offline'; $advice = 'DHCP failed: run flow: network (release/renew)' }
    } elseif ($ipObj) {
        Write-StatusLine ('IPv4 address: {0}/{1}' -f $ipObj.IPAddress, $ipObj.PrefixLength) 'OK'
    } else {
        Write-StatusLine 'No IPv4 address assigned' 'ERROR'
        if ($verdict -eq 'Online') { $verdict = 'Offline' }
    }

    # 3. Gateway
    $gw = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
          Sort-Object RouteMetric | Select-Object -First 1 -ExpandProperty NextHop
    if ($gw) {
        $gwOk = Test-Connection -ComputerName $gw -Count 2 -Quiet -ErrorAction SilentlyContinue
        if ($gwOk) { Write-StatusLine "Default gateway $gw responds" 'OK' }
        else { Write-StatusLine "Default gateway $gw does not answer ping (may be filtered)" 'WARN' }
    } else {
        Write-StatusLine 'No default gateway' 'ERROR'
        if ($verdict -eq 'Online') { $verdict = 'Offline'; $advice = 'No route out: run flow: network' }
    }

    # 4. Internet by IP
    $lat = Test-TcpEndpoint -HostName '1.1.1.1' -Port 443 -TimeoutMs 2500
    if ($lat -ge 0) { Write-StatusLine "Internet by IP (1.1.1.1:443): $lat ms" 'OK' }
    else {
        Write-StatusLine 'Internet by IP unreachable' 'ERROR'
        if ($verdict -eq 'Online') { $verdict = 'Offline'; $advice = 'Router/ISP or firewall issue: run flow: network' }
    }

    # 5. DNS
    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $null = Resolve-DnsName -Name 'www.microsoft.com' -Type A -ErrorAction Stop -DnsOnly
        $sw.Stop()
        Write-StatusLine ('DNS resolution: {0} ms' -f $sw.ElapsedMilliseconds) 'OK'
    } catch {
        Write-StatusLine 'DNS resolution failed' 'ERROR'
        if ($verdict -eq 'Online') { $verdict = 'Limited'; $advice = 'DNS problem: run flow: dns' }
    }

    # 6. Captive portal
    $portal = Test-CaptivePortal
    if ($portal -eq $true) {
        Write-StatusLine 'HTTP is intercepted - captive portal (hotel/guest Wi-Fi sign-in) likely' 'WARN'
        if ($verdict -eq 'Online') { $verdict = 'Limited'; $advice = 'Sign in to the portal page on this network' }
    } elseif ($portal -eq $false) {
        Write-StatusLine 'No captive portal (NCSI probe OK)' 'OK'
    }

    # 7. Proxy
    $proxy = (netsh winhttp show proxy) -join ' '
    if ($proxy -match 'Direct access') { Write-StatusLine 'WinHTTP proxy: direct (none)' 'OK' }
    else { Write-StatusLine 'WinHTTP proxy configured (check if expected)' 'WARN' }
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($ie -and $ie.ProxyEnable -eq 1) { Write-StatusLine ("User proxy enabled: {0}" -f $ie.ProxyServer) 'WARN' }

    Write-Host ''
    Write-Divider
    $color = switch ($verdict) { 'Online' { 'Green' } 'Limited' { 'Yellow' } default { 'Red' } }
    Write-Host ('  Verdict: {0}' -f $verdict.ToUpper()) -ForegroundColor $color
    if ($advice) { Write-Host ('  Suggested: {0}' -f $advice) -ForegroundColor Gray }
    $null = Get-ConnectivityStatus -Force
    Track-Action "Connectivity check: $verdict"
}

# ---------------------------------------------------------------------------
# Live dashboard
# ---------------------------------------------------------------------------

function Diag-LiveDashboard {
    Write-Host '  Live dashboard - refreshes every 2 seconds. Press any key to stop.' -ForegroundColor DarkGray
    Start-Sleep -Milliseconds 700
    $prevNet = @{}
    try { [Console]::CursorVisible = $false } catch {}
    try {
        while ($true) {
            $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            $cpu  = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Measure-Object LoadPercentage -Average).Average
            $ramP = if ($os) { [Math]::Round((($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize) * 100) } else { 0 }
            $disks = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction SilentlyContinue
            $stats = Get-NetAdapterStatistics -ErrorAction SilentlyContinue
            $procs = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 6

            Clear-Host
            Write-Host ''
            Write-Host (' 99SAK LIVE  {0}   (any key to exit)' -f (Get-Date -Format 'HH:mm:ss')) -ForegroundColor Cyan
            Write-Divider
            Write-Host '  CPU   ' -NoNewline -ForegroundColor DarkGray; Write-Bar -Percent $cpu -Width 40 -NewLine
            Write-Host '  RAM   ' -NoNewline -ForegroundColor DarkGray; Write-Bar -Percent $ramP -Width 40 -Warn 80 -Crit 92
            if ($os) { Write-Host ('  {0:N1} of {1:N1} GB' -f (($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB), ($os.TotalVisibleMemorySize / 1MB)) -ForegroundColor DarkGray } else { Write-Host '' }
            foreach ($d in $disks) {
                if ($d.Size -gt 0) {
                    $p = (($d.Size - $d.FreeSpace) / $d.Size) * 100
                    Write-Host ('  {0}    ' -f $d.DeviceID) -NoNewline -ForegroundColor DarkGray
                    Write-Bar -Percent $p -Width 40 -Warn 80 -Crit 92
                    Write-Host ('  {0:N0} GB free' -f ($d.FreeSpace / 1GB)) -ForegroundColor DarkGray
                }
            }
            Write-Host ''
            Write-Host '  NETWORK' -ForegroundColor White
            foreach ($s in $stats) {
                $rx = 0; $tx = 0
                if ($prevNet.ContainsKey($s.Name)) {
                    $rx = ($s.ReceivedBytes - $prevNet[$s.Name].R) / 2
                    $tx = ($s.SentBytes     - $prevNet[$s.Name].S) / 2
                }
                $prevNet[$s.Name] = @{ R = $s.ReceivedBytes; S = $s.SentBytes }
                Write-Host ('  {0,-28} down {1,10}/s   up {2,10}/s' -f $s.Name, (Format-Bytes $rx), (Format-Bytes $tx)) -ForegroundColor Gray
            }
            Write-Host ''
            Write-Host '  TOP MEMORY' -ForegroundColor White
            foreach ($p in $procs) {
                Write-Host ('  {0,-28} {1,10}   pid {2}' -f $p.ProcessName, (Format-Bytes $p.WorkingSet64), $p.Id) -ForegroundColor Gray
            }
            $net = Get-ConnectivityStatus
            Write-Host ''
            Write-Host ('  Internet: {0} {1}' -f $net.State, $(if ($net.LatencyMs -ge 0) { "($($net.LatencyMs) ms)" } else { $net.Reason })) -ForegroundColor $(if ($net.State -eq 'Online') { 'Green' } elseif ($net.State -eq 'Limited') { 'Yellow' } else { 'Red' })

            for ($i = 0; $i -lt 20; $i++) {
                if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); return }
                Start-Sleep -Milliseconds 100
            }
        }
    } finally {
        try { [Console]::CursorVisible = $true } catch {}
        Track-Action 'Live dashboard'
    }
}

function Format-Bytes {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N1} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N0} KB' -f ($Bytes / 1KB) }
    return '{0:N0} B' -f $Bytes
}

# ---------------------------------------------------------------------------
# Hardware and inventory
# ---------------------------------------------------------------------------

function Get-HardwareInventory {
    $cs   = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
    $bb   = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
    $cpu  = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $gpus = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue
    $mem  = Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue
    $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue

    $tpm = 'Unknown'
    try {
        $t = Get-Tpm -ErrorAction Stop
        $tpm = if ($t.TpmPresent) { "Present, ready: $($t.TpmReady)" } else { 'Not present' }
    } catch {}
    $sb = 'Unknown'
    try { $sb = if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'Enabled' } else { 'Disabled' } } catch { $sb = 'Unsupported / Legacy BIOS' }

    $ramSlots = @($mem | ForEach-Object { '{0} GB {1} MHz ({2})' -f ([Math]::Round($_.Capacity / 1GB)), $_.Speed, $_.Manufacturer.Trim() })

    return [ordered]@{
        'Manufacturer'   = $cs.Manufacturer
        'Model'          = $cs.Model
        'Serial number'  = $bios.SerialNumber
        'BIOS'           = ('{0} ({1})' -f $bios.SMBIOSBIOSVersion, $(if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '?' }))
        'Motherboard'    = ('{0} {1}' -f $bb.Manufacturer, $bb.Product)
        'CPU'            = ($cpu.Name -replace '\s+', ' ').Trim()
        'Cores/Threads'  = ('{0} / {1}' -f $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
        'RAM total'      = ('{0:N1} GB' -f ($cs.TotalPhysicalMemory / 1GB))
        'RAM modules'    = ($ramSlots -join '; ')
        'GPU'            = (($gpus | ForEach-Object { '{0} (driver {1})' -f $_.Name, $_.DriverVersion }) -join '; ')
        'OS'             = ('{0} build {1} {2}' -f $os.Caption, $os.BuildNumber, $os.OSArchitecture)
        'Installed'      = $(if ($os.InstallDate) { $os.InstallDate.ToString('yyyy-MM-dd') } else { '?' })
        'Domain/Workgroup' = $(if ($cs.PartOfDomain) { "Domain: $($cs.Domain)" } else { "Workgroup: $($cs.Workgroup)" })
        'TPM'            = $tpm
        'Secure Boot'    = $sb
    }
}

function Diag-Hardware {
    Write-SectionLabel 'Hardware inventory'
    Write-Host ''
    $inv = Get-HardwareInventory
    foreach ($k in $inv.Keys) { Write-KeyValue -Key $k -Value ([string]$inv[$k]) }
    Track-Action 'Hardware inventory'
}

function Diag-StorageHealth {
    Write-SectionLabel 'Storage health'
    Write-Host ''
    $disks = Get-PhysicalDisk -ErrorAction SilentlyContinue
    if (-not $disks) { Write-StatusLine 'Storage cmdlets unavailable on this system' 'WARN'; return }
    foreach ($d in $disks) {
        $st = if ($d.HealthStatus -eq 'Healthy') { 'OK' } else { 'ERROR' }
        Write-StatusLine ('{0}  [{1}, {2}, {3:N0} GB]  health: {4}' -f $d.FriendlyName, $d.MediaType, $d.BusType, ($d.Size / 1GB), $d.HealthStatus) $st
        try {
            $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop
            $parts = @()
            if ($null -ne $rc.Temperature -and $rc.Temperature -gt 0) { $parts += "temp $($rc.Temperature) C" }
            if ($null -ne $rc.Wear) { $parts += "wear $($rc.Wear)%" }
            if ($null -ne $rc.PowerOnHours) { $parts += "power-on $($rc.PowerOnHours) h" }
            if ($null -ne $rc.ReadErrorsUncorrected) { $parts += "uncorrected read errors $($rc.ReadErrorsUncorrected)" }
            if ($parts.Count -gt 0) { Write-Host ('           ' + ($parts -join ' | ')) -ForegroundColor DarkGray }
        } catch {}
    }
    Write-Host ''
    try {
        $pred = Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop
        foreach ($p in $pred) {
            if ($p.PredictFailure) { Write-StatusLine ("SMART predicts failure: {0}" -f $p.InstanceName) 'ERROR' }
        }
        if (-not ($pred | Where-Object PredictFailure)) { Write-StatusLine 'SMART: no drive predicts failure' 'OK' }
    } catch { Write-StatusLine 'SMART failure prediction not exposed by this controller' 'INFO' }
    Track-Action 'Storage health'
}

function Diag-Battery {
    Write-SectionLabel 'Battery health'
    Write-Host ''
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if (-not $b) { Write-StatusLine 'No battery detected (desktop or VM)' 'INFO'; return }
    Write-KeyValue 'Charge' ('{0}%' -f $b.EstimatedChargeRemaining)
    $statusMap = @{ 1 = 'Discharging'; 2 = 'On AC power'; 3 = 'Fully charged'; 6 = 'Charging'; 7 = 'Charging (high)' }
    $st = if ($statusMap.ContainsKey([int]$b.BatteryStatus)) { $statusMap[[int]$b.BatteryStatus] } else { "Status code $($b.BatteryStatus)" }
    Write-KeyValue 'State' $st
    try {
        $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1).DesignedCapacity
        $full   = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1).FullChargedCapacity
        if ($design -gt 0 -and $full -gt 0) {
            $health = [Math]::Round(($full / $design) * 100)
            Write-KeyValue 'Design capacity' ('{0:N0} mWh' -f $design)
            Write-KeyValue 'Full charge capacity' ('{0:N0} mWh' -f $full)
            Write-Host '  Health                ' -NoNewline -ForegroundColor DarkGray
            Write-Bar -Percent $health -Width 20 -Warn 101 -Crit 101 -NewLine
            if ($health -lt 60) { Write-StatusLine 'Battery is heavily worn - replacement recommended' 'WARN' }
        }
    } catch { Write-StatusLine 'Capacity data not exposed. Use System > Generate battery report for full detail.' 'INFO' }
    Track-Action 'Battery health'
}

function Diag-Thermal {
    Write-SectionLabel 'Thermal zones'
    Write-Host ''
    try {
        $zones = Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        foreach ($z in $zones) {
            $c = [Math]::Round(($z.CurrentTemperature / 10) - 273.15, 1)
            $st = if ($c -ge 90) { 'ERROR' } elseif ($c -ge 75) { 'WARN' } else { 'OK' }
            Write-StatusLine ('{0}: {1} C' -f ($z.InstanceName -replace '.*\\', ''), $c) $st
        }
    } catch {
        Write-StatusLine 'ACPI thermal sensors are not exposed on this machine (common on desktops).' 'INFO'
        Write-StatusLine 'Disk temperatures are shown in Storage health.' 'INFO'
    }
    Track-Action 'Thermal zones'
}

function Diag-BootPerformance {
    Write-SectionLabel 'Boot performance (last 10 boots)'
    Write-Host ''
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 10 -ErrorAction Stop
        foreach ($e in $ev) {
            $xml = [xml]$e.ToXml()
            $ms = ($xml.Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' }).'#text'
            $sec = [Math]::Round([double]$ms / 1000, 1)
            $st = if ($sec -gt 120) { 'ERROR' } elseif ($sec -gt 60) { 'WARN' } else { 'OK' }
            Write-StatusLine ('{0}   boot took {1} s' -f $e.TimeCreated.ToString('yyyy-MM-dd HH:mm'), $sec) $st
        }
    } catch {
        Write-StatusLine 'Boot diagnostics log is empty or unavailable.' 'INFO'
    }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) { Write-KeyValue 'Last boot' $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') }
    $fs = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled
    Write-KeyValue 'Fast Startup' $(if ($fs -eq 1) { 'On (uptime does not reset on shutdown)' } else { 'Off' })
    Track-Action 'Boot performance'
}

function Diag-CrashHistory {
    Write-SectionLabel 'Crash, BSOD and unexpected shutdown history (30 days)'
    Write-Host ''
    $since = (Get-Date).AddDays(-30)
    $found = 0
    $queries = @(
        @{ Label = 'BSOD (BugCheck)';           Filter = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $since } }
        @{ Label = 'Kernel-Power (hard reset)'; Filter = @{ LogName = 'System'; Id = 41; StartTime = $since } }
        @{ Label = 'Unexpected shutdown';       Filter = @{ LogName = 'System'; Id = 6008; StartTime = $since } }
        @{ Label = 'App crash';                 Filter = @{ LogName = 'Application'; Id = 1000; StartTime = $since } }
    )
    foreach ($q in $queries) {
        try {
            $ev = @(Get-WinEvent -FilterHashtable $q.Filter -MaxEvents 50 -ErrorAction Stop)
            $found += $ev.Count
            $st = if ($q.Label -eq 'App crash') { 'WARN' } else { 'ERROR' }
            Write-StatusLine ('{0}: {1} event(s), latest {2}' -f $q.Label, $ev.Count, $ev[0].TimeCreated.ToString('yyyy-MM-dd HH:mm')) $st
            if ($q.Label -eq 'App crash') {
                $top = $ev | ForEach-Object { ($_.Properties[0].Value) } | Group-Object | Sort-Object Count -Descending | Select-Object -First 5
                foreach ($t in $top) { Write-Host ('           {0,-36} x{1}' -f $t.Name, $t.Count) -ForegroundColor DarkGray }
            }
        } catch {
            Write-StatusLine ('{0}: none' -f $q.Label) 'OK'
        }
    }
    $dumps = @(Get-ChildItem "$env:SystemRoot\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue)
    if ($dumps.Count -gt 0) { Write-StatusLine ("{0} minidump file(s) in {1}\Minidump" -f $dumps.Count, $env:SystemRoot) 'WARN' }
    Track-Action "Crash history ($found events)"
}

function Test-PendingReboot {
    $reasons = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $reasons += 'Component Based Servicing' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $reasons += 'Windows Update' }
    $pfro = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue).PendingFileRenameOperations
    if ($pfro) { $reasons += 'Pending file rename operations' }
    try {
        $cn1 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName').ComputerName
        $cn2 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
        if ($cn1 -ne $cn2) { $reasons += 'Computer rename' }
    } catch {}
    return $reasons
}

function Diag-PendingReboot {
    $r = Test-PendingReboot
    if ($r.Count -gt 0) {
        Write-StatusLine ('Reboot pending: {0}' -f ($r -join ', ')) 'WARN'
    } else {
        Write-StatusLine 'No reboot pending' 'OK'
    }
    Track-Action 'Pending reboot check'
}

function Diag-ProblemDevices {
    Write-SectionLabel 'Devices with problems'
    Write-Host ''
    $bad = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.Status -in @('Error', 'Degraded', 'Unknown') -and $_.Present })
    if ($bad.Count -eq 0) {
        Write-StatusLine 'All present devices report OK' 'OK'
    } else {
        foreach ($d in $bad) {
            Write-StatusLine ('{0}  [{1}]  {2}' -f $d.FriendlyName, $d.Class, $d.Status) 'WARN'
            Write-Host ('           {0}' -f $d.InstanceId) -ForegroundColor DarkGray
        }
    }
    Track-Action 'Problem devices'
}

function Diag-RecentUpdates {
    Write-SectionLabel 'Recently installed updates'
    Write-Host ''
    Get-HotFix -ErrorAction SilentlyContinue | Where-Object InstalledOn |
        Sort-Object InstalledOn -Descending | Select-Object -First 15 |
        ForEach-Object { Write-Host ('  {0}  {1,-12} {2}' -f $_.InstalledOn.ToString('yyyy-MM-dd'), $_.HotFixID, $_.Description) -ForegroundColor Gray }
    Track-Action 'Recent updates'
}

function Diag-TopConsumers {
    Write-SectionLabel 'Top CPU (sampled over 1 second)'
    Write-Host ''
    try {
        $cores = [Environment]::ProcessorCount
        $samples = (Get-Counter '\Process(*)\% Processor Time' -ErrorAction Stop).CounterSamples |
            Where-Object { $_.InstanceName -notin @('_total', 'idle') } |
            Sort-Object CookedValue -Descending | Select-Object -First 8
        foreach ($s in $samples) {
            Write-Host ('  {0,-32} {1,6:N1} %' -f $s.InstanceName, ($s.CookedValue / $cores)) -ForegroundColor Gray
        }
    } catch {
        Get-Process | Sort-Object CPU -Descending | Select-Object -First 8 |
            ForEach-Object { Write-Host ('  {0,-32} {1,8:N1} s total' -f $_.ProcessName, $_.CPU) -ForegroundColor Gray }
    }
    Write-SectionLabel 'Top memory'
    Write-Host ''
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 8 |
        ForEach-Object { Write-Host ('  {0,-32} {1,10}' -f $_.ProcessName, (Format-Bytes $_.WorkingSet64)) -ForegroundColor Gray }
    Track-Action 'Top consumers'
}

function Diag-License {
    Write-SectionLabel 'Windows license'
    Write-Host ''
    try {
        $svc = Get-CimInstance SoftwareLicensingService -ErrorAction Stop
        $oem = $svc.OA3xOriginalProductKey
        Write-KeyValue 'Firmware (OEM) key' $(if ($oem) { $oem } else { 'None embedded in firmware' })
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'" -ErrorAction Stop | Select-Object -First 1
        if ($lic) {
            $states = @{ 0 = 'Unlicensed'; 1 = 'Licensed'; 2 = 'OOB grace'; 3 = 'OOT grace'; 4 = 'Non-genuine grace'; 5 = 'Notification'; 6 = 'Extended grace' }
            Write-KeyValue 'Edition' $lic.Name
            Write-KeyValue 'Channel' $lic.ProductKeyChannel
            Write-KeyValue 'Partial key' ('XXXXX-XXXXX-XXXXX-XXXXX-' + $lic.PartialProductKey)
            Write-KeyValue 'Status' $states[[int]$lic.LicenseStatus] -ValueColor $(if ($lic.LicenseStatus -eq 1) { 'Green' } else { 'Yellow' })
        }
    } catch { Write-StatusLine 'Licensing service query failed' 'WARN' }
    Track-Action 'License info'
}

function Diag-NetThroughput {
    Write-SectionLabel 'Network throughput (5 second sample)'
    Write-Host ''
    $a = @{}
    Get-NetAdapterStatistics -ErrorAction SilentlyContinue | ForEach-Object { $a[$_.Name] = $_ }
    Start-Sleep -Seconds 5
    Get-NetAdapterStatistics -ErrorAction SilentlyContinue | ForEach-Object {
        if ($a.ContainsKey($_.Name)) {
            $rx = ($_.ReceivedBytes - $a[$_.Name].ReceivedBytes) / 5
            $tx = ($_.SentBytes - $a[$_.Name].SentBytes) / 5
            Write-Host ('  {0,-30} down {1,10}/s ({2,7:N2} Mbps)   up {3,10}/s ({4,7:N2} Mbps)' -f $_.Name, (Format-Bytes $rx), ($rx * 8 / 1MB), (Format-Bytes $tx), ($tx * 8 / 1MB)) -ForegroundColor Gray
        }
    }
    Track-Action 'Network throughput'
}

# ---------------------------------------------------------------------------
# Health score
# ---------------------------------------------------------------------------

function Get-HealthScore {
    $score = 100
    $items = New-Object System.Collections.ArrayList
    function Add-HealthItem($status, $msg, $penalty) {
        $null = $items.Add([PSCustomObject]@{ Status = $status; Message = $msg })
        return $penalty
    }

    $sys = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if ($sys -and $sys.Size -gt 0) {
        $freePct = ($sys.FreeSpace / $sys.Size) * 100
        if ($freePct -lt 10) { $score -= Add-HealthItem 'ERROR' ('System drive {0:N0}% free' -f $freePct) 15 }
        elseif ($freePct -lt 20) { $score -= Add-HealthItem 'WARN' ('System drive {0:N0}% free' -f $freePct) 5 }
        else { $null = Add-HealthItem 'OK' ('System drive {0:N0}% free' -f $freePct) 0 }
    }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) {
        $ramPct = (($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize) * 100
        if ($ramPct -gt 90) { $score -= Add-HealthItem 'WARN' ('Memory {0:N0}% used' -f $ramPct) 10 } else { $null = Add-HealthItem 'OK' ('Memory {0:N0}% used' -f $ramPct) 0 }
        $up = ((Get-Date) - $os.LastBootUpTime).Days
        if ($up -gt 14) { $score -= Add-HealthItem 'WARN' "Uptime $up days (reboot recommended)" 5 } else { $null = Add-HealthItem 'OK' "Uptime $up days" 0 }
    }
    $pr = Test-PendingReboot
    if ($pr.Count -gt 0) { $score -= Add-HealthItem 'WARN' 'Reboot pending' 5 } else { $null = Add-HealthItem 'OK' 'No reboot pending' 0 }

    $crashes = 0
    try { $crashes = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 41, 6008; StartTime = (Get-Date).AddDays(-7) } -ErrorAction Stop).Count } catch {}
    if ($crashes -gt 0) { $score -= Add-HealthItem 'ERROR' "$crashes unexpected shutdown(s) in 7 days" 15 } else { $null = Add-HealthItem 'OK' 'No unexpected shutdowns in 7 days' 0 }

    $bad = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Error' -and $_.Present }).Count
    if ($bad -gt 0) { $score -= Add-HealthItem 'WARN' "$bad device(s) in error state" 5 } else { $null = Add-HealthItem 'OK' 'No device errors' 0 }

    $disksBad = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.HealthStatus -ne 'Healthy' }).Count
    if ($disksBad -gt 0) { $score -= Add-HealthItem 'ERROR' "$disksBad disk(s) not healthy" 20 } else { $null = Add-HealthItem 'OK' 'Disks healthy' 0 }

    $fwOff = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue | Where-Object { -not $_.Enabled }).Count
    if ($fwOff -gt 0) { $score -= Add-HealthItem 'ERROR' 'Firewall disabled on a profile' 10 } else { $null = Add-HealthItem 'OK' 'Firewall enabled' 0 }

    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $mp.RealTimeProtectionEnabled) { $score -= Add-HealthItem 'ERROR' 'Defender real-time protection off' 10 }
        else { $null = Add-HealthItem 'OK' 'Defender real-time protection on' 0 }
    } catch { $null = Add-HealthItem 'INFO' 'Defender status unavailable (third-party AV?)' 0 }

    $net = Get-ConnectivityStatus -Force
    if ($net.State -ne 'Online') { $score -= Add-HealthItem 'WARN' ("Internet: {0} {1}" -f $net.State, $net.Reason) 5 } else { $null = Add-HealthItem 'OK' 'Internet reachable' 0 }

    return [PSCustomObject]@{ Score = [Math]::Max(0, $score); Items = $items }
}

function Diag-HealthScore {
    Write-SectionLabel 'Quick health score'
    Write-Host ''
    $h = Get-HealthScore
    foreach ($i in $h.Items) { Write-StatusLine $i.Message $i.Status }
    Write-Host ''
    Write-Host '  Score  ' -NoNewline -ForegroundColor White
    Write-Bar -Percent $h.Score -Width 30 -Warn 101 -Crit 101
    $grade = if ($h.Score -ge 90) { 'Excellent' } elseif ($h.Score -ge 75) { 'Good' } elseif ($h.Score -ge 50) { 'Needs attention' } else { 'Poor' }
    Write-Host ("   $grade") -ForegroundColor $(if ($h.Score -ge 75) { 'Green' } elseif ($h.Score -ge 50) { 'Yellow' } else { 'Red' })
    Track-Action "Health score: $($h.Score)"
}

# ---------------------------------------------------------------------------
# HTML report
# ---------------------------------------------------------------------------

function ConvertTo-HtmlSafe {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function New-HtmlSystemReport {
    param([string]$OutDir)
    if (-not $OutDir) { $OutDir = Get-OutputFolder }
    $out = Join-Path $OutDir ('99SAK_report_{0}_{1}.html' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    Write-StatusLine 'Collecting hardware inventory' 'STEP'
    $inv = Get-HardwareInventory
    Write-StatusLine 'Computing health score' 'STEP'
    $h = Get-HealthScore
    Write-StatusLine 'Collecting disks, network, software, events' 'STEP'
    $disks = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction SilentlyContinue
    $phys  = Get-PhysicalDisk -ErrorAction SilentlyContinue
    $nics  = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4Address }
    $progs = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*') |
             ForEach-Object { Get-ItemProperty $_ -ErrorAction SilentlyContinue } |
             Where-Object { $_.DisplayName } | Sort-Object DisplayName -Unique
    $events = @()
    try { $events = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 25 -ErrorAction Stop } catch {}
    $hotfix = Get-HotFix -ErrorAction SilentlyContinue | Where-Object InstalledOn | Sort-Object InstalledOn -Descending | Select-Object -First 10

    $sb = New-Object System.Text.StringBuilder
    $null = $sb.Append(@"
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>99SAK report - $(ConvertTo-HtmlSafe $env:COMPUTERNAME)</title>
<style>
:root{--bg:#0f1419;--card:#171d24;--text:#d8dee6;--muted:#8a96a3;--line:#26303b;--ok:#3fb950;--warn:#d29922;--err:#f85149;--accent:#39c5cf}
@media (prefers-color-scheme: light){:root{--bg:#f6f8fa;--card:#fff;--text:#1f2328;--muted:#59636e;--line:#d0d7de;--accent:#0969da}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:14px/1.5 system-ui,Segoe UI,sans-serif}
main{max-width:1100px;margin:0 auto;padding:24px 16px}h1{margin:0;font-size:22px}h2{font-size:15px;text-transform:uppercase;letter-spacing:.06em;color:var(--accent);margin:28px 0 8px}
.sub{color:var(--muted)}.card{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:12px 16px;overflow-x:auto}
table{border-collapse:collapse;width:100%}td,th{padding:6px 8px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}th{color:var(--muted);font-weight:600}
.OK{color:var(--ok)}.WARN{color:var(--warn)}.ERROR{color:var(--err)}.INFO{color:var(--muted)}
.score{font-size:40px;font-weight:700}.bar{height:8px;background:var(--line);border-radius:4px;overflow:hidden}.bar>span{display:block;height:100%;background:var(--accent)}
footer{margin-top:32px;color:var(--muted);font-size:12px}
</style></head><body><main>
<h1>System report: $(ConvertTo-HtmlSafe $env:COMPUTERNAME)</h1>
<div class="sub">Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm') by 99SAK v$(Get-UIVersion) as $(ConvertTo-HtmlSafe $env:USERNAME)</div>
<h2>Health</h2><div class="card"><div class="score">$($h.Score)/100</div><table>
"@)
    foreach ($i in $h.Items) { $null = $sb.Append("<tr><td class=`"$($i.Status)`">$($i.Status)</td><td>$(ConvertTo-HtmlSafe $i.Message)</td></tr>") }
    $null = $sb.Append('</table></div><h2>Hardware</h2><div class="card"><table>')
    foreach ($k in $inv.Keys) { $null = $sb.Append("<tr><th>$(ConvertTo-HtmlSafe $k)</th><td>$(ConvertTo-HtmlSafe ([string]$inv[$k]))</td></tr>") }
    $null = $sb.Append('</table></div><h2>Volumes</h2><div class="card"><table><tr><th>Drive</th><th>Label</th><th>Size</th><th>Free</th><th>Used</th></tr>')
    foreach ($d in $disks) {
        if ($d.Size -gt 0) {
            $p = [Math]::Round((($d.Size - $d.FreeSpace) / $d.Size) * 100)
            $null = $sb.Append("<tr><td>$($d.DeviceID)</td><td>$(ConvertTo-HtmlSafe $d.VolumeName)</td><td>$('{0:N0}' -f ($d.Size/1GB)) GB</td><td>$('{0:N0}' -f ($d.FreeSpace/1GB)) GB</td><td><div class=`"bar`"><span style=`"width:$p%`"></span></div>$p%</td></tr>")
        }
    }
    $null = $sb.Append('</table></div><h2>Physical disks</h2><div class="card"><table><tr><th>Disk</th><th>Type</th><th>Bus</th><th>Size</th><th>Health</th></tr>')
    foreach ($d in $phys) {
        $cls = if ($d.HealthStatus -eq 'Healthy') { 'OK' } else { 'ERROR' }
        $null = $sb.Append("<tr><td>$(ConvertTo-HtmlSafe $d.FriendlyName)</td><td>$($d.MediaType)</td><td>$($d.BusType)</td><td>$('{0:N0}' -f ($d.Size/1GB)) GB</td><td class=`"$cls`">$($d.HealthStatus)</td></tr>")
    }
    $null = $sb.Append('</table></div><h2>Network</h2><div class="card"><table><tr><th>Interface</th><th>IPv4</th><th>Gateway</th><th>DNS</th></tr>')
    foreach ($n in $nics) {
        $null = $sb.Append("<tr><td>$(ConvertTo-HtmlSafe $n.InterfaceAlias)</td><td>$(($n.IPv4Address | ForEach-Object IPAddress) -join ', ')</td><td>$(($n.IPv4DefaultGateway | ForEach-Object NextHop) -join ', ')</td><td>$(($n.DNSServer | Where-Object AddressFamily -eq 2 | ForEach-Object { $_.ServerAddresses }) -join ', ')</td></tr>")
    }
    $null = $sb.Append('</table></div><h2>Recent critical and error events (7 days)</h2><div class="card"><table><tr><th>Time</th><th>Source</th><th>ID</th><th>Message</th></tr>')
    foreach ($e in $events) {
        $msg = if ($e.Message) { $e.Message.Split("`n")[0] } else { '' }
        $null = $sb.Append("<tr><td>$($e.TimeCreated.ToString('yyyy-MM-dd HH:mm'))</td><td>$(ConvertTo-HtmlSafe $e.ProviderName)</td><td>$($e.Id)</td><td>$(ConvertTo-HtmlSafe $msg)</td></tr>")
    }
    $null = $sb.Append('</table></div><h2>Recent updates</h2><div class="card"><table>')
    foreach ($u in $hotfix) { $null = $sb.Append("<tr><td>$($u.InstalledOn.ToString('yyyy-MM-dd'))</td><td>$($u.HotFixID)</td><td>$(ConvertTo-HtmlSafe $u.Description)</td></tr>") }
    $null = $sb.Append("</table></div><h2>Installed software ($(@($progs).Count))</h2><div class=`"card`"><table><tr><th>Name</th><th>Version</th><th>Publisher</th></tr>")
    foreach ($p in $progs) { $null = $sb.Append("<tr><td>$(ConvertTo-HtmlSafe $p.DisplayName)</td><td>$(ConvertTo-HtmlSafe $p.DisplayVersion)</td><td>$(ConvertTo-HtmlSafe $p.Publisher)</td></tr>") }
    $null = $sb.Append('</table></div><footer>99SAK - Swiss Army Knife for IT. Developed by Salah Eddine Medkour (salaheddinemedkour.me).</footer></main></body></html>')

    [System.IO.File]::WriteAllText($out, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    return $out
}

function Diag-HtmlReport {
    Write-SectionLabel 'Full HTML system report'
    Write-Host ''
    $out = New-HtmlSystemReport
    Write-StatusLine "Report saved: $out" 'OK'
    if (Read-YesNo 'Open it now?' $true) { Start-Process $out }
    Track-Action "HTML report: $out"
}

Export-ModuleMember -Function *
