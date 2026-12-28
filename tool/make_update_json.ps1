param(
    [Parameter(Mandatory = $true)][string]$VersionName,
    [Parameter(Mandatory = $true)][int]$VersionCode,
    [string]$Changelog = "",
    [string]$Repo = "farojen212-collab/sv-vpn",
    [string]$Tag = "",
    [string]$ReleaseDir = "",
    [string]$ApkFile = "",
    [string]$OutFile = ""
)

# Builds update.json for SV VPN from the single universal APK.
# Example:
#   .\tool\make_update_json.ps1 -VersionName 1.5.0 -VersionCode 6003 -Changelog "تغییرات این نسخه"
# The APK is published as SV-VPN-<VersionName>-universal.apk in the GitHub Release.
# Then upload update.json as a release asset and commit it to main (see README).

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($ReleaseDir)) { $ReleaseDir = Join-Path $root "release" }
if ([string]::IsNullOrWhiteSpace($OutFile)) { $OutFile = Join-Path $root "update.json" }
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "v$VersionName" }

# Universal builds start at 6000 so Android accepts them as an in-place upgrade
# over the largest legacy split-per-abi versionCode (5002 for 1.4.1 x86_64).
if ($VersionCode -lt 6000) {
    throw "Universal APK versionCode must be >= 6000 (got $VersionCode)."
}

$asset = "SV-VPN-$VersionName-universal.apk"
if ([string]::IsNullOrWhiteSpace($ApkFile)) {
    $candidates = @(
        (Join-Path $ReleaseDir $asset),
        (Join-Path $ReleaseDir "app-release.apk"),
        (Join-Path $root "build\app\outputs\flutter-apk\app-release.apk")
    )
    $ApkFile = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($ApkFile)) {
        throw "Universal APK not found. Build it with: flutter build apk --release --no-pub (expected $asset in $ReleaseDir)"
    }
}
if (-not (Test-Path $ApkFile)) {
    throw "APK not found: $ApkFile"
}

$digest = (Get-FileHash -Algorithm SHA256 -Path $ApkFile).Hash.ToLowerInvariant()
$apkUrl = "https://github.com/$Repo/releases/download/$Tag/$asset"

$manifest = [ordered]@{
    versionCode = $VersionCode
    versionName = $VersionName
    publishedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    changelog   = $Changelog
    apkUrl      = $apkUrl
    apkSha256   = $digest
}

$json = $manifest | ConvertTo-Json -Depth 5
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutFile, $json + "`n", $utf8NoBom)
Write-Host "Wrote $OutFile for version $VersionName+$VersionCode (tag $Tag, apk $(Split-Path -Leaf $ApkFile))"
