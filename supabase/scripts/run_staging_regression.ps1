[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z0-9]{20}$')]
    [string]$StagingProjectRef,

    [switch]$ConfirmStagingWrites
)

$ErrorActionPreference = 'Stop'
$ExpectedStagingProjectRef = 'qpnnnwxdafilvxbgtoro'
$ProductionProjectRef = 'pdreserswymykyekzrfe'
$LegacyProjectRef = 'zyjivkpmgzucfiubhbsg'

if ($StagingProjectRef -in @($ProductionProjectRef, $LegacyProjectRef)) {
    throw 'Refus : les références production et legacy sont interdites en écriture.'
}

if ($StagingProjectRef -ne $ExpectedStagingProjectRef) {
    throw 'Refus : la référence fournie ne correspond pas au staging confirmé.'
}

if ([string]::IsNullOrWhiteSpace($env:MONTOTEM_STAGING_PROJECT_REF)) {
    throw 'Définis MONTOTEM_STAGING_PROJECT_REF avec la référence staging confirmée.'
}

if ($env:MONTOTEM_STAGING_PROJECT_REF -in @($ProductionProjectRef, $LegacyProjectRef)) {
    throw 'Refus : la variable staging contient une référence interdite en écriture.'
}

if ($env:MONTOTEM_STAGING_PROJECT_REF -ne $ExpectedStagingProjectRef) {
    throw 'Refus : MONTOTEM_STAGING_PROJECT_REF ne correspond pas au staging confirmé.'
}

if ($StagingProjectRef -ne $env:MONTOTEM_STAGING_PROJECT_REF) {
    throw 'Refus : le paramètre ne correspond pas à MONTOTEM_STAGING_PROJECT_REF.'
}

if (-not $ConfirmStagingWrites) {
    throw 'Aucun test lancé. Confirme les écritures transactionnelles staging avec -ConfirmStagingWrites.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$linkedRefPath = Join-Path $repoRoot 'supabase\.temp\project-ref'

if (-not (Test-Path -LiteralPath $linkedRefPath -PathType Leaf)) {
    throw 'Projet Supabase non lié. Lie manuellement la CLI au projet staging avant ce test.'
}

$linkedProjectRef = (Get-Content -LiteralPath $linkedRefPath -Raw).Trim()
if ($linkedProjectRef -in @($ProductionProjectRef, $LegacyProjectRef)) {
    throw 'Refus : la CLI est liée à une référence interdite en écriture.'
}
if ($linkedProjectRef -ne $StagingProjectRef) {
    throw 'Refus : le projet lié ne correspond pas à la référence staging attendue.'
}

if (-not (Get-Command supabase -ErrorAction SilentlyContinue)) {
    throw 'Supabase CLI introuvable dans PATH.'
}

$testPaths = @(
    'supabase\tests\admin_roles_security_test.sql',
    'supabase\tests\ledger_wallet_kyc_test.sql',
    'supabase\tests\lot1_staging_guards_test.sql',
    'supabase\tests\public_provider_data_hardening_test.sql',
    'supabase\tests\rls_isolation_test.sql',
    'supabase\tests\sos_match_v2_test.sql',
    'supabase\tests\stock_pieces_test.sql'
)

$resolvedTests = foreach ($relativePath in $testPaths) {
    $path = Join-Path $repoRoot $relativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Suite de régression absente : $relativePath"
    }

    $sql = Get-Content -LiteralPath $path -Raw
    if ($sql -notmatch '(?im)^\s*begin\s*;') {
        throw "Refus : la suite ne commence pas de transaction : $relativePath"
    }
    if ($sql -notmatch '(?im)^\s*rollback\s*;') {
        throw "Refus : la suite ne termine pas par un rollback : $relativePath"
    }
    if ($sql -match '(?im)^\s*commit\s*;') {
        throw "Refus : la suite contient un COMMIT : $relativePath"
    }

    [pscustomobject]@{
        RelativePath = $relativePath
        FullPath     = $path
    }
}

Write-Host "Staging validé : $StagingProjectRef"
Write-Host 'Aucune migration ne sera appliquée. Les suites SQL sont transactionnelles.'

foreach ($test in $resolvedTests) {
    Write-Host "Exécution : $($test.RelativePath)"
    & supabase db query --remote=$StagingProjectRef --file $test.FullPath
    if ($LASTEXITCODE -ne 0) {
        throw "Échec de la suite : $($test.RelativePath) (code $LASTEXITCODE)"
    }
}

Write-Host 'Toutes les suites de régression staging ont réussi.'
