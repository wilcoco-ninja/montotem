[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

# Chaque marqueur doit identifier un service ou un texte d'une autre
# application, pas une dépendance partagée du noyau.
$interdictions = @{
    main_client = @(
        @{ Chaine = 'admin_a_un_poste'; Justification = 'RPC de contrôle d’accès réservé à l’admin.' }
        @{ Chaine = 'admin_contexte_courant'; Justification = 'RPC de contexte RBAC réservé à l’admin.' }
        @{ Chaine = 'admin_role_definitions_lister'; Justification = 'RPC de gestion des rôles réservé à l’admin.' }
        @{ Chaine = 'pro_declarer_metier'; Justification = 'RPC d’ajout de métier réservé au profil Pro.' }
        @{ Chaine = 'pro_document'; Justification = 'Type d’entrée outbox des justificatifs Pro.' }
        @{ Chaine = 'pro_stock_utilisation'; Justification = 'Type d’entrée outbox du stock Pro.' }
        @{ Chaine = 'pro_dossier'; Justification = 'Type d’entrée outbox des dossiers Pro.' }
        @{ Chaine = 'definir_disponibilite'; Justification = 'RPC de disponibilité conducteur.' }
        @{ Chaine = 'update_driver_location'; Justification = 'RPC de position GPS réservé au Driver.' }
        @{ Chaine = 'Espace conducteur'; Justification = 'Texte d’accueil propre au Driver.' }
    )
    main_pro = @(
        @{ Chaine = 'admin_a_un_poste'; Justification = 'RPC de contrôle d’accès réservé à l’admin.' }
        @{ Chaine = 'admin_contexte_courant'; Justification = 'RPC de contexte RBAC réservé à l’admin.' }
        @{ Chaine = 'admin_role_definitions_lister'; Justification = 'RPC de gestion des rôles réservé à l’admin.' }
        @{ Chaine = 'update_driver_location'; Justification = 'RPC de position GPS réservé au Driver.' }
        @{ Chaine = 'Espace conducteur'; Justification = 'Texte d’accueil propre au Driver.' }
        @{ Chaine = 'Où allez-vous ou de quel service avez-vous besoin ?'; Justification = 'Texte de recherche propre à l’accueil client.' }
    )
    main_driver = @(
        @{ Chaine = 'admin_a_un_poste'; Justification = 'RPC de contrôle d’accès réservé à l’admin.' }
        @{ Chaine = 'admin_contexte_courant'; Justification = 'RPC de contexte RBAC réservé à l’admin.' }
        @{ Chaine = 'admin_role_definitions_lister'; Justification = 'RPC de gestion des rôles réservé à l’admin.' }
        @{ Chaine = 'pro_declarer_metier'; Justification = 'RPC d’ajout de métier réservé au profil Pro.' }
        @{ Chaine = 'pro_document'; Justification = 'Type d’entrée outbox des justificatifs Pro.' }
        @{ Chaine = 'pro_stock_utilisation'; Justification = 'Type d’entrée outbox du stock Pro.' }
        @{ Chaine = 'pro_dossier'; Justification = 'Type d’entrée outbox des dossiers Pro.' }
        @{ Chaine = 'Où allez-vous ou de quel service avez-vous besoin ?'; Justification = 'Texte de recherche propre à l’accueil client.' }
    )
    main_admin = @(
        @{ Chaine = 'pro_declarer_metier'; Justification = 'RPC d’ajout de métier réservé au profil Pro.' }
        @{ Chaine = 'pro_document'; Justification = 'Type d’entrée outbox des justificatifs Pro.' }
        @{ Chaine = 'pro_stock_utilisation'; Justification = 'Type d’entrée outbox du stock Pro.' }
        @{ Chaine = 'pro_dossier'; Justification = 'Type d’entrée outbox des dossiers Pro.' }
        @{ Chaine = 'definir_disponibilite'; Justification = 'RPC de disponibilité réservé aux profils transporteur.' }
        @{ Chaine = 'update_driver_location'; Justification = 'RPC de position GPS réservé au Driver.' }
        @{ Chaine = 'Espace conducteur'; Justification = 'Texte d’accueil propre au Driver.' }
        @{ Chaine = 'Où allez-vous ou de quel service avez-vous besoin ?'; Justification = 'Texte de recherche propre à l’accueil client.' }
    )
}

$pointsEntree = [ordered]@{
    main_client = 'lib/main_client.dart'
    main_pro = 'lib/main_pro.dart'
    main_driver = 'lib/main_driver.dart'
    main_admin = 'lib/main_admin.dart'
}

$sortie = Join-Path $root 'build'
$violations = 0

Push-Location $root
try {
    foreach ($application in $pointsEntree.Keys) {
        $entryPoint = $pointsEntree[$application]
        Write-Output "Build $application ($entryPoint)"
        flutter build web --release `
            -t $entryPoint `
            --dart-define-from-file=env/staging.json
        if ($LASTEXITCODE -ne 0) {
            throw "Build web $application failed with exit code $LASTEXITCODE."
        }

        $bundle = Join-Path $sortie 'web\main.dart.js'
        if (-not (Test-Path -LiteralPath $bundle -PathType Leaf)) {
            throw "Flutter web bundle was not created: $bundle"
        }
        $verificationBundle = Join-Path $sortie "verif_$application.js"
        Copy-Item -LiteralPath $bundle -Destination $verificationBundle -Force
        $javascript = [System.IO.File]::ReadAllText($verificationBundle)

        foreach ($marker in $interdictions[$application]) {
            $present = $javascript.Contains($marker.Chaine)
            if ($present) {
                $violations++
                Write-Output "FORBIDDEN $application | $($marker.Chaine) | PRESENT | $($marker.Justification)"
            }
            else {
                Write-Output "OK $application | $($marker.Chaine) | absent | $($marker.Justification)"
            }
        }
    }
}
finally {
    Pop-Location
}

if ($violations -gt 0) {
    Write-Output "$violations forbidden marker(s) found in the application bundles."
    exit 1
}

Write-Output 'No forbidden markers found.'
