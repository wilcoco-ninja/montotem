[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('client', 'admin')]
    [string]$App
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$entryPoints = @{
    client = 'lib/main_client.dart'
    admin = 'lib/main_admin.dart'
}

$config = if ($App -eq 'client') {
    @{
        Name = 'MonTotem'
        ShortName = 'MonTotem'
        Description = 'MonTotem — zémidjan, cloboto, kloboto, dépannage et SOS au Bénin.'
        BackgroundColor = '#0B2545'
        ThemeColor = '#0B2545'
        AssetRoot = Join-Path $root 'web'
    }
}
else {
    @{
        Name = 'MonTotem Admin'
        ShortName = 'MonTotem Admin'
        Description = 'Console d’administration MonTotem.'
        BackgroundColor = '#0B2545'
        ThemeColor = '#0B2545'
        AssetRoot = Join-Path $root 'web/admin'
    }
}

$requiredAssets = @(
    'favicon.png',
    'icons/Icon-192.png',
    'icons/Icon-512.png',
    'icons/Icon-maskable-192.png',
    'icons/Icon-maskable-512.png'
)

Push-Location $root
try {
    flutter build web `
        -t $entryPoints[$App] `
        --dart-define-from-file=env/staging.json
    if ($LASTEXITCODE -ne 0) {
        throw "Build web $App failed with exit code $LASTEXITCODE."
    }

    foreach ($asset in $requiredAssets) {
        $source = Join-Path $config.AssetRoot $asset
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
            throw "Missing $App web asset: $source"
        }
    }

    $output = Join-Path $root 'build/web'
    Copy-Item -LiteralPath (Join-Path $config.AssetRoot 'favicon.png') `
        -Destination (Join-Path $output 'favicon.png') `
        -Force
    $outputIcons = Join-Path $output 'icons'
    New-Item -ItemType Directory -Path $outputIcons -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $config.AssetRoot 'icons/*') `
        -Destination $outputIcons `
        -Force

    $manifest = [ordered]@{
        name = $config.Name
        short_name = $config.ShortName
        start_url = '.'
        display = 'standalone'
        background_color = $config.BackgroundColor
        theme_color = $config.ThemeColor
        description = $config.Description
        orientation = 'portrait-primary'
        prefer_related_applications = $false
        icons = @(
            @{
                src = 'icons/Icon-192.png'
                sizes = '192x192'
                type = 'image/png'
            },
            @{
                src = 'icons/Icon-512.png'
                sizes = '512x512'
                type = 'image/png'
            },
            @{
                src = 'icons/Icon-maskable-192.png'
                sizes = '192x192'
                type = 'image/png'
                purpose = 'maskable'
            },
            @{
                src = 'icons/Icon-maskable-512.png'
                sizes = '512x512'
                type = 'image/png'
                purpose = 'maskable'
            }
        )
    }
    $manifest | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath (Join-Path $output 'manifest.json') -Encoding utf8

    $indexPath = Join-Path $output 'index.html'
    $index = Get-Content -LiteralPath $indexPath -Raw
    $index = $index -replace '<meta name="description" content="[^"]*">', `
        "<meta name=`"description`" content=`"$($config.Description)`">"
    $index = $index -replace '<meta name="apple-mobile-web-app-title" content="[^"]*">', `
        "<meta name=`"apple-mobile-web-app-title`" content=`"$($config.ShortName)`">"
    $index = $index -replace '<title>[^<]*</title>', `
        "<title>$($config.Name)</title>"

    if ($App -eq 'admin') {
        $robots = "User-agent: *`nDisallow: /`n"
        Set-Content -LiteralPath (Join-Path $output 'robots.txt') `
            -Value $robots `
            -Encoding ascii

        $noindex = '  <meta name="robots" content="noindex, nofollow">'
        if ($index -notmatch '<meta name="robots"') {
            $index = $index -replace '</head>', "$noindex`n</head>"
        }
    }

    Set-Content -LiteralPath $indexPath -Value $index -Encoding utf8
}
finally {
    Pop-Location
}
