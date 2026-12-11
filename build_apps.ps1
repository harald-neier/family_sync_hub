$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
function Run-Flutter {
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter failed: $args ($LASTEXITCODE)" }
}
Run-Flutter pub get
Run-Flutter analyze lib test
Run-Flutter test
Run-Flutter build apk --debug --target-platform android-arm64
$version = ((Get-Content pubspec.yaml | Where-Object { $_ -match '^version:' }) -replace '^version:\s*','').Split('+')[0]
$dest = Join-Path $PSScriptRoot "family_sync_hub-$version.apk"
Copy-Item 'build/app/outputs/flutter-apk/app-debug.apk' $dest -Force
Write-Host "APK: $dest"
$client = Join-Path $PSScriptRoot 'apps/family_sync_client'
if (!(Test-Path "$client/android/app/build.gradle.kts")) {
    Run-Flutter create --org at.familysynchub --platforms=android --project-name family_sync_client $client
}
Copy-Item "$PSScriptRoot/client_overlay/pubspec.yaml" "$client/pubspec.yaml" -Force
Copy-Item "$PSScriptRoot/client_overlay/lib/main.dart.template" "$client/lib/main.dart" -Force
Copy-Item "$PSScriptRoot/client_overlay/test/widget_test.dart.template" "$client/test/widget_test.dart" -Force
$manifest = "$client/android/app/src/main/AndroidManifest.xml"
$xml = [IO.File]::ReadAllText($manifest)
foreach ($permission in @('INTERNET','CAMERA','ACCESS_NETWORK_STATE','CHANGE_WIFI_MULTICAST_STATE')) {
    if (!$xml.Contains("android.permission.$permission")) {
        $xml = $xml.Replace('<application', "<uses-permission android:name=`"android.permission.$permission`"/>`n    <application")
    }
}
$xml = $xml.Replace('android:label="family_sync_client"','android:label="Family Sync Client"')
[IO.File]::WriteAllText($manifest, $xml, [Text.UTF8Encoding]::new($false))
Push-Location $client
try {
    Run-Flutter pub get
    Run-Flutter analyze
    Run-Flutter test
    Run-Flutter build apk --debug --target-platform android-arm64
    Copy-Item 'build/app/outputs/flutter-apk/app-debug.apk' "$PSScriptRoot/family_sync_client-0.1.0.apk" -Force
} finally { Pop-Location }
