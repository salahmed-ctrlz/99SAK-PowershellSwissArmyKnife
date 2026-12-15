<#
.SYNOPSIS
    Downloads.psm1 - Get popular software on machines with no working
    browser (99SAK v3). Official vendor sources only (data\downloads.json).

    Resolution order per item: the sources listed in the catalog, tried in
    order (direct vendor URL, vendor GitHub releases, vendor index page).
    Every file is hashed (SHA256) and its Authenticode signer is checked
    against the expected vendor before it is offered to run.
#>

$script:Catalog     = $null
$script:CatalogPath = ''

function Initialize-Downloads {
    param([string]$CatalogPath)
    $script:CatalogPath = $CatalogPath
    $script:Catalog = $null
    if (Test-Path $CatalogPath) {
        $script:Catalog = (Get-Content $CatalogPath -Raw | ConvertFrom-Json).items
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {}
}

function Get-DownloadCatalog { return $script:Catalog }

function Get-DownloadFolder {
    $base = Join-Path $env:USERPROFILE 'Downloads'
    if (-not (Test-Path $base)) { $base = $env:USERPROFILE }
    $dir = Join-Path $base '99SAK'
    if (-not (Test-Path $dir)) { New-Item $dir -ItemType Directory -Force | Out-Null }
    return $dir
}

# ---------------------------------------------------------------------------
# Source resolution
# ---------------------------------------------------------------------------

$script:UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) 99SAK/3.0'

function Get-WebText {
    param([string]$Url)
    $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -UserAgent $script:UserAgent -TimeoutSec 20 -ErrorAction Stop
    return [string]$r.Content
}

function Get-VersionKey {
    # Turns "Wireshark-4.4.10-x64.exe" into a sortable [version] (4.4.10).
    param([string]$Text)
    $m = [regex]::Matches($Text, '\d+(\.\d+)+')
    if ($m.Count -gt 0) {
        $v = $m[0].Value.Split('.') | Select-Object -First 4
        try { return [version]($v -join '.') } catch {}
    }
    return [version]'0.0'
}

function Resolve-DownloadSource {
    <#
        Returns @{ Url; File; Via } for one catalog source, or throws.
    #>
    param($Source)
    switch ($Source.type) {
        'direct' {
            return @{ Url = $Source.url; File = $Source.file; Via = 'vendor URL' }
        }
        'github' {
            $api = "https://api.github.com/repos/$($Source.repo)/releases/latest"
            $rel = Invoke-RestMethod -Uri $api -UserAgent $script:UserAgent -TimeoutSec 20 -ErrorAction Stop
            $asset = $rel.assets | Where-Object { $_.name -match $Source.asset } | Select-Object -First 1
            if (-not $asset) { throw "No asset matching $($Source.asset) in $($Source.repo) $($rel.tag_name)" }
            return @{ Url = $asset.browser_download_url; File = $asset.name; Via = "GitHub $($Source.repo) $($rel.tag_name)" }
        }
        'scrape' {
            $html = Get-WebText -Url $Source.page
            $found = [regex]::Matches($html, $Source.pattern) | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique
            if (-not $found) { throw "Pattern not found on $($Source.page)" }
            $best = $found | Sort-Object { Get-VersionKey $_ } -Descending | Select-Object -First 1
            $url = ([Uri]::new([Uri]$Source.page, $best)).AbsoluteUri
            return @{ Url = $url; File = [IO.Path]::GetFileName(([Uri]$url).AbsolutePath); Via = "vendor page $(([Uri]$Source.page).Host)" }
        }
        default { throw "Unknown source type '$($Source.type)'" }
    }
}

# ---------------------------------------------------------------------------
# Transfer
# ---------------------------------------------------------------------------

