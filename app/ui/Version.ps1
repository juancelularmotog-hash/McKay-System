#requires -version 5.1
# MCKAY SYSTEM - Versión publicada y volver a la versión anterior
# Se carga con punto (dot-source) desde TallerPC.ps1: usa sus variables y controles.

# Última versión publicada (las releases se prueban en GitHub antes de salir); si no hay, la del repositorio
function Get-VersionPublicada {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try { return "$((Invoke-RestMethod "https://api.github.com/repos/$TallerRepo/releases/latest" -UseBasicParsing -TimeoutSec 10).tag_name)".Trim().TrimStart('v') }
    catch { return "$(Invoke-RestMethod "https://raw.githubusercontent.com/$TallerRepo/main/app/version.txt" -UseBasicParsing -TimeoutSec 10)".Trim() }
}
# Volver a la versión anterior (la guarda el instalador en TallerPC\app.anterior)
$script:DirAnterior = Join-Path $TallerDatos 'app.anterior'
$script:VerAnterior = ''
try {
    if ($AppDir.TrimEnd('\') -ieq (Join-Path $TallerDatos 'app') -and (Test-Path (Join-Path $script:DirAnterior 'TallerPC.ps1'))) {
        $script:VerAnterior = "$(Get-Content (Join-Path $script:DirAnterior 'version.txt') -Raw -ErrorAction Stop)".Trim()
    }
} catch {}
if ($script:VerAnterior -and $script:VerAnterior -ne $TallerVersion) { $btnVolverVer.Content = "Volver a la $($script:VerAnterior)"; $btnVolverVer.Visibility = 'Visible' }
$btnVolverVer.Add_Click({
    Show-Dialogo -Titulo "¿Volver a la versión $($script:VerAnterior)?" -Texto 'McKay System se cierra, cambia a la versión anterior y se vuelve a abrir. Tus informes, historial y respaldos no se tocan. Después podés volver a actualizar cuando quieras.' -Si 'Volver' -No 'Cancelar' -Icono 'E7A7' -Tono 'Ambar' -AlAceptar {
        $scr = Join-Path $env:TEMP 'McKay-volver.ps1'
        $txt = @'
param([int]$Proceso, [string]$Base)
try { Wait-Process -Id $Proceso -Timeout 30 -ErrorAction SilentlyContinue } catch {}
Start-Sleep -Milliseconds 500
$app = Join-Path $Base 'app'
Remove-Item (Join-Path $Base 'app.cambio') -Recurse -Force -ErrorAction SilentlyContinue
Rename-Item $app 'app.cambio' -ErrorAction Stop
Rename-Item (Join-Path $Base 'app.anterior') 'app' -ErrorAction Stop
Rename-Item (Join-Path $Base 'app.cambio') 'app.anterior'
Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$app\TallerPC.ps1`""
'@
        [IO.File]::WriteAllText($scr, $txt, (New-Object System.Text.UTF8Encoding($true)))
        Write-TallerLog 'App' "Volver a la versión $($script:VerAnterior)"
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scr`" -Proceso $PID -Base `"$TallerDatos`""
        $script:CerrarYa = $true
        $Win.Close()
    }
})

