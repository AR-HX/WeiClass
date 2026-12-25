$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'WeiClass/signing'
$env:WEICLASS_KEYSTORE = Join-Path $dir 'release.p12'
Push-Location (Join-Path $PSScriptRoot '..')
try {
    $secret = Get-Content -LiteralPath (Join-Path $dir 'release.dpapi') -Raw | ConvertTo-SecureString
    $env:WEICLASS_KEY_PASSWORD = [System.Net.NetworkCredential]::new('', $secret).Password
    $symbols = Join-Path $dir ('symbols/' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    flutter build apk --release --obfuscate --split-debug-info=$symbols @args
    if ($LASTEXITCODE) { throw 'APK build failed' }
    $apk = 'build/app/outputs/flutter-apk/app-release.apk'
    $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { $env:ANDROID_SDK_ROOT }
    $bt = Get-ChildItem (Join-Path $sdk 'build-tools/*/apksigner.bat') | Sort-Object FullName -Descending | Select-Object -First 1
    if (!$bt) { throw 'Android SDK build tools not found' }
    $cert = & $bt.FullName verify --print-certs $apk
    if ($LASTEXITCODE -or !($cert -match 'certificate SHA-256 digest: ec12d5b298072e34bddfe21ce7d07976def3235cc864b5355b4f2dfdf75930b1$')) { throw 'Unexpected release certificate' }
    $manifest = & (Join-Path $bt.DirectoryName 'aapt.exe') dump badging $apk
    if ($LASTEXITCODE -or !$manifest[0].StartsWith("package: name='com.arhx.weiclass' ")) { throw 'Unexpected package' }
    Copy-Item -LiteralPath 'build/app/outputs/mapping/release/mapping.txt' -Destination $symbols
} finally {
    Remove-Item Env:WEICLASS_KEY_PASSWORD -ErrorAction SilentlyContinue
    Remove-Item Env:WEICLASS_KEYSTORE -ErrorAction SilentlyContinue
    Pop-Location
}
