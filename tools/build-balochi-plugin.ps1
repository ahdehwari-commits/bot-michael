$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$pluginDir = Join-Path $repoRoot "examples\plugins\balochi-brain"
$packager = Join-Path $repoRoot "tools\package-mplugin.mjs"
$keyDir = Join-Path $env:USERPROFILE "MichaelPublisherKeys"
$keyPath = Join-Path $keyDir "balochi-publisher-ed25519.pem"
$outDir = [Environment]::GetFolderPath("Desktop")
$outFile = Join-Path $outDir "balochi-brain-0.2.2.mplugin"
$account = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$bstr = [IntPtr]::Zero

try {
  if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    throw "Node.js is required. Install the free Node.js LTS runtime, then rerun this script."
  }
  if (-not (Test-Path $pluginDir)) { throw "Plugin source folder not found: $pluginDir" }
  if (-not (Test-Path $packager)) { throw "Package tool not found: $packager" }

  New-Item -ItemType Directory -Force -Path $keyDir | Out-Null
  & icacls $keyDir /inheritance:r /grant:r "$($account):(OI)(CI)F" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not restrict publisher-key folder permissions." }

  $securePassphrase = Read-Host "Enter a strong passphrase (at least 16 characters) for the permanent publisher key" -AsSecureString
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassphrase)
  $env:MICHAEL_PLUGIN_KEY_PASSPHRASE = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
  if ($env:MICHAEL_PLUGIN_KEY_PASSPHRASE.Length -lt 16) { throw "Passphrase must contain at least 16 characters." }

  if (-not (Test-Path $keyPath)) {
    Write-Host "Creating the permanent encrypted Ed25519 publisher key locally..."
    & node $packager --generate-key $keyPath
    if ($LASTEXITCODE -ne 0) { throw "Publisher key generation failed." }
  }
  & icacls $keyPath /inheritance:r /grant:r "$($account):F" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Could not restrict private-key file permissions." }

  $publicKeyHex = (& node -e "const fs=require('fs'),c=require('crypto');const k=c.createPrivateKey({key:fs.readFileSync(process.argv[1]),passphrase:process.env.MICHAEL_PLUGIN_KEY_PASSPHRASE});const d=c.createPublicKey(k).export({type:'spki',format:'der'});process.stdout.write(d.subarray(-32).toString('hex'));" $keyPath).Trim()
  if ($LASTEXITCODE -ne 0 -or $publicKeyHex -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Could not derive the Ed25519 public key. Check the passphrase and key file."
  }
  $publicBytes = New-Object byte[] 32
  for ($i = 0; $i -lt 32; $i++) {
    $publicBytes[$i] = [Convert]::ToByte($publicKeyHex.Substring($i * 2, 2), 16)
  }
  $publicKeyBase64 = [Convert]::ToBase64String($publicBytes)

  if (Test-Path $outFile) {
    throw "Output already exists; move or rename it first: $outFile"
  }
  Write-Host "Validating plugin source..."
  & node $packager --check $pluginDir
  if ($LASTEXITCODE -ne 0) { throw "Plugin source validation failed." }

  Write-Host "Building signed .mplugin package..."
  & node $packager $pluginDir $outFile $keyPath
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $outFile)) { throw "Signed package creation failed." }

  $hash = (Get-FileHash -Algorithm SHA256 $outFile).Hash.ToLowerInvariant()
  Write-Host ""
  Write-Host "SIGNED_PLUGIN=$outFile"
  Write-Host "PLUGIN_SHA256=$hash"
  Write-Host "PUBLISHER_ID=org.michael.balochi"
  Write-Host "PUBLISHER_KEY_ID=balochi-ed25519-2026"
  Write-Host "PUBLISHER_PUBLIC_KEY_BASE64=$publicKeyBase64"
  Write-Host ""
  Write-Host "IMPORTANT: The encrypted private key stays in $keyDir. Never upload it, commit it, or send it in chat."
  Write-Host "Back up the encrypted key and its passphrase securely. Future plugin updates must use this exact same key."
}
finally {
  Remove-Item Env:\MICHAEL_PLUGIN_KEY_PASSPHRASE -ErrorAction SilentlyContinue
  if ($bstr -ne [IntPtr]::Zero) {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
  }
}
