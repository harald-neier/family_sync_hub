$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
function Run-Flutter {
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter failed: $args ($LASTEXITCODE)" }
}
Run-Flutter pub get
Run-Flutter analyze
Run-Flutter test
Run-Flutter build apk --debug --target-platform android-arm64
$version = ((Get-Content pubspec.yaml | Where-Object { $_ -match '^version:' }) -replace '^version:\s*','').Split('+')[0]
$dest = Join-Path $PSScriptRoot "family_sync_hub-$version.apk"
Copy-Item 'build/app/outputs/flutter-apk/app-debug.apk' $dest -Force
Write-Host "APK: $dest"
