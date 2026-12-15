<#
.SYNOPSIS
    UI.psm1 - Console rendering helpers for 99SAK v3.
    Header with live status bar, grouped menus, key hints, input with Boss Key.
#>

# ---------------------------------------------------------------------------
# Context and theme
# ---------------------------------------------------------------------------

$script:UIVersion   = '3.0.0'
$script:StatsCache  = $null
$script:StatsTime   = [datetime]::MinValue
$script:KeySequence = New-Object System.Collections.ArrayList

$script:Theme = @{
    Accent = [ConsoleColor]::Cyan
    Key    = [ConsoleColor]::Yellow
    Text   = [ConsoleColor]::Gray
    Muted  = [ConsoleColor]::DarkGray
    Strong = [ConsoleColor]::White
    Ok     = [ConsoleColor]::Green
    Warn   = [ConsoleColor]::Yellow
    Err    = [ConsoleColor]::Red
    Badge  = [ConsoleColor]::DarkCyan
}

function Initialize-UI {
    param([string]$Version = '3.0.0')
    $script:UIVersion = $Version
    try {
        $Host.UI.RawUI.WindowTitle = "99SAK $Version - Swiss Army Knife for IT"
    } catch {}
}

function Get-UIVersion { return $script:UIVersion }

# ---------------------------------------------------------------------------
# Layout helpers
# ---------------------------------------------------------------------------

function Get-ConsoleWidth {
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        if ($w -and $w -gt 20) { return [Math]::Min($w - 1, 118) }
    } catch {}
    return 80
}

function Write-Divider {
    param(
        [string]$Char        = '-',
        [ConsoleColor]$Color = [ConsoleColor]::DarkGray
    )
    Write-Host (' ' + ($Char * ((Get-ConsoleWidth) - 1))) -ForegroundColor $Color
}

function Write-SectionLabel {
    param([string]$Label)
    Write-Host ''
    Write-Host ('  ' + $Label.ToUpper()) -ForegroundColor $script:Theme.Accent
}

function Write-Option {
    param(
        [string]$Key,
        [string]$Description,
        [ConsoleColor]$KeyColor  = [ConsoleColor]::Yellow,
        [ConsoleColor]$DescColor = [ConsoleColor]::Gray,
        [string]$Badge           = '',
        [int]$KeyWidth           = 3
    )
    Write-Host '  [' -NoNewline -ForegroundColor DarkGray
    Write-Host ($Key.PadLeft($KeyWidth)) -NoNewline -ForegroundColor $KeyColor
    Write-Host '] ' -NoNewline -ForegroundColor DarkGray
    Write-Host $Description -NoNewline -ForegroundColor $DescColor
    if ($Badge) {
        Write-Host ("  $Badge") -ForegroundColor $script:Theme.Badge
    } else {
        Write-Host ''
    }
}

function Write-OptionColumns {
    <#
        Renders a list of @{ Key; Desc; Badge } items in two columns when the
        console is wide enough, otherwise one column.
    #>
    param([object[]]$Items, [int]$ColWidth = 54)
    $width = Get-ConsoleWidth
    if ($width -lt ($ColWidth * 2 + 4) -or $Items.Count -lt 6) {
        foreach ($it in $Items) { Write-Option -Key $it.Key -Description $it.Desc -Badge $it.Badge }
        return
    }
    $half = [Math]::Ceiling($Items.Count / 2)
    for ($i = 0; $i -lt $half; $i++) {
        $left  = $Items[$i]
        $right = if (($i + $half) -lt $Items.Count) { $Items[$i + $half] } else { $null }
        Write-ColumnCell -Item $left -Width $ColWidth
        if ($right) { Write-ColumnCell -Item $right -Width $ColWidth }
        Write-Host ''
    }
}