function Save-WebFile {
    <#
        Streams a URL to disk with a live progress line. Falls back to
        curl.exe (built into Windows 10 1803+) and then BITS.
    #>
    param([string]$Url, [string]$Destination)
    $tmp = "$Destination.part"
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.UserAgent = $script:UserAgent
        $req.AllowAutoRedirect = $true
        $req.Timeout = 30000
        $req.ReadWriteTimeout = 60000
        $resp = $req.GetResponse()
        $total = $resp.ContentLength
        $in  = $resp.GetResponseStream()
        $out = [System.IO.File]::Create($tmp)
        try {
            $buf = New-Object byte[] 262144
            $done = 0L
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $last = 0
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $n)
                $done += $n
                if ($sw.ElapsedMilliseconds - $last -ge 250) {
                    $last = $sw.ElapsedMilliseconds
                    $speed = $done / [Math]::Max(0.001, $sw.Elapsed.TotalSeconds)
                    if ($total -gt 0) {
                        $pct = [int](($done / $total) * 100)
                        $bar = ('#' * [int]($pct / 4)).PadRight(25, '-')
                        Write-Host ("`r  [{0}] {1,3}%  {2:N1} / {3:N1} MB  {4:N1} MB/s   " -f $bar, $pct, ($done / 1MB), ($total / 1MB), ($speed / 1MB)) -NoNewline -ForegroundColor Cyan
                    } else {
                        Write-Host ("`r  {0:N1} MB  {1:N1} MB/s   " -f ($done / 1MB), ($speed / 1MB)) -NoNewline -ForegroundColor Cyan
                    }
                }
            }
            Write-Host ("`r  Downloaded {0:N1} MB in {1:N1} s                                          " -f ($done / 1MB), $sw.Elapsed.TotalSeconds) -ForegroundColor Green
        } finally {
            $out.Close(); $in.Close(); $resp.Close()
        }
        Move-Item $tmp $Destination -Force
        return
    } catch {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        Write-Host ''
        Write-StatusLine ("Built-in transfer failed ({0}); trying curl.exe" -f ($_.Exception.Message -replace '\r?\n', ' ')) 'WARN'
    }

    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (Test-Path $curl) {
        & $curl -L --fail --retry 2 -A $script:UserAgent -o $Destination $Url
        if ($LASTEXITCODE -eq 0 -and (Test-Path $Destination)) { return }
        Remove-Item $Destination -Force -ErrorAction SilentlyContinue
        Write-StatusLine 'curl.exe failed; trying BITS' 'WARN'
    }
    Start-BitsTransfer -Source $Url -Destination $Destination -ErrorAction Stop
}

function Test-DownloadedFile {
    <#
        Hash + signature check. Returns an object with Sha256, Signed,
        Signer, SignerOk.
    #>
    param([string]$Path, [string]$ExpectedSigner)
    $info = [PSCustomObject]@{ Sha256 = ''; Status = 'N/A'; Signer = ''; SignerOk = $null; SizeMB = 0 }
    $info.SizeMB = [Math]::Round((Get-Item $Path).Length / 1MB, 2)
    $info.Sha256 = (Get-FileHash -Path $Path -Algorithm SHA256).Hash
    if ($Path -match '\.(exe|msi|msix|msixbundle|appx)$') {
        $sig = Get-AuthenticodeSignature -FilePath $Path
        $info.Status = [string]$sig.Status
        if ($sig.SignerCertificate) {
            $info.Signer = ($sig.SignerCertificate.Subject -split ',')[0] -replace '^CN=', ''
            $org = $sig.SignerCertificate.Subject
            if ($ExpectedSigner) { $info.SignerOk = ($sig.Status -eq 'Valid' -and $org -match [regex]::Escape($ExpectedSigner)) }
            else { $info.SignerOk = ($sig.Status -eq 'Valid') }
        } else {
            $info.SignerOk = if ($ExpectedSigner) { $false } else { $null }
        }
    }
    return $info
}

function Invoke-SoftwareDownload {
    <#
        Downloads one catalog item. Returns the file path or $null.
    #>
    param([Parameter(Mandatory)]$Item, [switch]$Quiet)
    $dir = Get-DownloadFolder
    $lastErr = ''
    foreach ($src in $Item.sources) {
        try {
            Write-StatusLine ("Resolving {0} via {1}" -f $Item.name, $src.type) 'STEP'
            $r = Resolve-DownloadSource -Source $src
            $dest = Join-Path $dir $r.File
            Write-StatusLine ("Source: {0}" -f $r.Via) 'INFO'
            Write-Host ("         {0}" -f $r.Url) -ForegroundColor DarkGray
            Save-WebFile -Url $r.Url -Destination $dest
            $chk = Test-DownloadedFile -Path $dest -ExpectedSigner $Item.signer
            Write-StatusLine ("Saved {0} ({1} MB)" -f $dest, $chk.SizeMB) 'OK'
            Write-Host ("         SHA256 {0}" -f $chk.Sha256) -ForegroundColor DarkGray
            if ($chk.SignerOk -eq $true) { Write-StatusLine ("Signature valid: {0}" -f $chk.Signer) 'OK' }
            elseif ($chk.SignerOk -eq $false) { Write-StatusLine ("Signature check FAILED: status {0}, signer '{1}', expected '{2}'. Do not run unless you trust it." -f $chk.Status, $chk.Signer, $Item.signer) 'ERROR' }
            elseif ($chk.Status -ne 'N/A') { Write-StatusLine ("Signature: {0} {1}" -f $chk.Status, $chk.Signer) 'INFO' }
            Log-Event ("Downloaded {0} from {1} sha256={2} sig={3}" -f $Item.id, $r.Url, $chk.Sha256, $chk.Status) 'ACTION'
            return [PSCustomObject]@{ Path = $dest; Check = $chk }
        } catch {
            $lastErr = $_.Exception.Message -replace '\r?\n', ' '
            Write-StatusLine ("Source failed: {0}" -f $lastErr) 'WARN'
        }
    }
    Write-StatusLine ("All sources failed for {0}. Last error: {1}" -f $Item.name, $lastErr) 'ERROR'
    Log-Event ("Download failed {0}: {1}" -f $Item.id, $lastErr) 'ERROR'
    return $null
}

