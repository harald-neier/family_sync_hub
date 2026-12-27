param(
    [string]$KeystorePath = (Join-Path $env:USERPROFILE '.family-sync-signing\family-sync-upload.p12'),
    [string]$KeyAlias = 'family-sync-upload'
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Run-Flutter {
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter failed ($LASTEXITCODE): $args" }
}
function Find-JavaTool([string]$Name) {
    if ($env:JAVA_HOME) {
        $candidate = Join-Path $env:JAVA_HOME "bin\$Name.exe"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return (Get-Command $Name -ErrorAction Stop).Source
}

if (!(Test-Path -LiteralPath $KeystorePath -PathType Leaf)) {
    throw "Upload key missing: $KeystorePath. See PLAY_STORE.md (one-time key creation). Never regenerate an existing upload key."
}
$KeystorePath = (Resolve-Path -LiteralPath $KeystorePath).ProviderPath
$jarsigner = Find-JavaTool 'jarsigner'
$keytool = Find-JavaTool 'keytool'
$versionText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'pubspec.yaml'))
$m = [regex]::Match($versionText, '(?m)^version:[ \t]*([0-9]+\.[0-9]+\.[0-9]+)\+([1-9][0-9]*)[ \t]*\r?$')
if (!$m.Success) { throw 'Expected version: X.Y.Z+BUILD in pubspec.yaml.' }
$version = $m.Groups[1].Value
$build = $m.Groups[2].Value
if ([long]$build -gt 2100000000) { throw 'Android build number too large.' }
$gradle = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'android/app/build.gradle.kts'))
if ($gradle -notmatch 'applicationId\s*=\s*"at\.familysynchub\.family_sync_hub"' -or
    $gradle -notmatch 'signingConfig\s*=\s*signingConfigs\.getByName\("play"\)' -or
    $gradle -match 'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)') {
    throw 'Unexpected hub application ID or release signing configuration.'
}

# Tests run without signing secrets. Do not publish the separate test client.
Run-Flutter pub get
Run-Flutter analyze lib test
Run-Flutter test

$password = Read-Host 'Family Sync Hub upload keystore password' -AsSecureString
if ($password.Length -eq 0) { throw 'Empty password.' }
$names = @('FSH_UPLOAD_STORE','FSH_UPLOAD_ALIAS','FSH_UPLOAD_STORE_PASSWORD','FSH_UPLOAD_KEY_PASSWORD','GRADLE_OPTS')
$old = @{}
foreach ($name in $names) { $old[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
$ptr = [IntPtr]::Zero
try {
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    $env:FSH_UPLOAD_STORE = $KeystorePath
    $env:FSH_UPLOAD_ALIAS = $KeyAlias
    $env:FSH_UPLOAD_STORE_PASSWORD = $plain
    # PKCS12 generated as described in PLAY_STORE.md uses the same password.
    $env:FSH_UPLOAD_KEY_PASSWORD = $plain
    # Do not let a long-lived Gradle daemon retain a build's environment.
    $env:GRADLE_OPTS = ($old['GRADLE_OPTS'] + ' -Dorg.gradle.daemon=false').Trim()

    # Preflight alias/password without exposing the password as an argument.
    & $keytool -list -keystore $KeystorePath -storetype PKCS12 -storepass:env FSH_UPLOAD_STORE_PASSWORD -alias $KeyAlias | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Upload keystore password or alias is incorrect.' }

    $bundle = Join-Path $PSScriptRoot 'build/app/outputs/bundle/release/app-release.aab'
    # Remove only generated intermediate output, never a previous final AAB.
    if (Test-Path -LiteralPath $bundle) { Remove-Item -LiteralPath $bundle -Force }
    Run-Flutter build appbundle --release "--build-name=$version" "--build-number=$build"
    if (!(Test-Path -LiteralPath $bundle -PathType Leaf)) { throw 'Expected release AAB was not generated.' }

    # jarsigner can exit 0 for an unsigned archive; also check its output.
    $verify = & $jarsigner '-J-Duser.language=en' '-J-Duser.country=US' -verify -keystore $KeystorePath -storetype PKCS12 -storepass:env FSH_UPLOAD_STORE_PASSWORD $bundle $KeyAlias
    $rc = $LASTEXITCODE
    if ($rc -ne 0 -or ($verify -join "`n") -notmatch '(?im)^jar verified\.' -or ($verify -join "`n") -match '(?i)unsigned entries|jar is unsigned|not signed by the specified alias') {
        throw 'Bundle signing verification failed. Nothing copied to the root.'
    }

    # Compare certificate SHA-256 fingerprints of keystore alias and AAB.
    $expected = & $keytool '-J-Duser.language=en' '-J-Duser.country=US' -list -v -keystore $KeystorePath -storetype PKCS12 -storepass:env FSH_UPLOAD_STORE_PASSWORD -alias $KeyAlias
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read upload certificate.' }
    $actual = & $keytool '-J-Duser.language=en' '-J-Duser.country=US' -printcert -jarfile $bundle
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read bundle certificate.' }
    $expectedHash = [regex]::Match(($expected -join "`n"), '(?im)^\s*SHA256:\s*([0-9A-F:]{95})\s*$')
    $actualHash = [regex]::Match(($actual -join "`n"), '(?im)^\s*SHA256:\s*([0-9A-F:]{95})\s*$')
    if (!$expectedHash.Success -or !$actualHash.Success -or $expectedHash.Groups[1].Value -ne $actualHash.Groups[1].Value) {
        throw 'Bundle certificate does not match the selected upload certificate.'
    }

    $output = Join-Path $PSScriptRoot "family_sync_hub_${version}-build${build}_play.aab"
    Copy-Item -LiteralPath $bundle -Destination $output -Force
    Write-Host "Verified signed AAB: $output"
    Write-Host "SHA-256: $((Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash)"
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $old[$name], 'Process') }
    if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    $plain = $null
    $password.Dispose()
}
