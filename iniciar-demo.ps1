# PeleAnalise (demo publicada) - levanta el servicio de IA y el tunel de ngrok con un solo comando.
# La web ya esta en Vercel y la base de datos en TiDB Cloud; en esta computadora solo corren estos dos.
#
# Uso:   doble clic en iniciar-demo.bat
#        powershell -ExecutionPolicy Bypass -File .\iniciar-demo.ps1          -> arranca lo que no este corriendo
#        powershell -ExecutionPolicy Bypass -File .\iniciar-demo.ps1 -Stop    -> detiene la IA y el tunel
#        ... -Ngrok "C:\ruta\ngrok.exe"                                       -> si no encuentra ngrok solo
#
# Requisitos (una sola vez): entorno de Python del proyecto y ngrok 3 con su authtoken ya registrado.
param(
  [switch]$Stop,
  [string]$Dominio = "confirm-stargazer-dismount.ngrok-free.dev",
  [int]$Puerto = 8001,
  [string]$Ngrok = ""
)

$ErrorActionPreference = "Continue"
$Root  = $PSScriptRoot
$AiDir = Join-Path $Root "python-ai"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Info($m) { Write-Host $m -ForegroundColor Cyan }
function Ok($m)   { Write-Host "  OK  $m" -ForegroundColor Green }
function Fail($m) { Write-Host "  ERROR  $m" -ForegroundColor Red }

function Get-PortPid($port) {
  (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1).OwningProcess
}

function Test-Health($url) {
  try {
    $r = Invoke-RestMethod "$url/health" -TimeoutSec 5 -Headers @{ "ngrok-skip-browser-warning" = "1" }
    return ($r.status -eq "ok")
  } catch { return $false }
}

# Abre el programa en su propia ventana, que se queda abierta para ver los mensajes
function Start-Window($exe, $argumentos, $carpeta) {
  Start-Process "powershell.exe" -WorkingDirectory $carpeta `
    -ArgumentList "-NoExit -NoProfile -ExecutionPolicy Bypass -Command `"& '$exe' $argumentos`""
}

if ($Stop) {
  $p = Get-PortPid $Puerto
  if ($p -and (Get-Process -Id $p).ProcessName -like "python*") { Stop-Process -Id $p -Force; Ok "IA detenida (PID $p)" }
  $n = Get-Process ngrok -ErrorAction SilentlyContinue
  if ($n) { $n | Stop-Process -Force; Ok "Tunel de ngrok detenido" }
  Write-Host "Ya puedes cerrar las ventanas que quedaron abiertas."
  return
}

# ---------- 1. Servicio de IA ----------
Info "1. Servicio de IA (puerto $Puerto)"
$local = "http://127.0.0.1:$Puerto"

if (Test-Health $local) {
  Ok "ya estaba corriendo (para reiniciarlo usa primero -Stop)"
} else {
  $ocupado = Get-PortPid $Puerto
  if ($ocupado) {
    Fail "El puerto $Puerto esta ocupado por otro programa que no responde (PID $ocupado). Cierralo y vuelve a intentar."
    return
  }

  # Primer entorno de Python que tenga instaladas las dependencias
  $py = @(
    "$AiDir\.venv-train", "$AiDir\venv", "$AiDir\.venv",
    "$env:USERPROFILE\pele_venv", "$env:USERPROFILE\.peleanalise\venv"
  ) | ForEach-Object { "$_\Scripts\python.exe" } | Where-Object {
    if (-not (Test-Path $_)) { return $false }
    & $_ -c "import importlib.util as u,sys; sys.exit(0 if all(u.find_spec(m) for m in ('fastapi','uvicorn','tensorflow')) else 1)" 2>$null
    $LASTEXITCODE -eq 0
  } | Select-Object -First 1

  if (-not $py) {
    Fail "No se encontro un entorno de Python con las dependencias. Ejecuta primero start.ps1 o instala python-ai\requirements.txt."
    return
  }

  Start-Window $py "-m uvicorn app.main:app --port $Puerto" $AiDir
  Write-Host "  Cargando el modelo (puede tardar uno o dos minutos)..."
  $listo = $false
  for ($i = 0; $i -lt 90 -and -not $listo; $i++) { Start-Sleep 2; $listo = Test-Health $local }
  if (-not $listo) { Fail "La IA no respondio. Revisa los mensajes en su ventana."; return }
  Ok "IA lista"
}

# ---------- 2. Tunel de ngrok ----------
Info "2. Tunel de ngrok ($Dominio)"
$publico = "https://$Dominio"

if (Test-Health $publico) {
  Ok "ya estaba en linea"
} else {
  $candidatos = if ($Ngrok) { @($Ngrok) } else {
    @(Get-ChildItem "$env:USERPROFILE\Downloads\ngrok*\ngrok.exe", "C:\ngrok\ngrok.exe" -ErrorAction SilentlyContinue |
        ForEach-Object FullName) +
    @(Get-Command ngrok -All -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object Source)
  }

  # Puede haber un ngrok viejo en el PATH: solo sirve la version 3
  $exe = $null; $menor = 0
  foreach ($c in $candidatos) {
    if (-not (Test-Path $c)) { continue }
    if ("$(& $c version 2>$null)" -match "version 3\.(\d+)") { $exe = $c; $menor = [int]$Matches[1]; break }
  }
  if (-not $exe) {
    Fail "No se encontro ngrok 3. Descargalo de https://ngrok.com/download en C:\ngrok, o indica la ruta con -Ngrok."
    return
  }

  # Un tunel anterior abierto impide usar el mismo dominio
  Get-Process ngrok -ErrorAction SilentlyContinue | Stop-Process -Force

  $opcion = if ($menor -ge 16) { "--url" } else { "--domain" }
  Start-Window $exe "http $opcion=$Dominio $Puerto" $Root

  $listo = $false
  for ($i = 0; $i -lt 15 -and -not $listo; $i++) { Start-Sleep 2; $listo = Test-Health $publico }
  if (-not $listo) {
    Fail "El tunel no respondio. Revisa la ventana de ngrok (authtoken, dominio o conexion a Internet)."
    return
  }
  Ok "Tunel en linea"
}

Write-Host ""
Info "Listo: ya funcionan 'Analizar con IA' y 'Descargar PDF' en el sitio publicado."
Write-Host "  Deja abiertas las dos ventanas nuevas y la computadora conectada, sin suspension."
