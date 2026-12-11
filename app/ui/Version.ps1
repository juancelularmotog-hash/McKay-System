#requires -version 5.1
# MCKAY SYSTEM - Versión publicada y volver a la versión anterior
# Se carga con punto (dot-source) desde McKaySystem.ps1: usa sus variables y controles.

# Última versión publicada (las releases se prueban en GitHub antes de salir); si no hay, la del repositorio
function Get-VersionPublicada {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try { return "$((Invoke-RestMethod "https://api.github.com/repos/$McKayRepo/releases/latest" -UseBasicParsing -TimeoutSec 10).tag_name)".Trim().TrimStart('v') }
    catch { return "$(Invoke-RestMethod "https://raw.githubusercontent.com/$McKayRepo/main/app/version.txt" -UseBasicParsing -TimeoutSec 10)".Trim() }
}
# Volver a la versión anterior (la guarda el instalador en McKaySystem\app.anterior)
$script:DirAnterior = Join-Path $McKayDatos 'app.anterior'
$script:VerAnterior = ''
try {
    if ($AppDir.TrimEnd('\') -ieq (Join-Path $McKayDatos 'app') -and (Test-Path (Join-Path $script:DirAnterior 'version.txt'))) {
        $script:VerAnterior = "$(Get-Content (Join-Path $script:DirAnterior 'version.txt') -Raw -ErrorAction Stop)".Trim()
    }
} catch {}
if ($script:VerAnterior -and $script:VerAnterior -ne $McKayVersion) { $btnVolverVer.Content = "Volver a la $($script:VerAnterior)"; $btnVolverVer.Visibility = 'Visible' }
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
$principal = if (Test-Path (Join-Path $app 'McKaySystem.ps1')) { 'McKaySystem.ps1' } else { 'TallerPC.ps1' }   # las versiones hasta la 3.0 usaban TallerPC.ps1
$exe = Join-Path $app 'McKay System.exe'
if (Test-Path -LiteralPath $exe) { Start-Process -FilePath $exe }
else { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$app\$principal`"" }
'@
        [IO.File]::WriteAllText($scr, $txt, (New-Object System.Text.UTF8Encoding($true)))
        Write-McKayLog 'App' "Volver a la versión $($script:VerAnterior)"
        $null = Start-PSOculto $scr "-Proceso $PID -Base `"$McKayDatos`""
        $script:CerrarYa = $true
        $Win.Close()
    }
})