function Write-ColumnCell {
    param($Item, [int]$Width)
    $desc = $Item.Desc
    $badge = if ($Item.Badge) { ' ' + $Item.Badge } else { '' }
    $room = $Width - 9 - $badge.Length
    if ($desc.Length -gt $room) { $desc = $desc.Substring(0, [Math]::Max(1, $room - 1)) + '.' }
    $keyColor = if ($Item.KeyColor) { $Item.KeyColor } else { $script:Theme.Key }
    Write-Host '  [' -NoNewline -ForegroundColor DarkGray
    Write-Host ($Item.Key.PadLeft(3)) -NoNewline -ForegroundColor $keyColor
    Write-Host '] ' -NoNewline -ForegroundColor DarkGray
    Write-Host $desc -NoNewline -ForegroundColor $script:Theme.Text
    Write-Host $badge -NoNewline -ForegroundColor $script:Theme.Badge
    $used = 8 + $desc.Length + $badge.Length
    if ($used -lt $Width) { Write-Host (' ' * ($Width - $used)) -NoNewline }
}

function Write-StatusLine {
    param(
        [string]$Message,
        [ValidateSet('OK','WARN','ERROR','INFO','STEP')]
        [string]$Status = 'INFO'
    )
    $tag = switch ($Status) {
        'OK'    { ' OK  ' }
        'WARN'  { 'WARN ' }
        'ERROR' { 'FAIL ' }
        'INFO'  { 'INFO ' }
        'STEP'  { ' ... ' }
    }
    $color = switch ($Status) {
        'OK'    { [ConsoleColor]::Green    }
        'WARN'  { [ConsoleColor]::Yellow   }
        'ERROR' { [ConsoleColor]::Red      }
        'INFO'  { [ConsoleColor]::Cyan     }
        'STEP'  { [ConsoleColor]::DarkGray }
    }
    Write-Host '  [' -NoNewline -ForegroundColor DarkGray
    Write-Host $tag  -NoNewline -ForegroundColor $color
    Write-Host '] ' -NoNewline -ForegroundColor DarkGray
    Write-Host $Message -ForegroundColor Gray
}

function Write-KeyValue {
    param([string]$Key, [string]$Value, [int]$KeyWidth = 22, [ConsoleColor]$ValueColor = [ConsoleColor]::Gray)
    Write-Host ('  ' + $Key.PadRight($KeyWidth)) -NoNewline -ForegroundColor DarkGray
    Write-Host $Value -ForegroundColor $ValueColor
}

function Get-LevelColor {
    param([double]$Percent, [double]$Warn = 70, [double]$Crit = 90)
    if ($Percent -ge $Crit) { return [ConsoleColor]::Red }
    if ($Percent -ge $Warn) { return [ConsoleColor]::Yellow }
    return [ConsoleColor]::Green
}

function Write-Bar {
    <#
        Writes "[#######---]  70%" inline (no newline) colored by threshold.
    #>
    param([double]$Percent, [int]$Width = 10, [double]$Warn = 70, [double]$Crit = 90, [switch]$NewLine)
    if ($Percent -lt 0) { $Percent = 0 }
    if ($Percent -gt 100) { $Percent = 100 }
    $filled = [int][Math]::Round($Percent / 100 * $Width)
    $color  = Get-LevelColor -Percent $Percent -Warn $Warn -Crit $Crit
    Write-Host '[' -NoNewline -ForegroundColor DarkGray
    Write-Host ('#' * $filled) -NoNewline -ForegroundColor $color
    Write-Host ('-' * ($Width - $filled)) -NoNewline -ForegroundColor DarkGray
    Write-Host ']' -NoNewline -ForegroundColor DarkGray
    Write-Host (' {0,3}%' -f [int]$Percent) -NoNewline -ForegroundColor $color
    if ($NewLine) { Write-Host '' }
}

function Write-Chip {
    param([string]$Text, [ConsoleColor]$Color)
    Write-Host ' [' -NoNewline -ForegroundColor DarkGray
    Write-Host $Text -NoNewline -ForegroundColor $Color
    Write-Host ']' -NoNewline -ForegroundColor DarkGray
}

# ---------------------------------------------------------------------------
# Header stats (cached so redraws stay fast)
# ---------------------------------------------------------------------------

