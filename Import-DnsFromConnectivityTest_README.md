# Import-DnsFromConnectivityTest

`Import-DnsFromConnectivityTest.ps1` imports DNS forward (`A`) and reverse (`PTR`) records from a CSV file that contains hostnames and IP addresses.

The script:

- reads a connectivity test CSV,
- detects hostname and IP columns from common header names,
- creates `A` records in a forward zone,
- creates matching `PTR` records in the corresponding reverse zone,
- skips records that already exist,
- skips rows without a valid IP,
- prints a summary report at the end.

## File

- Script: [c:/Users/BenWillett/Desktop/tools/Import-DnsFromConnectivityTest.ps1](c:/Users/BenWillett/Desktop/tools/Import-DnsFromConnectivityTest.ps1)

## Requirements

- Windows PowerShell with the DNS Server cmdlets available.
- Permission to create DNS records on the target DNS server.
- Network access to the DNS server.
- A CSV file with a header row.

If `-CsvPath` is not supplied, the script opens a Windows file picker dialog using `System.Windows.Forms`.

## Parameters

### `-CsvPath`

Path to the input CSV file.

If omitted, the script opens a file picker.

### `-Zone`

The forward DNS zone where `A` records are created.

Default:

```powershell
au.hd.hsp
```

### `-DnsServer`

The DNS server where records are created.

Default:

```powershell
localhost
```

## Usage

Run with the file picker:

```powershell
.\Import-DnsFromConnectivityTest.ps1
```

Run with an explicit CSV file:

```powershell
.\Import-DnsFromConnectivityTest.ps1 -CsvPath "C:\temp\devices.csv"
```

Run against a specific DNS server and zone:

```powershell
.\Import-DnsFromConnectivityTest.ps1 -CsvPath "C:\temp\devices.csv" -Zone "au.hd.hsp" -DnsServer "dns01.au.hd.hsp"
```

## Expected CSV Columns

The script auto-detects columns and supports several common header names.

Accepted hostname column names:

- `Host Name`
- `Name`
- `Hostname`
- `Device`

Accepted IP column names:

- `IP Address`
- `IPAddress`
- `IP`
- `MGT IP Address`

Only one hostname column and one IP column are used. The first matching header is selected.

## Example CSV

```csv
Name,IP Address
switch01,10.20.30.40
switch02,10.20.30.41
```

## What the Script Does

For each row:

1. Reads the hostname and IP address.
2. Lowercases the hostname.
3. Skips the row if the IP is empty, contains `Unresolved`, or is not a valid IP address.
4. Checks whether an `A` record already exists in the forward zone.
5. Creates the `A` record if it does not already exist.
6. Builds a reverse zone name from the first three octets of the IPv4 address.
7. Checks whether the `PTR` record already exists.
8. Creates the `PTR` record if it does not already exist.

At the end, it prints counts and detailed tables for:

- created `A` records,
- skipped `A` records,
- failed `A` records,
- created `PTR` records,
- skipped `PTR` records,
- failed `PTR` records,
- skipped rows with no valid IP.

## Reverse Zone Behavior

The script assumes reverse DNS zones are delegated on a `/24` boundary.

For example, for IP `10.20.30.40` it builds:

- reverse zone: `30.20.10.in-addr.arpa`
- PTR node name: `40`
- PTR target: `hostname.au.hd.hsp.`

This works when your reverse zones follow the standard three-octet `in-addr.arpa` layout.

## Important Limitations

### IPv4 only

The reverse zone logic is written for IPv4. It does not support IPv6 PTR creation.

### `/24` reverse zone assumption

The script assumes reverse DNS zones are structured as `x.y.z.in-addr.arpa`. If your environment uses a different reverse delegation model, the PTR creation logic will need to be adjusted.

### Existing record handling

If an `A` or `PTR` record already exists, the script skips it. It does not compare values and does not update existing records.

### No cleanup or rollback

If an `A` record is created but the matching `PTR` record fails, the script reports the failure but does not remove the `A` record.

### Header detection is pattern-based

If your CSV uses unusual header names, the script may not find them. In that case it exits and shows the available headers.

## Output Summary

The script writes a console summary with totals and detailed record lists. It does not write a separate report file.

## Common Failure Causes

- The CSV file path is wrong.
- The DNS cmdlets are not available on the machine.
- You do not have permission to create records.
- The reverse zone does not exist on the DNS server.
- The CSV headers do not match any expected hostname or IP patterns.
- The IP values are blank, unresolved, or malformed.

## Notes

- Hostnames are normalized to lowercase before record creation.
- The PTR target is written as `hostname.zone.` with a trailing dot.
- The script uses `Write-Host` for status and summary output.
