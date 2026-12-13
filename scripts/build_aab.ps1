[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('client', 'driver', 'pro')]
    [string]$Flavor
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$entryPoints = @{
    client = 'lib/main_client.dart'
    driver = 'lib/main_driver.dart'
    pro = 'lib/main_pro.dart'
}

Push-Location $root
try {
    flutter build appbundle --release --flavor $Flavor `
        -t $entryPoints[$Flavor] `
        --dart-define-from-file=env/staging.json
    if ($LASTEXITCODE -ne 0) {
        throw "Build AAB $Flavor failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}