function Get-HeaderStats {
    param([int]$MaxAgeSeconds = 20, [switch]$Force)
    $age = ((Get-Date) - $script:StatsTime).TotalSeconds
    if (-not $Force -and $script:StatsCache -and $age -lt $MaxAgeSeconds) { return $script:StatsCache }

    $s = [ordered]@{
        OS = 'Unknown'; Uptime = 'N/A'; IP = 'N/A'
        Cpu = 0; Ram = 0; RamText = ''; Disk = 0; DiskText = ''
    }
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $s.OS = ($os.Caption -replace 'Microsoft Windows ', 'Windows ')
        try {
            $disp = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).DisplayVersion
            if ($disp) { $s.OS = "$($s.OS) $disp" }
        } catch {}
        $span = (Get-Date) - $os.LastBootUpTime
        $s.Uptime = '{0}d {1}h {2}m' -f $span.Days, $span.Hours, $span.Minutes
        $total = [double]$os.TotalVisibleMemorySize
        $free  = [double]$os.FreePhysicalMemory
        if ($total -gt 0) {
            $s.Ram = [Math]::Round((($total - $free) / $total) * 100)
            $s.RamText = '{0:N1}/{1:N1} GB' -f (($total - $free) / 1MB), ($total / 1MB)
        }
    } catch {}
    try {
        $load = (Get-CimInstance Win32_Processor -ErrorAction Stop | Measure-Object -Property LoadPercentage -Average).Average
        if ($null -ne $load) { $s.Cpu = [Math]::Round($load) }
    } catch {}
    try {
        $sys = $env:SystemDrive
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sys'" -ErrorAction Stop
        if ($d.Size -gt 0) {
            $s.Disk = [Math]::Round((($d.Size - $d.FreeSpace) / $d.Size) * 100)
            $s.DiskText = '{0:N0} GB free' -f ($d.FreeSpace / 1GB)
        }
    } catch {}
    try {
        $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
              Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } |
              Sort-Object InterfaceMetric | Select-Object -First 1 -ExpandProperty IPAddress
        if ($ip) { $s.IP = $ip }
    } catch {}

    $script:StatsCache = $s
    $script:StatsTime  = Get-Date
    return $s
}

function Reset-HeaderStats { $script:StatsTime = [datetime]::MinValue }

# ---------------------------------------------------------------------------
# Header renderers
# ---------------------------------------------------------------------------

