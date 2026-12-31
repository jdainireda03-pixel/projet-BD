<#
.SYNOPSIS
    Construit le livrable Windows autonome ENSET-VieEtudiante-Setup.exe.

.DESCRIPTION
    Étapes :
      1. Build React/Vite (frontend/dist)
      2. Téléchargement et allègement des binaires portables PostgreSQL 15 Windows x64 (EDB)
      3. Génération de l'icône desktop/app.ico depuis frontend/public/enset-logo.png
      4. Packaging PyInstaller (--onedir) -> dist/ENSET-VieEtudiante/
      5. Copie de pgsql/ dans dist/ENSET-VieEtudiante/pgsql/
      6. Compilation Inno Setup -> dist/ENSET-VieEtudiante-Setup.exe (si ISCC.exe est disponible)
#>
param(
    [string]$PgVersion = "15.20-4",
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$DesktopDir = Join-Path $RootDir "desktop"
$BuildDir = Join-Path $DesktopDir "build_cache"
$DistAppDir = Join-Path $RootDir "dist\ENSET-VieEtudiante"
$PgZip = Join-Path $BuildDir "postgresql-$PgVersion-windows-x64-binaries.zip"
$PgExtractDir = Join-Path $BuildDir "pg_extract"
$PgTrimmedDir = Join-Path $BuildDir "pgsql"

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

Write-Host ">>> [1/6] Build frontend React/Vite..." -ForegroundColor Cyan
Push-Location (Join-Path $RootDir "frontend")
try {
    npm ci
    if ($LASTEXITCODE -ne 0) { throw "npm ci failed" }
    npm run build
    if ($LASTEXITCODE -ne 0) { throw "npm run build failed" }
} finally {
    Pop-Location
}

Write-Host ">>> [2/6] Installation des dépendances Python (API + Desktop)..." -ForegroundColor Cyan
python -m pip install --upgrade pip
python -m pip install -r (Join-Path $RootDir "backend\requirements.txt") -r (Join-Path $DesktopDir "requirements-desktop.txt")

Write-Host ">>> [3/6] Téléchargement et allègement de PostgreSQL $PgVersion portable..." -ForegroundColor Cyan
if (-not (Test-Path $PgTrimmedDir)) {
    if (-not (Test-Path $PgZip)) {
        $PgUrl = "https://get.enterprisedb.com/postgresql/postgresql-$PgVersion-windows-x64-binaries.zip"
        Write-Host "    URL : $PgUrl"
        try {
            Invoke-WebRequest -Uri $PgUrl -OutFile $PgZip -UseBasicParsing
        } catch {
            Write-Warning "URL épinglée indisponible ($PgUrl). Recherche de la dernière version 15.x..."
            $indexHtml = (Invoke-WebRequest -Uri "https://get.enterprisedb.com/postgresql/" -UseBasicParsing).Content
            $pgMatches = [regex]::Matches($indexHtml, "postgresql-(15\.\d+-\d+)-windows-x64-binaries\.zip")
            if ($pgMatches.Count -eq 0) { throw "Impossible de trouver une archive PostgreSQL 15 Windows x64." }
            $latest = $pgMatches[$pgMatches.Count - 1].Groups[1].Value
            $PgUrl = "https://get.enterprisedb.com/postgresql/postgresql-$latest-windows-x64-binaries.zip"
            Write-Host "    Fallback URL : $PgUrl"
            Invoke-WebRequest -Uri $PgUrl -OutFile $PgZip -UseBasicParsing
        }
    }

    if (Test-Path $PgExtractDir) { Remove-Item -Recurse -Force $PgExtractDir }
    Expand-Archive -Path $PgZip -DestinationPath $PgExtractDir -Force

    $ExtractedPgsql = Join-Path $PgExtractDir "pgsql"
    New-Item -ItemType Directory -Force -Path $PgTrimmedDir | Out-Null

    # Conserver uniquement le strict nécessaire (bin, lib, share) sans pgAdmin/doc/include/symbols
    foreach ($sub in @("bin", "lib", "share")) {
        Copy-Item -Recurse -Force (Join-Path $ExtractedPgsql $sub) (Join-Path $PgTrimmedDir $sub)
    }
    foreach ($drop in @("pgAdmin 4", "doc", "include", "symbols", "StackBuilder")) {
        $p = Join-Path $PgTrimmedDir $drop
        if (Test-Path $p) { Remove-Item -Recurse -Force $p }
    }
    # Supprimer les binaires/PDB inutiles pour alléger l'installateur
    Get-ChildItem -Path $PgTrimmedDir -Recurse -Include "*.pdb", "pgadmin*", "stackbuilder*" | Remove-Item -Force -ErrorAction SilentlyContinue
}

Write-Host ">>> [4/6] Génération de desktop/app.ico..." -ForegroundColor Cyan
$LogoSrc = Join-Path $RootDir "frontend\public\enset-logo.png"
$IconDst = Join-Path $DesktopDir "app.ico"
python -c "from PIL import Image; img = Image.open(r'$LogoSrc').convert('RGBA'); side = max(img.size); canvas = Image.new('RGBA', (side, side), (255,255,255,0)); canvas.paste(img, ((side-img.width)//2, (side-img.height)//2), img); canvas.save(r'$IconDst', format='ICO', sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])"

Write-Host ">>> [5/6] Packaging PyInstaller (--onedir)..." -ForegroundColor Cyan
Push-Location $RootDir
try {
    if (Test-Path $DistAppDir) { Remove-Item -Recurse -Force $DistAppDir }
    pyinstaller --clean --noconfirm (Join-Path $DesktopDir "enset_app.spec")
    if ($LASTEXITCODE -ne 0) { throw "PyInstaller failed" }
} finally {
    Pop-Location
}

Write-Host "    Copie de pgsql/ dans $DistAppDir\pgsql..."
Copy-Item -Recurse -Force $PgTrimmedDir (Join-Path $DistAppDir "pgsql")

if ($SkipInstaller) {
    Write-Host ">>> Build terminé (sans installateur Inno Setup) : $DistAppDir" -ForegroundColor Green
    exit 0
}

Write-Host ">>> [6/6] Compilation de l'installateur Inno Setup..." -ForegroundColor Cyan
$Iscc = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if (-not $Iscc) {
    $FallbackIscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
    if (Test-Path $FallbackIscc) { $Iscc = $FallbackIscc }
}
if (-not $Iscc) {
    throw "ISCC.exe (Inno Setup 6) introuvable. Installez Inno Setup 6 ou relancez avec -SkipInstaller."
}

$IsccPath = if ($Iscc -is [System.Management.Automation.CommandInfo]) { $Iscc.Source } else { $Iscc }
& $IsccPath (Join-Path $DesktopDir "installer.iss")
if ($LASTEXITCODE -ne 0) { throw "Inno Setup compilation failed" }

Write-Host ">>> Installateur généré : $(Join-Path $RootDir 'dist\ENSET-VieEtudiante-Setup.exe')" -ForegroundColor Green
