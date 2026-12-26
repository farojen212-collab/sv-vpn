param(
    [Parameter(Mandatory = $true)][string]$VersionName,
    [Parameter(Mandatory = $true)][int]$VersionCode,
    [string]$Changelog = "",
    [string]$Repo = "farojen212-collab/sv-vpn",
    [string]$Tag = "",
    [string]$ReleaseDir = "",
    [string]$OutFile = ""
)

# Builds update.json for SV VPN from the split APKs in release/.
# Example:
#   .\tool\make_update_json.ps1 -VersionName 1.4.0 -VersionCode 1001 -Changelog "رفع باگ و بهبود سرعت"
# Then publish the release (see README) and upload update.json as a release asset.

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($ReleaseDir)) { $ReleaseDir = Join-Path $root "release" }
if ([string]::IsNullOrWhiteSpace($OutFile)) { $OutFile = Join-Path $root "update.json" }
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "v$VersionName" }

$apkUrls = [ordered]@{}
$hashes = [ordered]@{}
foreach ($abi in @("arm64-v8a", "armeabi-v7a", "x86_64")) {
    $asset = "app-$abi-release.apk"
    $file = Join-Path $ReleaseDir $asset
    if (-not (Test-Path $file)) {
        throw "APK not found: $file (build with: flutter build apk --release --split-per-abi --no-pub)"
    }
    $apkUrls[$abi] = "https://github.com/$Repo/releases/download/$Tag/$asset"
    $hashes[$abi] = (Get-FileHash -Algorithm SHA256 -Path $file).Hash.ToLowerInvariant()
}

$manifest = [ordered]@{
    versionCode = $VersionCode
    versionName = $VersionName
    publishedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    changelog   = $Changelog
    apkUrls     = $apkUrls
    sha256      = $hashes
}

$json = $manifest | ConvertTo-Json -Depth 5
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutFile, $json + "`n", $utf8NoBom)
Write-Host "Wrote $OutFile for version $VersionName+$VersionCode (tag $Tag)"
