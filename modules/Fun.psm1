<#
.SYNOPSIS
    Fun.psm1 - Easter eggs for 99SAK v3. Harmless by design: nothing in
    this module changes system state. Not documented on purpose.
#>

$script:Unlocked = New-Object System.Collections.ArrayList
$script:Visited  = @{}

# ---------------------------------------------------------------------------
# Date-based greetings (shown in the header)
# ---------------------------------------------------------------------------

function Get-DateGreeting {
    param([datetime]$Date = (Get-Date))
    $m = $Date.Month; $d = $Date.Day
    if ($m -eq 1 -and $d -eq 1) { return 'Happy New Year. Remember to update the license expiry spreadsheet.' }
    if ($m -eq 3 -and $d -eq 14) { return 'Pi Day: 3.14159 tools and counting.' }
    if ($m -eq 3 -and $d -eq 31) { return 'World Backup Day. When did you last test a restore?' }
    if ($m -eq 4 -and $d -eq 1) { return 'April 1st: all fixes today are 100% real. Probably.' }
    if ($m -eq 5 -and $d -eq 4) { return 'May the --force be with you.' }
    if ($m -eq 10 -and $d -eq 31) { return 'Boo. 3 zombie processes detected (not really).' }
    if ($m -eq 12 -and $d -ge 24 -and $d -le 26) { return 'Season''s greetings. Change freeze is in effect.' }
    if ($Date.DayOfYear -eq 256) { return 'Day 256: Happy Programmers'' Day.' }
    if ($Date.DayOfWeek -eq 'Friday' -and $d -eq 13) { return 'Friday the 13th. No deploys today.' }
    if ($m -eq 7 -and $Date.DayOfWeek -eq 'Friday' -and $d -gt 24) { return 'Last Friday of July: Happy SysAdmin Day. You earned it.' }
    return $null
}

# ---------------------------------------------------------------------------
# Achievements
# ---------------------------------------------------------------------------

function Show-Achievement {
    param([string]$Title, [string]$Text)
    if ($script:Unlocked -contains $Title) { return }
    $null = $script:Unlocked.Add($Title)
    Write-Host ''
    Write-Host '  +---------------------------------------------+' -ForegroundColor Magenta
    Write-Host ('  | ACHIEVEMENT UNLOCKED: {0,-22}|' -f $Title) -ForegroundColor Magenta
    Write-Host ('  | {0,-44}|' -f $Text) -ForegroundColor DarkMagenta
    Write-Host '  +---------------------------------------------+' -ForegroundColor Magenta
    try { Log-Event "Achievement: $Title" 'DEBUG' } catch {}
}

function Test-Achievements {
    param([int]$Actions, [string]$Category)
    if ($Category) { $script:Visited[$Category] = $true }
    switch ($Actions) {
        1  { Show-Achievement 'First Blood'     'Ran your first command.' }
        10 { Show-Achievement 'Power User'      'Ten commands in one session.' }
        25 { Show-Achievement 'Sysadmin Mode'   'Twenty-five commands. Coffee break?' }
        50 { Show-Achievement 'Do You Sleep?'   'Fifty commands. The servers fear you.' }
    }
    if ($script:Visited.Count -ge 9) { Show-Achievement 'Cartographer' 'Visited every category.' }
    $h = (Get-Date).Hour
    if ($h -ge 0 -and $h -lt 5) { Show-Achievement 'Night Owl' 'Fixing things between midnight and 5 AM.' }
}

function Get-AchievementList { return $script:Unlocked }

# ---------------------------------------------------------------------------
# Quotes and excuses
# ---------------------------------------------------------------------------

$script:Quotes = @(
    'There is no place like 127.0.0.1.'
    'It is always DNS. Even when it is not, check DNS.'
    'Have you tried turning it off and on again?'
    'Two hard problems: cache invalidation, naming things, and off-by-one errors.'
    'Works on my machine. Shipping my machine.'
    'The S in IoT stands for Security.'
    'A backup you have not restored is a rumor.'
    'Read-only Friday. Write-only Monday.'
    'sudo make me a sandwich.'
    'Ticket closed: user found the power button.'
    'Uptime is a vanity metric. Patch your servers.'
    'Every "temporary fix" has a five year warranty.'
    'The cloud is just someone else''s computer having a bad day.'
    'Layer 8 issue detected.'
)

