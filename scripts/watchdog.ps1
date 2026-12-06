param(
    [switch]$Force
)

# ============================================================================
#  Watchdog de RestoAdmin
#
#  Qué hace:
#   - Comprueba que el contenedor de Evolution esté arriba.
#   - Comprueba que la instancia de WhatsApp esté en estado "open".
#   - Si algo está mal, lo reinicia y lo deja anotado en el log.
#   - Con -Force: reinicio programado (para el "open pero sordo" que el estado
#     no detecta y que solo se arregla reiniciando).
#
#  Qué NO puede detectar: la instancia que dice "open" pero no recibe mensajes.
#  Para eso sirve el reinicio programado diario con -Force.
# ============================================================================

$ErrorActionPreference = 'Continue'

$composeDir = 'D:\Proyecto de Tesis\RestoAdmin'
$logPath    = 'D:\Proyecto de Tesis\backups\watchdog.log'
$instance   = 'rafa-test'

function Write-Log([string]$message) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $message"
    Add-Content -Path $logPath -Value $line -Encoding utf8
}

# Rotación simple: si el log pasa de 1 MB, se renombra y se empieza otro.
if ((Test-Path $logPath) -and ((Get-Item $logPath).Length -gt 1MB)) {
    Move-Item -Path $logPath -Destination "$logPath.1" -Force
}

# La clave se lee del .env y NUNCA se escribe en el log.
$evoKey = ((Get-Content (Join-Path $composeDir '.env') | Where-Object { $_ -match '^EVOLUTION_API_KEY=' }) -split '=', 2)[1].Trim()
if ([string]::IsNullOrWhiteSpace($evoKey)) {
    Write-Log 'ERROR: no pude leer EVOLUTION_API_KEY del .env'
    exit 1
}

$headers = @{ apikey = $evoKey }
Set-Location $composeDir

function Test-InstanceOpen {
    try {
        $s = Invoke-RestMethod -Uri "http://localhost:8081/instance/connectionState/$instance" -Headers $headers -TimeoutSec 10
        return ($s.instance.state -eq 'open')
    } catch {
        return $false
    }
}

if ($Force) {
    Write-Log 'Reinicio programado de Evolution (modo -Force).'
    docker compose restart evolution *>> $logPath
    Start-Sleep -Seconds 25
}

# 1. ¿Está el contenedor arriba?
$status = (docker ps --filter "name=restoadmin-evolution-evoapicloud" --format "{{.Status}}") 2>$null
if ([string]::IsNullOrWhiteSpace($status) -or $status -notmatch 'Up') {
    Write-Log "Evolution no está arriba (estado: '$status'). Levantando el stack."
    docker compose up -d evolution *>> $logPath
    exit 0
}

# 2. ¿Está la instancia conectada? Reintento antes de reiniciar por un fallo puntual.
$open = Test-InstanceOpen
if (-not $open) {
    Start-Sleep -Seconds 5
    $open = Test-InstanceOpen
}

if (-not $open) {
    Write-Log 'La instancia no está en open. Reiniciando Evolution.'
    docker compose restart evolution *>> $logPath
    Start-Sleep -Seconds 20
    if (Test-InstanceOpen) {
        Write-Log 'Reconectada correctamente.'
    } else {
        Write-Log 'ADVERTENCIA: sigue sin estar open tras el reinicio (puede necesitar QR).'
    }
} else {
    # Latido: deja constancia de que el vigilante está vivo y todo en orden.
    Write-Log 'OK (contenedor arriba, instancia open).'
}
