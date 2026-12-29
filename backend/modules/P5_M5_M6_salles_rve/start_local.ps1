# Script de démarrage local P5 (Windows — PostgreSQL 15 portable + FastAPI + Frontend)
$ErrorActionPreference = "Stop"

$pgBin  = "$env:LOCALAPPDATA\Programs\PostgreSQL15\pgsql\bin"
$pgData = "$env:LOCALAPPDATA\Programs\PostgreSQL15\data"
$pgLog  = "$env:LOCALAPPDATA\Programs\PostgreSQL15\postgres.log"
$repo   = (Resolve-Path "$PSScriptRoot\..\..\..").Path

$backendDir  = Join-Path $repo "backend"
$frontendDir = Join-Path $repo "frontend\modules\P5_M5_M6_salles_rve"

if (Test-Path "$pgBin\pg_isready.exe") {
    & "$pgBin\pg_isready.exe" -h localhost -p 5432 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host ">>> Démarrage de PostgreSQL 15 (port 5432)..."
        & "$pgBin\pg_ctl.exe" -D $pgData -l $pgLog -o "-p 5432" start
        Start-Sleep -Seconds 2
    } else {
        Write-Host ">>> PostgreSQL 15 déjà actif sur localhost:5432."
    }
} else {
    Write-Warning "PostgreSQL 15 portable non trouvé dans $pgBin. Assurez-vous que votre serveur PostgreSQL 15 tourne sur le port 5432."
}

$apiListening = Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue
if (-not $apiListening) {
    Write-Host ">>> Lancement de l'API FastAPI P5 (http://127.0.0.1:8000/docs)..."
    Start-Process powershell -WorkingDirectory $backendDir -ArgumentList @(
        "-NoExit",
        "-Command",
        "python -m uvicorn modules.P5_M5_M6_salles_rve.app:app --reload --host 127.0.0.1 --port 8000"
    )
} else {
    Write-Host ">>> API FastAPI déjà active sur le port 8000."
}

$frontListening = Get-NetTCPConnection -LocalPort 5173 -State Listen -ErrorAction SilentlyContinue
if (-not $frontListening) {
    Write-Host ">>> Lancement du Frontend P5 (http://127.0.0.1:5173)..."
    Start-Process powershell -WorkingDirectory $frontendDir -ArgumentList @(
        "-NoExit",
        "-Command",
        "python -m http.server 5173 --bind 127.0.0.1"
    )
} else {
    Write-Host ">>> Frontend déjà actif sur le port 5173."
}

Write-Host ">>> Tout est prêt ! Ouvrez http://127.0.0.1:5173"