$script:Excuses = @(
    'Solar flares are flipping bits in the RAID controller.'
    'The packets are queued behind a very large email attachment.'
    'A firmware update is waiting for a firmware update.'
    'The DHCP server has entered a period of self-reflection.'
    'Somebody unplugged the switch to charge a phone.'
    'The intern renamed the domain controller. Again.'
    'Electromagnetic interference from the new coffee machine.'
    'The certificate expired at exactly the worst possible moment.'
    'It is a known issue, scheduled to be fixed in the next sprint (2031).'
    'The network cable is too short, the packets keep falling off.'
    'Duplicate IP address. The other one is the printer. It always wins.'
    'The cloud is currently experiencing weather.'
    'Group Policy is processing. Please wait. Forever.'
    'The hamster powering the backup server is on strike.'
    'BGP thinks we are in another country today.'
)

function Show-RandomQuote {
    $q = Get-Random -InputObject $script:Quotes
    Write-Host ''
    Write-Host ('  "{0}"' -f $q) -ForegroundColor DarkCyan
}

function Show-Excuse {
    Write-Host ''
    Write-Host '  Official root cause analysis:' -ForegroundColor DarkGray
    Write-Host ('  {0}' -f (Get-Random -InputObject $script:Excuses)) -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# Visual eggs
# ---------------------------------------------------------------------------

function Show-MatrixRain {
    param([int]$Seconds = 6)
    $w = 80; $h = 24
    try { $w = $Host.UI.RawUI.WindowSize.Width - 1; $h = $Host.UI.RawUI.WindowSize.Height - 1 } catch {}
    $chars = '01ABCDEF<>/\=+*#$%&99SAK'.ToCharArray()
    $drops = @(for ($i = 0; $i -lt $w; $i++) { Get-Random -Minimum (-$h) -Maximum 0 })
    try { [Console]::CursorVisible = $false } catch {}
    Clear-Host
    $end = (Get-Date).AddSeconds($Seconds)
    try {
        while ((Get-Date) -lt $end) {
            for ($x = 0; $x -lt $w; $x += 2) {
                $y = $drops[$x]
                if ($y -ge 0 -and $y -lt $h) {
                    [Console]::SetCursorPosition($x, $y)
                    [Console]::ForegroundColor = 'Green'
                    [Console]::Write($chars[(Get-Random -Maximum $chars.Length)])
                }
                $tail = $y - 6
                if ($tail -ge 0 -and $tail -lt $h) {
                    [Console]::SetCursorPosition($x, $tail)
                    [Console]::Write(' ')
                }
                $drops[$x] = if ($y -gt $h + 6) { Get-Random -Minimum (-10) -Maximum 0 } else { $y + 1 }
            }
            if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); break }
            Start-Sleep -Milliseconds 45
        }
    } catch {
        Write-Host 'Wake up, Neo... (your console is too fancy for the rain)' -ForegroundColor Green
    } finally {
        [Console]::ResetColor()
        try { [Console]::CursorVisible = $true } catch {}
    }
    Clear-Host
    Write-Host ''
    Write-Host '  Wake up, admin...' -ForegroundColor Green
    Write-Host '  The ticket queue has you.' -ForegroundColor DarkGreen
    Start-Sleep -Milliseconds 900
}

