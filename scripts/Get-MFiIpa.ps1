# Download a Little Globe MFi run with GitHub CLI and decrypt locally with OpenSSL 3.
param(
    [Parameter(Mandatory, Position = 0)]
    [uint64]$RunId
)

$ErrorActionPreference = 'Stop'
$keyDir = Join-Path $env:LOCALAPPDATA 'LittleGlobe\redcatH-location'
$key = Get-Item -LiteralPath (Join-Path $keyDir 'recipient.key')
$cert = Get-Item -LiteralPath (Join-Path $keyDir 'recipient.pem')
$output = Join-Path $PSScriptRoot "..\build\$RunId"
if (Test-Path -Path "$output\*.ipa") { throw "An IPA already exists in $output" }

$previousProxy = $env:HTTPS_PROXY
try {
    # gh does not pick up the Windows proxy settings automatically.
    if (-not $previousProxy) {
        $api = [uri]'https://api.github.com/'
        $proxy = [System.Net.WebRequest]::DefaultWebProxy
        if ($proxy -and -not $proxy.IsBypassed($api)) {
            $env:HTTPS_PROXY = $proxy.GetProxy($api).AbsoluteUri
        }
    }
    gh run download $RunId -R redcatH/location -p 'LittleGlobe-MFi-*-unsigned' -D $output
    if ($LASTEXITCODE) { throw 'Failed to download the encrypted MFi artifact.' }
} finally {
    $env:HTTPS_PROXY = $previousProxy
}

$files = @(Get-ChildItem -LiteralPath $output -Recurse -File -Filter 'LittleGlobe-MFi-*-unsigned.ipa.cms')
if ($files.Count -ne 1) { throw 'Expected one encrypted IPA for this run.' }
$ipa = Join-Path $output $files[0].BaseName

# OpenSSL can write partial plaintext before checking the authentication tag.
$temp = Join-Path $output ([IO.Path]::GetRandomFileName())
try {
    openssl cms -decrypt -binary -inform DER -in $files[0].FullName -recip $cert.FullName -inkey $key.FullName -out $temp
    if ($LASTEXITCODE) { throw 'IPA decryption failed.' }
    Move-Item -LiteralPath $temp -Destination $ipa
    (Get-Item -LiteralPath $ipa).FullName
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
}