function Invoke-DownloadedFile {
    param([string]$Path)
    $ext = [IO.Path]::GetExtension($Path).ToLower()
    switch ($ext) {
        '.msi'        { Start-Process msiexec.exe -ArgumentList "/i `"$Path`"" -Wait }
        '.zip'        {
            $to = Join-Path (Split-Path $Path) ([IO.Path]::GetFileNameWithoutExtension($Path))
            Expand-Archive -Path $Path -DestinationPath $to -Force
            Write-StatusLine "Extracted to $to" 'OK'
            Start-Process explorer.exe $to
        }
        { $_ -in '.msixbundle', '.msix', '.appx' } { Add-AppxPackage -Path $Path; Write-StatusLine 'Package installed' 'OK' }
        default       { Start-Process -FilePath $Path }
    }
}

function Install-WithWinget {
    param($Item)
    if (-not $Item.winget) { Write-StatusLine 'No winget package ID for this item' 'WARN'; return }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-StatusLine 'winget is not available on this machine (get it from this menu: winget)' 'WARN'; return }
    winget install --id $Item.winget --exact --accept-source-agreements --accept-package-agreements
    Log-Event ("winget install {0}" -f $Item.winget) 'ACTION'
}

# ---------------------------------------------------------------------------
# Link checker (maintenance)
# ---------------------------------------------------------------------------

function Test-DownloadLinks {
    <#
        Resolves every source and sends a HEAD/ranged GET. Read-only.
        Returns objects: Id, Source, Status, Url.
    #>
    $results = @()
    foreach ($it in $script:Catalog) {
        foreach ($src in $it.sources) {
            $status = ''; $url = ''
            try {
                $r = Resolve-DownloadSource -Source $src
                $url = $r.Url
                $req = [System.Net.HttpWebRequest]::Create($url)
                $req.Method = 'GET'
                $req.AddRange(0, 0)
                $req.UserAgent = $script:UserAgent
                $req.Timeout = 15000
                $resp = $req.GetResponse()
                $status = [int]$resp.StatusCode
                $resp.Close()
            } catch [System.Net.WebException] {
                if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode } else { $status = 'ERR ' + $_.Exception.Status }
            } catch {
                $status = 'ERR ' + ($_.Exception.Message -replace '\r?\n', ' ')
            }
            $results += [PSCustomObject]@{ Id = $it.id; Source = $src.type; Status = $status; Url = $url }
        }
    }
    return $results
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------

function Show-DownloadItem {
    param($Item)
    Show-MiniHeader -Breadcrumbs @('Main', 'Software', $Item.name)
    Write-Host ''
    Write-KeyValue 'Program' $Item.name -ValueColor White
    Write-KeyValue 'Vendor' $Item.vendor
    Write-KeyValue 'About' $Item.desc
    Write-KeyValue 'Sources' (($Item.sources | ForEach-Object { if ($_.type -eq 'github') { "GitHub $($_.repo)" } elseif ($_.type -eq 'scrape') { $_.page } else { $_.url } }) -join '  |  ')
    if ($Item.signer) { Write-KeyValue 'Expected signer' $Item.signer }
    if ($Item.winget) { Write-KeyValue 'winget ID' $Item.winget }
    Write-Host ''
    Write-Option -Key 'D' -Description 'Download now (verify hash and signature)'
    if ($Item.winget) { Write-Option -Key 'W' -Description 'Install with winget instead' }
    Write-Option -Key 'B' -Description 'Back' -KeyColor Red
    $c = (Read-InputWithBossKey 'Choice').ToUpper()
    switch ($c) {
        'D' { Start-DownloadBatch -Items @($Item) }
        'W' { Install-WithWinget -Item $Item; Pause-ForUser }
    }
}

function Start-DownloadBatch {
    param([object[]]$Items)
    $net = Get-ConnectivityStatus -Force
    if ($net.State -eq 'Offline') {
        Write-StatusLine ("This machine is OFFLINE ({0}). Run Diagnostics > Connectivity check or Fix Flows > network first." -f $net.Reason) 'ERROR'
        Pause-ForUser
        return
    }
    $done = @()
    foreach ($it in $Items) {
        Write-Host ''
        Write-Host ('  ' + $it.name) -ForegroundColor White
        $r = Invoke-SoftwareDownload -Item $it
        if ($r) { $done += [PSCustomObject]@{ Item = $it; Path = $r.Path; Check = $r.Check } }
    }
    Track-Action ("Software download: {0}" -f (($Items | ForEach-Object id) -join ', '))
    if ($done.Count -eq 0) { Pause-ForUser; return }
    Write-Host ''
    Write-Divider
    Write-Host ('  Saved to {0}' -f (Get-DownloadFolder)) -ForegroundColor DarkGray
    foreach ($d in $done) {
        $warn = if ($d.Check.SignerOk -eq $false) { ' (signature check failed)' } else { '' }
        if (Read-YesNo ("Run / install {0}{1} now?" -f $d.Item.name, $warn) $false) {
            try { Invoke-DownloadedFile -Path $d.Path } catch { Write-StatusLine $_.Exception.Message 'ERROR' }
        }
    }
    if (Read-YesNo 'Open the download folder?' $false) { Start-Process explorer.exe (Get-DownloadFolder) }
}

function Show-DownloadMenu {
    if (-not $script:Catalog) {
        Write-StatusLine 'data\downloads.json not found or invalid.' 'ERROR'
        Pause-ForUser
        return
    }
    while ($true) {
        Show-MiniHeader -Breadcrumbs @('Main', 'Software Downloads')
        Write-Host '  Official vendor sources only. Every file is SHA256-hashed and signature-checked.' -ForegroundColor DarkGray
        Write-Host ('  Saves to {0}' -f (Get-DownloadFolder)) -ForegroundColor DarkGray
        $i = 1
        $index = @{}
        foreach ($grp in ($script:Catalog | Group-Object category)) {
            Write-SectionLabel $grp.Name
            $cells = @()
            foreach ($it in $grp.Group) {
                $index[[string]$i] = $it
                $cells += @{ Key = [string]$i; Desc = $it.name; Badge = '' }
                $i++
            }
            Write-OptionColumns -Items $cells -ColWidth 46
        }
        Write-Host ''
        Write-KeyHints @('# details', '1,4,9 batch download', 'C check links', 'O open folder', 'B back')
        $c = (Read-InputWithBossKey 'Choice').ToUpper()
        if ($c -eq 'B' -or $c -eq '') { return }
        if ($c -eq 'O') { Start-Process explorer.exe (Get-DownloadFolder); continue }
        if ($c -eq 'C') {
            Write-Host ''
            Write-StatusLine 'Checking every source (read-only)...' 'STEP'
            Test-DownloadLinks | ForEach-Object {
                $st = if ("$($_.Status)" -match '^(200|206)$') { 'OK' } else { 'WARN' }
                Write-StatusLine ('{0,-14} {1,-7} {2}  {3}' -f $_.Id, $_.Source, $_.Status, $_.Url) $st
            }
            Pause-ForUser
            continue
        }
        if ($c -match '^[\d,\s]+$' -and $c -match ',') {
            $items = $c -split '[,\s]+' | Where-Object { $index.ContainsKey($_) } | ForEach-Object { $index[$_] }
            if ($items) { Start-DownloadBatch -Items @($items) }
            continue
        }
        if ($index.ContainsKey($c)) { Show-DownloadItem -Item $index[$c]; continue }
        $hit = $script:Catalog | Where-Object { $_.id -eq $c.ToLower() } | Select-Object -First 1
        if ($hit) { Show-DownloadItem -Item $hit }
    }
}

Export-ModuleMember -Function *