function Show-Teapot {
    $art = @'

               ) )
              ( (
            ........
       _   |        |___
      ( \__|  TEA   |__ )
       \___|        |
           '--------'
'@
    Write-Host $art -ForegroundColor Yellow
    Write-Host ''
    Write-Host '  HTTP 418: I''m a teapot.' -ForegroundColor Cyan
    Write-Host '  This toolkit refuses to brew coffee (RFC 2324). Here is tea instead.' -ForegroundColor DarkGray
}

function Show-FakeBSOD {
    $bg = $Host.UI.RawUI.BackgroundColor
    try {
        $Host.UI.RawUI.BackgroundColor = 'DarkBlue'
        Clear-Host
        Write-Host ''
        Write-Host ''
        Write-Host '   :(' -ForegroundColor White
        Write-Host ''
        Write-Host '   Your PC ran into a problem and needs a coffee. We''re just' -ForegroundColor White
        Write-Host '   collecting some excuses, and then we''ll pretend to restart.' -ForegroundColor White
        Write-Host ''
        for ($p = 0; $p -le 100; $p += 20) {
            Write-Host ("`r   {0}% complete" -f $p) -NoNewline -ForegroundColor White
            Start-Sleep -Milliseconds 550
        }
        Write-Host ''
        Write-Host ''
        Write-Host '   Stop code: PEBKAC_EXCEPTION' -ForegroundColor White
        Write-Host '   What failed: user.sys' -ForegroundColor White
        Start-Sleep -Seconds 2
    } finally {
        $Host.UI.RawUI.BackgroundColor = $bg
        Clear-Host
    }
    Write-Host ''
    Write-Host '  Just kidding. Nothing crashed. Your blood pressure, however...' -ForegroundColor Green
}

function Show-HackerScreen {
    $lines = @(
        'Bypassing mainframe firewall...', 'Reticulating splines...', 'Decrypting 4096-bit hash with a calculator...',
        'Rerouting through 7 proxies...', 'Downloading more RAM... 16 GB', 'Enhancing... enhancing...', 'Accessing the Gibson...'
    )
    Clear-Host
    foreach ($l in $lines) {
        Write-Host ('  > ' + $l) -NoNewline -ForegroundColor Green
        Start-Sleep -Milliseconds 350
        Write-Host '  [OK]' -ForegroundColor Cyan
    }
    Write-Host ''
    Write-Host '  ACCESS GRANTED' -ForegroundColor Black -BackgroundColor Green
    Write-Host ''
    Write-Host '  (You are now exactly as hacked as you were before.)' -ForegroundColor DarkGray
}

function Show-Credits {
    $lines = @(
        '', '99SAK - Swiss Army Knife for IT', '',
        'Designed and developed by', 'Salah Eddine Medkour', 'salaheddinemedkour.me', '',
        'Special thanks to', 'Every help desk tech who ever asked', '"did you restart it?"', '',
        'No printers were harmed', 'in the making of this tool.', '(That is a lie.)', ''
    )
    Clear-Host
    $w = 80
    try { $w = $Host.UI.RawUI.WindowSize.Width } catch {}
    foreach ($l in $lines) {
        $pad = [Math]::Max(0, [int](($w - $l.Length) / 2))
        Write-Host ((' ' * $pad) + $l) -ForegroundColor Cyan
        Start-Sleep -Milliseconds 220
    }
}

function Show-KonamiUnlock {
    Clear-Host
    $colors = 'Red', 'Yellow', 'Green', 'Cyan', 'Blue', 'Magenta'
    $art = @(
        '   ___  ___  ____    _    _  __',
        '  / _ \/ _ \/ ___|  / \  | |/ /',
        ' | (_) \_, /\___ \ / _ \ | '' / ',
        '  \__, |/ /  ___) / ___ \| . \ ',
        '    /_//_/  |____/_/   \_\_|\_\'
    )
    for ($r = 0; $r -lt 3; $r++) {
        Clear-Host
        Write-Host ''
        $i = $r
        foreach ($line in $art) { Write-Host ('  ' + $line) -ForegroundColor $colors[$i % $colors.Count]; $i++ }
        Start-Sleep -Milliseconds 300
    }
    Write-Host ''
    Write-Host '  +30 lives. God mode enabled.' -ForegroundColor Yellow
    Write-Host '  Side effects: none. This is a terminal, not a NES.' -ForegroundColor DarkGray
    Show-Achievement 'Up Up Down Down' 'You know the code.'
}

# ---------------------------------------------------------------------------
# Invalid-input eggs
# ---------------------------------------------------------------------------

$script:InvalidMessages = @(
    @('Achievement Unlocked!', 'You found 99 ways to break', '...I mean, fix your system.'),
    @('Error 404', 'Menu option not found.', 'Have you tried a valid one?'),
    @('That key is decorative.', 'Please use the keys', 'shown on screen.'),
    @('Unknown command.', 'Escalating to Tier 2...', 'Tier 2 is also you.')
)

function Show-InvalidChoiceMessage {
    Clear-Host
    $width = 80; $height = 25
    try { $width = $Host.UI.RawUI.WindowSize.Width; $height = $Host.UI.RawUI.WindowSize.Height } catch {}
    $msg = Get-Random -InputObject $script:InvalidMessages
    $box = @(' ' + ('_' * 32), '|' + (' ' * 32) + '|')
    foreach ($m in $msg) { $box += ('|' + $m.PadLeft([int]((32 + $m.Length) / 2)).PadRight(32) + '|') }
    $box += ('|' + ('_' * 32) + '|')
    $top = [Math]::Max(0, [int](($height - $box.Count - 2) / 2))
    for ($i = 0; $i -lt $top; $i++) { Write-Host '' }
    foreach ($line in $box) {
        Write-Host ((' ' * [Math]::Max(0, [int](($width - $line.Length) / 2))) + $line) -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host ((' ' * [Math]::Max(0, [int](($width - 26) / 2))) + 'press any key to return...') -ForegroundColor DarkGray
    try { $null = [Console]::ReadKey($true) } catch { Start-Sleep -Milliseconds 800 }
}

function Show-FakeProgressBar {
    Clear-Host
    Write-Host ''
    Write-Host '  Too many invalid inputs. Initiating self-defense protocol.' -ForegroundColor Red
    Write-Host '  Deleting C:\Windows\System32 ...' -ForegroundColor Red
    for ($i = 0; $i -le 100; $i += 9) {
        Write-Progress -Activity 'Removing critical files' -Status ("{0}% - {1}" -f $i, (Get-Random -InputObject @('kernel32.dll', 'hal.dll', 'ntoskrnl.exe', 'regrets.dll', 'printer_driver_v1999.sys'))) -PercentComplete $i
        Start-Sleep -Milliseconds (Get-Random -Minimum 60 -Maximum 220)
    }
    Write-Progress -Activity 'Removing critical files' -Completed
    Write-Host ''
    Write-Host '  Just kidding. Nothing was deleted. Please press the keys on the menu.' -ForegroundColor Green
    Start-Sleep -Seconds 2
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------

function Invoke-EasterEgg {
    <#
        Returns $true when the text was an egg (and handled it).
    #>
    param([string]$Text)
    if (-not $Text) { return $false }
    $t = $Text.Trim().ToLower()
    $handled = $true
    switch -Regex ($t) {
        '^::konami::$'                    { Show-KonamiUnlock; break }
        '^(konami|uuddlrlrba)$'           { Write-Host ''; Write-Host '  Close. Try it with the arrow keys.' -ForegroundColor DarkGray; break }
        '^(matrix|neo|redpill)$'          { Show-MatrixRain; break }
        '^(coffee|brew|tea|teapot|418)$'  { Show-Teapot; break }
        '^sudo\b'                         { Write-Host ''; Write-Host '  You are already Administrator. With great power comes great responsibility.' -ForegroundColor Yellow; break }
        '^42$'                            { Write-Host ''; Write-Host '  The answer is 42. The question was "how many tabs do you have open?"' -ForegroundColor Cyan; break }
        '^xyzzy$'                         { Write-Host ''; Write-Host '  Nothing happens.' -ForegroundColor DarkGray; break }
        '^(hello|hi|hey)$'                {
            $h = (Get-Date).Hour
            $part = if ($h -lt 12) { 'morning' } elseif ($h -lt 18) { 'afternoon' } else { 'evening' }
            Write-Host ''; Write-Host ("  Good {0}, {1}. What are we fixing today?" -f $part, $env:USERNAME) -ForegroundColor Cyan; break
        }
        '^bsod$'                          { Show-FakeBSOD; break }
        '^(excuse|fortune|why)$'          { Show-Excuse; break }
        '^(rm -rf /?|format c:?|del /s /q c:\\?)$' { Write-Host ''; Write-Host '  Nice try. This knife only cuts problems.' -ForegroundColor Red; break }
        '^ping$'                          { Write-Host ''; Write-Host '  pong (0 ms, TTL=99)' -ForegroundColor Green; break }
        '^(hack|hacker)$'                 { Show-HackerScreen; break }
        '^credits$'                       { Show-Credits; break }
        '^(flip|coin)$'                   { Write-Host ''; Write-Host ('  Coin says: {0}' -f (Get-Random -InputObject 'heads (reboot it)', 'tails (reimage it)')) -ForegroundColor Cyan; break }
        '^(roll|dice|d20)$'               { $r = Get-Random -Minimum 1 -Maximum 21; Write-Host ''; Write-Host ("  d20: {0}{1}" -f $r, $(if ($r -eq 20) { '  CRITICAL FIX!' } elseif ($r -eq 1) { '  critical failure. It was DNS.' } else { '' })) -ForegroundColor Cyan; break }
        '^(quote|wisdom)$'                { Show-RandomQuote; break }
        '^(achievements|trophies)$'       {
            Write-Host ''
            if ($script:Unlocked.Count -eq 0) { Write-Host '  No achievements yet. Go fix something.' -ForegroundColor DarkGray }
            else { $script:Unlocked | ForEach-Object { Write-Host ('  * ' + $_) -ForegroundColor Magenta } }
            break
        }
        default                           { $handled = $false }
    }
    if ($handled) {
        try { Log-Event "Easter egg: $t" 'DEBUG' } catch {}
        if ($t -ne '::konami::') { Show-Achievement 'Curious Mind' 'Found a hidden command.' }
    }
    return $handled
}

Export-ModuleMember -Function *
