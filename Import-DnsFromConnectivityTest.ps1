<#
.SYNOPSIS
    Imports DNS A and PTR records from a connectivity test CSV file.

.DESCRIPTION
    Reads a CSV file containing hostnames and IP addresses, then creates
    forward (A) and reverse (PTR) DNS records in the specified zone.
    Checks for existing records before creating. Reports results at the end.

.PARAMETER CsvPath
    Path to the CSV file. If omitted, a file picker dialog opens.

.PARAMETER Zone
    The forward DNS zone name. Defaults to "au.hd.hsp".

.PARAMETER DnsServer
    The DNS server to create records on. Defaults to localhost.

.EXAMPLE
    .\Import-DnsFromConnectivityTest.ps1
    .\Import-DnsFromConnectivityTest.ps1 -CsvPath "C:\temp\devices.csv"
#>

[CmdletBinding()]
param(
    [string]$CsvPath,
    [string]$Zone = "au.hd.hsp",
    [string]$DnsServer = "localhost"
)

# ── File picker if no path supplied ──────────────────────────────────────────
if (-not $CsvPath) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title  = "Select connectivity test CSV file"
    $dlg.Filter = "CSV files (*.csv)|*.csv|All files (*.*)|*.*"
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        Write-Host "No file selected. Exiting." -ForegroundColor Yellow
        return
    }
    $CsvPath = $dlg.FileName
}

if (-not (Test-Path $CsvPath)) {
    Write-Host "File not found: $CsvPath" -ForegroundColor Red
    return
}

Write-Host "`nReading CSV: $CsvPath" -ForegroundColor Cyan

# ── Read CSV ─────────────────────────────────────────────────────────────────
$rows = Import-Csv -Path $CsvPath

# Detect columns – support flexible header names
$nameCol = ($rows[0].PSObject.Properties.Name | Where-Object { $_ -match "^(Host\s*Name|Name|Hostname|Device)$" }) | Select-Object -First 1
$ipCol   = ($rows[0].PSObject.Properties.Name | Where-Object { $_ -match "^(IP\s*Address|IPAddress|IP|MGT\s*IP\s*Address)$" }) | Select-Object -First 1

if (-not $nameCol -or -not $ipCol) {
    Write-Host "Could not find expected columns. Available: $($rows[0].PSObject.Properties.Name -join ', ')" -ForegroundColor Red
    Write-Host "Expected a hostname column (Name/Hostname/Host Name) and an IP column (IP Address/IPAddress/IP)." -ForegroundColor Red
    return
}

Write-Host "Using columns: Hostname='$nameCol', IP='$ipCol'" -ForegroundColor Gray
Write-Host "Forward zone : $Zone" -ForegroundColor Gray
Write-Host "DNS server   : $DnsServer`n" -ForegroundColor Gray

# ── Results tracking ─────────────────────────────────────────────────────────
$createdA   = @()
$createdPTR = @()
$skippedA   = @()
$skippedPTR = @()
$failedA    = @()
$failedPTR  = @()
$skippedNoIP = @()