function Show-Header {
    param([string[]]$Breadcrumbs = @())
    Clear-Host
    $s = Get-HeaderStats

    $admin = $false
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $admin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {}

    $net = $null
    if (Get-Command Get-ConnectivityStatus -ErrorAction SilentlyContinue) {
        try { $net = Get-ConnectivityStatus } catch {}
    }

    Write-Host ''
    Write-Host ' 99SAK ' -NoNewline -ForegroundColor Black -BackgroundColor Cyan
    Write-Host (' v{0}  Swiss Army Knife for IT' -f $script:UIVersion) -NoNewline -ForegroundColor Cyan
    if ($admin) { Write-Chip 'ADMIN' Green } else { Write-Chip 'STANDARD USER' Yellow }
    if ($net) {
        switch ($net.State) {
            'Online'  { Write-Chip ('ONLINE {0}' -f $(if ($net.LatencyMs -ge 0) { "$($net.LatencyMs)ms" } else { '' })).Trim() Green }
            'Limited' { Write-Chip ('LIMITED: {0}' -f $net.Reason) Yellow }
            default   { Write-Chip 'OFFLINE' Red }
        }
    }
    $egg = $null
    if (Get-Command Get-DateGreeting -ErrorAction SilentlyContinue) { $egg = Get-DateGreeting }
    if ($egg) { Write-Host ('  ' + $egg) -NoNewline -ForegroundColor Magenta }
    Write-Host ''
    Write-Divider

    $c1 = 30
    Write-Host '  Host   ' -NoNewline -ForegroundColor DarkGray
    Write-Host (([string]$env:COMPUTERNAME).PadRight($c1)) -NoNewline -ForegroundColor Green
    Write-Host 'OS     ' -NoNewline -ForegroundColor DarkGray
    Write-Host $s.OS -ForegroundColor Green

    Write-Host '  User   ' -NoNewline -ForegroundColor DarkGray
    Write-Host (([string]$env:USERNAME).PadRight($c1)) -NoNewline -ForegroundColor Green
    Write-Host 'Uptime ' -NoNewline -ForegroundColor DarkGray
    Write-Host ('{0,-14}' -f $s.Uptime) -NoNewline -ForegroundColor Green
    Write-Host 'IP ' -NoNewline -ForegroundColor DarkGray
    Write-Host $s.IP -ForegroundColor Green

    Write-Host '  CPU    ' -NoNewline -ForegroundColor DarkGray
    Write-Bar -Percent $s.Cpu
    Write-Host '        RAM    ' -NoNewline -ForegroundColor DarkGray
    Write-Bar -Percent $s.Ram -Warn 80 -Crit 92
    Write-Host ('  {0,-15}' -f $s.RamText) -NoNewline -ForegroundColor DarkGray
    Write-Host ('{0} ' -f $env:SystemDrive) -NoNewline -ForegroundColor DarkGray
    Write-Bar -Percent $s.Disk -Warn 80 -Crit 92
    Write-Host ('  {0}' -f $s.DiskText) -ForegroundColor DarkGray
    Write-Divider

    if ($Breadcrumbs.Count -gt 0) {
        Write-Host ('  ' + ($Breadcrumbs -join '  >  ')) -ForegroundColor DarkGray
        Write-Divider
    }
}

function Show-MiniHeader {
    param([string[]]$Breadcrumbs = @())
    Clear-Host
    Write-Host ''
    Write-Host ' 99SAK ' -NoNewline -ForegroundColor Black -BackgroundColor Cyan
    Write-Host (' v{0}' -f $script:UIVersion) -NoNewline -ForegroundColor Cyan
    if ($Breadcrumbs.Count -gt 0) {
        Write-Host '   ' -NoNewline
        Write-Host ($Breadcrumbs -join '  >  ') -NoNewline -ForegroundColor Gray
    }
    if (Get-Command Get-ConnectivityStatus -ErrorAction SilentlyContinue) {
        try {
            $net = Get-ConnectivityStatus
            switch ($net.State) {
                'Online'  { Write-Chip 'ONLINE' Green }
                'Limited' { Write-Chip 'LIMITED' Yellow }
                default   { Write-Chip 'OFFLINE' Red }
            }
        } catch {}
    }
    Write-Host ''
    Write-Divider
}

function Write-KeyHints {
    param([string[]]$Hints)
    Write-Divider
    Write-Host '  ' -NoNewline
    foreach ($h in $Hints) {
        $parts = $h -split ' ', 2
        Write-Host $parts[0] -NoNewline -ForegroundColor Yellow
        if ($parts.Count -gt 1) { Write-Host (' ' + $parts[1]) -NoNewline -ForegroundColor DarkGray }
        Write-Host '   ' -NoNewline
    }
    Write-Host ''
}

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

$script:Konami = @('UpArrow','UpArrow','DownArrow','DownArrow','LeftArrow','RightArrow','LeftArrow','RightArrow','B','A')

function Test-KonamiSequence {
    param([string]$KeyName)
    $null = $script:KeySequence.Add($KeyName)
    while ($script:KeySequence.Count -gt $script:Konami.Count) { $script:KeySequence.RemoveAt(0) }
    if ($script:KeySequence.Count -ne $script:Konami.Count) { return $false }
    for ($i = 0; $i -lt $script:Konami.Count; $i++) {
        if ($script:KeySequence[$i] -ne $script:Konami[$i]) { return $false }
    }
    $script:KeySequence.Clear()
    return $true
}

