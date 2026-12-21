# Run once on Windows. Keep this directory for all updates to the private APK.
$ErrorActionPreference = 'Stop'
$directory = Join-Path $HOME '.android\eve-capsuleer'
if (Test-Path -LiteralPath $directory) {
    throw "Signing directory already exists. Restore or reuse its key instead of replacing it."
}
$keytool = if ($env:JAVA_HOME) {
    Join-Path $env:JAVA_HOME 'bin\keytool.exe'
} else {
    Join-Path $env:ProgramFiles 'Android\Android Studio\jbr\bin\keytool.exe'
}
if (-not (Test-Path -LiteralPath $keytool)) {
    throw "Set JAVA_HOME to a JDK before creating the signing key."
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
$acl = [Security.AccessControl.DirectorySecurity]::new()
$acl.SetAccessRuleProtection($true, $false)
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
    $identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
))
New-Item -ItemType Directory -Path $directory | Out-Null
Set-Acl -LiteralPath $directory -AclObject $acl

$store = Join-Path $directory 'capsuleer.p12'
$config = Join-Path $directory 'key.properties'
$random = [Security.Cryptography.RandomNumberGenerator]::Create()
try {
    $bytes = New-Object byte[] 32
    $random.GetBytes($bytes)
    $env:CAPSULEER_NEW_KEY_PASSWORD = [Convert]::ToBase64String($bytes)
    & $keytool -genkeypair -keystore $store -storetype PKCS12 -alias capsuleer -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=EVE Capsuleer Private Testing' -storepass:env CAPSULEER_NEW_KEY_PASSWORD
    if ($LASTEXITCODE) { throw 'Could not generate the private signing key.' }
    [IO.File]::WriteAllText($config, "storePassword=$env:CAPSULEER_NEW_KEY_PASSWORD", [Text.Encoding]::ASCII)
    Write-Output "Keep a secure backup of both files in $directory."
} finally {
    $random.Dispose()
    Remove-Item Env:CAPSULEER_NEW_KEY_PASSWORD -ErrorAction SilentlyContinue
}