foreach ($row in $rows) {
    $hostname = ($row.$nameCol).Trim().ToLower()
    $ip       = ($row.$ipCol).Trim()

    # Skip entries without a valid IP address
    if (-not $ip -or $ip -match "Unresolved" -or -not ($ip -as [ipaddress])) {
        $skippedNoIP += $hostname
        continue
    }

    # ── Forward A record ─────────────────────────────────────────────────
    $existing = $null
    try {
        $existing = Get-DnsServerResourceRecord -ZoneName $Zone -Name $hostname -RRType A -ComputerName $DnsServer -ErrorAction Stop
    } catch { }

    if ($existing) {
        $skippedA += [PSCustomObject]@{ Hostname = $hostname; IP = $ip; Reason = "A record already exists" }
    } else {
        try {
            Add-DnsServerResourceRecordA -ZoneName $Zone -Name $hostname -IPv4Address $ip -ComputerName $DnsServer -ErrorAction Stop
            $createdA += [PSCustomObject]@{ Hostname = $hostname; IP = $ip }
        } catch {
            $failedA += [PSCustomObject]@{ Hostname = $hostname; IP = $ip; Error = $_.Exception.Message }
        }
    }

    # ── Reverse PTR record ───────────────────────────────────────────────
    $octets = $ip.Split(".")
    $reverseZone = "$($octets[2]).$($octets[1]).$($octets[0]).in-addr.arpa"
    $ptrName     = $octets[3]
    $ptrValue    = "$hostname.$Zone."

    $existingPTR = $null
    try {
        $existingPTR = Get-DnsServerResourceRecord -ZoneName $reverseZone -Name $ptrName -RRType PTR -ComputerName $DnsServer -ErrorAction Stop
    } catch { }

    if ($existingPTR) {
        $skippedPTR += [PSCustomObject]@{ Hostname = $hostname; IP = $ip; Reason = "PTR record already exists" }
    } else {
        try {
            Add-DnsServerResourceRecordPtr -ZoneName $reverseZone -Name $ptrName -PtrDomainName $ptrValue -ComputerName $DnsServer -ErrorAction Stop
            $createdPTR += [PSCustomObject]@{ Hostname = $hostname; IP = $ip }
        } catch {
            $failedPTR += [PSCustomObject]@{ Hostname = $hostname; IP = $ip; Error = $_.Exception.Message }
        }
    }
}

# ── Summary Report ───────────────────────────────────────────────────────────
Write-Host "`n$("=" * 60)" -ForegroundColor Cyan
Write-Host "  DNS Import Summary" -ForegroundColor Cyan
Write-Host "$("=" * 60)" -ForegroundColor Cyan

Write-Host "`n  Total rows in CSV     : $($rows.Count)"
Write-Host "  Skipped (no valid IP) : $($skippedNoIP.Count)" -ForegroundColor Yellow

# A records
Write-Host "`n  ── Forward A Records ──" -ForegroundColor White
Write-Host "  Created  : $($createdA.Count)" -ForegroundColor Green
Write-Host "  Skipped  : $($skippedA.Count)" -ForegroundColor Yellow
Write-Host "  Failed   : $($failedA.Count)" -ForegroundColor Red

# PTR records
Write-Host "`n  ── Reverse PTR Records ──" -ForegroundColor White
Write-Host "  Created  : $($createdPTR.Count)" -ForegroundColor Green
Write-Host "  Skipped  : $($skippedPTR.Count)" -ForegroundColor Yellow
Write-Host "  Failed   : $($failedPTR.Count)" -ForegroundColor Red

# Detail tables
if ($createdA.Count -gt 0) {
    Write-Host "`n  Successfully created A records:" -ForegroundColor Green
    $createdA | Format-Table -AutoSize | Out-String | Write-Host
}
if ($createdPTR.Count -gt 0) {
    Write-Host "  Successfully created PTR records:" -ForegroundColor Green
    $createdPTR | Format-Table -AutoSize | Out-String | Write-Host
}
if ($skippedA.Count -gt 0) {
    Write-Host "  Skipped A records (already exist):" -ForegroundColor Yellow
    $skippedA | Format-Table -AutoSize | Out-String | Write-Host
}
if ($failedA.Count -gt 0) {
    Write-Host "  Failed A records:" -ForegroundColor Red
    $failedA | Format-Table -AutoSize | Out-String | Write-Host
}
if ($failedPTR.Count -gt 0) {
    Write-Host "  Failed PTR records:" -ForegroundColor Red
    $failedPTR | Format-Table -AutoSize | Out-String | Write-Host
}
if ($skippedNoIP.Count -gt 0) {
    Write-Host "  Skipped entries (no valid IP):" -ForegroundColor Yellow
    $skippedNoIP | ForEach-Object { Write-Host "    $_" }
}

Write-Host "`n$("=" * 60)" -ForegroundColor Cyan