function Read-InputWithBossKey {
    <#
        Line input that honours:
          Ctrl+B  exit immediately (Boss Key)
          Esc     cancel (returns empty string)
          F1      returns '?'
          Konami  returns '::KONAMI::'
    #>
    param([string]$Prompt = '')
    if ($Prompt) {
        Write-Host "  $Prompt" -NoNewline -ForegroundColor DarkGray
        Write-Host ' > ' -NoNewline -ForegroundColor Cyan
    }
    try {
        $sb = New-Object System.Text.StringBuilder
        while ($true) {
            $key = [System.Console]::ReadKey($true)
            if (($key.Modifiers -band [ConsoleModifiers]::Control) -and ($key.Key -eq [ConsoleKey]::B)) {
                Write-Host ''
                Write-Host '  Boss Key. Bye.' -ForegroundColor DarkGray
                exit
            }
            if (Test-KonamiSequence -KeyName ([string]$key.Key)) {
                Write-Host ''
                return '::KONAMI::'
            }
            switch ($key.Key) {
                'Enter' {
                    Write-Host ''
                    return $sb.ToString().Trim()
                }
                'Backspace' {
                    if ($sb.Length -gt 0) {
                        $null = $sb.Remove($sb.Length - 1, 1)
                        Write-Host "`b `b" -NoNewline
                    }
                }
                'Escape' {
                    Write-Host ''
                    return ''
                }
                'F1' {
                    Write-Host ''
                    return '?'
                }
                default {
                    if ($key.KeyChar -ne [char]0 -and -not [char]::IsControl($key.KeyChar)) {
                        $null = $sb.Append($key.KeyChar)
                        Write-Host $key.KeyChar -NoNewline
                    }
                }
            }
        }
    } catch {
        # Non-interactive host (ISE, redirected input): fall back to Read-Host
        return (Read-Host $Prompt)
    }
}

function Read-YesNo {
    param([string]$Prompt, [bool]$Default = $false)
    $suffix = if ($Default) { '(Y/n)' } else { '(y/N)' }
    $a = Read-InputWithBossKey "$Prompt $suffix"
    if (-not $a) { return $Default }
    return ($a.Trim().ToUpper() -in @('Y', 'YES'))
}

# ---------------------------------------------------------------------------
# Prompts
# ---------------------------------------------------------------------------

function Confirm-Action {
    param([string]$Message = 'This action may modify system state.')
    Write-Host ''
    Write-Host '  ! ' -NoNewline -ForegroundColor Yellow
    Write-Host $Message -ForegroundColor Yellow
    $ans = Read-InputWithBossKey 'Type YES to confirm'
    if ($ans -ceq 'YES' -or $ans -ceq 'yes') { return $true }
    Write-Host '  Cancelled.' -ForegroundColor DarkGray
    return $false
}

function Pause-ForUser {
    param([string]$Message = 'Press Enter to continue')
    Write-Host ''
    $null = Read-InputWithBossKey $Message
}

# ---------------------------------------------------------------------------
# Workflow helpers
# ---------------------------------------------------------------------------

function Show-WorkflowBanner {
    param([string]$Title, [string]$Subtitle = '')
    Write-Host ''
    Write-Divider -Char '='
    Write-Host ('  ' + $Title.ToUpper()) -ForegroundColor Cyan
    if ($Subtitle) { Write-Host ('  ' + $Subtitle) -ForegroundColor DarkGray }
    Write-Divider -Char '='
    Write-Host ''
}

function Show-WorkflowStep {
    param([int]$Step, [int]$Total, [string]$Name)
    Write-Host ''
    Write-Host ('  [ {0}/{1} ]  {2}' -f $Step, $Total, $Name) -ForegroundColor White
    Write-Divider -Char '-'
}

function Show-WorkflowReport {
    param([System.Collections.ArrayList]$Results)
    Write-Host ''
    Write-Divider
    Write-Host '  Workflow Report' -ForegroundColor Cyan
    Write-Divider
    foreach ($r in $Results) { Write-StatusLine -Message $r.Message -Status $r.Status }
    Write-Divider
}

Export-ModuleMember -Function *
