#requires -version 5.1
<#
    MCKAY SYSTEM - Pruebas manuales
    ----------------------------
    Pruebas que necesitan que mires o escuches: parlantes, micrófono, cámara,
    pantalla, teclado, touchpad, cargador y puertos USB.
    El resultado se guarda y el próximo Diagnóstico (dentro de 24 h) lo incluye.
#>
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { $Host.UI.RawUI.WindowTitle = 'McKay System - Pruebas manuales' } catch {}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'core\Common.ps1')

$Resultados = New-Object System.Collections.Generic.List[object]
$Notas      = New-Object System.Collections.Generic.List[string]
function Out-R { param([string]$Texto = '') $Notas.Add($Texto) }
function Pregunta { param([string]$Texto)
    do { $r = Read-Host "   $Texto (S/N)" } until ($r -match '^\s*[sSnN]')
    return ($r -match '^\s*[sS]')
}
function ResManual { param([string]$Comp, [string]$Nivel, [string]$Det, [string]$Accion = '')
    $Resultados.Add([pscustomobject]@{ Componente = $Comp; Nivel = $Nivel; Detalle = $Det; Accion = $Accion })
    $color = switch ($Nivel) { 'FALLA' { 'Red' } 'REVISAR' { 'Yellow' } 'OK' { 'Green' } default { 'Gray' } }
    Write-Host ("   [{0}] {1}: {2}" -f $Nivel, $Comp, $Det) -ForegroundColor $color
}
function EstadoCargador {
    try { return [System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus.ToString() } catch { return 'Unknown' }
}
$pnp = @(Get-PnpDevice -PresentOnly)
$bat = @(Get-CimInstance Win32_Battery)

Clear-Host
Write-Host '=================================================================' -ForegroundColor Cyan
Write-Host '   MCKAY SYSTEM - Pruebas manuales' -ForegroundColor Cyan
Write-Host '=================================================================' -ForegroundColor Cyan
Write-Host ' Vamos a probar cosas que necesitan que mires o escuches.'
Write-Host ' Al terminar, el resultado queda guardado para el próximo Diagnóstico.'
function Prueba-Pantalla {
    $colores = @('Black', 'White', 'Red', 'Lime', 'Blue', 'Gray')
    $f = New-Object System.Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.WindowState = 'Maximized'; $f.TopMost = $true; $f.KeyPreview = $true
    $script:idxColor = 0
    $f.BackColor = [System.Drawing.Color]::FromName($colores[0])
    $avanzar = {
        $script:idxColor++
        if ($script:idxColor -ge $colores.Count) { $f.Close() }
        else { $f.BackColor = [System.Drawing.Color]::FromName($colores[$script:idxColor]) }
    }
    $f.Add_MouseClick($avanzar)
    $f.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $f.Close() } else { & $avanzar } })
    [void]$f.ShowDialog()
    $f.Dispose()
}

function Prueba-Teclado {
    $teclas = New-Object 'System.Collections.Generic.HashSet[string]'
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Prueba de teclado: presioná todas las teclas, una por una. Cerrá esta ventana (X) al terminar.'
    $f.Width = 1000; $f.Height = 520; $f.StartPosition = 'CenterScreen'; $f.KeyPreview = $true; $f.TopMost = $true
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Dock = 'Fill'; $lbl.Font = New-Object System.Drawing.Font('Consolas', 12)
    $lbl.Text = 'Presioná las teclas...'
    $f.Controls.Add($lbl)
    $f.Add_KeyDown({
        $_.SuppressKeyPress = $true; $_.Handled = $true
        [void]$teclas.Add($_.KeyCode.ToString())
        $lbl.Text = "Teclas distintas detectadas: $($teclas.Count)`r`nÚltima: $($_.KeyCode)`r`n`r`n" + ((@($teclas) | Sort-Object) -join '  ')
    })
    [void]$f.ShowDialog()
    $f.Dispose()
    return $teclas.Count
}

function CuentaUSB { @(Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'USB\VID_*' -or $_.InstanceId -like 'USBSTOR\*' }).Count }

Write-Host '   Vamos a probar cosas que necesitan que mires o escuches.' -ForegroundColor White

# 1. Parlantes
Write-Host ''; Write-Host '   [1/8] PARLANTES' -ForegroundColor White
Read-Host '   Desconectá auriculares, subí el volumen y presioná Enter para reproducir un sonido' | Out-Null
$wav = @('Windows Notify System Generic.wav', 'tada.wav', 'Alarm01.wav', 'Ring01.wav', 'Windows Ding.wav') |
    ForEach-Object { Join-Path "$env:windir\Media" $_ } | Where-Object { Test-Path $_ } | Select-Object -First 1
try {
    if ($wav) { $sp = New-Object System.Media.SoundPlayer $wav; for ($i = 0; $i -lt 3; $i++) { $sp.PlaySync() } }
    else { [console]::Beep(800, 700) }
} catch {}
if (Pregunta '¿Se escuchó el sonido por los parlantes?') {
    if (Pregunta '¿Se escuchó limpio (sin ruidos, cortes ni distorsión)?') { ResManual 'Parlantes (prueba manual)' 'OK' 'Suenan bien.' }
    else { ResManual 'Parlantes (prueba manual)' 'REVISAR' 'Suenan con ruido, cortes o distorsión.' }
} else { ResManual 'Parlantes (prueba manual)' 'FALLA' 'No se escuchó sonido por los parlantes.' 'Revisar el driver de audio y el volumen; si sigue, puede ser el parlante.' }

# 2. Micrófono
Write-Host ''; Write-Host '   [2/8] MICRÓFONO' -ForegroundColor White
Write-Host '   Se abre Configuración de sonido. En "Entrada", tocá el micrófono y hablá:'
Write-Host '   la barra de volumen tiene que moverse (en Windows 11 también podés usar "Iniciar prueba").'
try { Start-Process 'ms-settings:sound' } catch {}
if (Pregunta '¿La barra del micrófono se movió al hablar?') { ResManual 'Micrófono (prueba manual)' 'OK' 'Capta sonido.' }
else { ResManual 'Micrófono (prueba manual)' 'FALLA' 'El micrófono no capta sonido.' }

# 3. Cámara
Write-Host ''; Write-Host '   [3/8] CÁMARA' -ForegroundColor White
try { Start-Process 'microsoft.windows.camera:' -ErrorAction Stop } catch { Write-Host '   No se pudo abrir la app Cámara: abrila a mano desde el menú Inicio.' -ForegroundColor Yellow }
if (Pregunta '¿Se ve la imagen de la cámara correctamente?') { ResManual 'Cámara (prueba manual)' 'OK' 'Muestra imagen.' }
else { ResManual 'Cámara (prueba manual)' 'FALLA' 'La cámara no muestra imagen o se ve mal.' }
Write-Host '   Ya podés cerrar la app Cámara.'

# 4. Pantalla
Write-Host ''; Write-Host '   [4/8] PANTALLA' -ForegroundColor White
Write-Host '   La pantalla se va a poner de un color entero. Hacé clic o tocá una tecla para pasar al siguiente.'
Write-Host '   Buscá puntos fijos de otro color, manchas, líneas o zonas más oscuras.'
Read-Host '   Presioná Enter para empezar' | Out-Null
try { Prueba-Pantalla } catch { Write-Host '   No se pudo mostrar la prueba de colores.' -ForegroundColor Yellow }
if (Pregunta '¿Viste puntos fijos, manchas, líneas o zonas más oscuras?') {
    $det = Read-Host '   Contá brevemente qué viste (o Enter para omitir)'
    ResManual 'Pantalla (prueba manual)' 'REVISAR' ("Defectos visibles en la pantalla. " + $det)
} else { ResManual 'Pantalla (prueba manual)' 'OK' 'Sin píxeles muertos ni manchas visibles.' }

# 5. Teclado
Write-Host ''; Write-Host '   [5/8] TECLADO' -ForegroundColor White
Write-Host '   Se abre una ventana: presioná TODAS las teclas una por una. Las que funcionan aparecen en la lista.'
Write-Host '   (Las teclas Fn y algunas de brillo/volumen pueden no aparecer: es normal.)'
Read-Host '   Presioná Enter para abrir la prueba' | Out-Null
$nTeclas = 0
try { $nTeclas = Prueba-Teclado } catch {}
if (Pregunta "Se detectaron $nTeclas teclas distintas. ¿Respondieron todas las que probaste?") { ResManual 'Teclado (prueba manual)' 'OK' "Todas las teclas probadas responden ($nTeclas detectadas)." }
else {
    $det = Read-Host '   Escribí cuáles no funcionaron (o Enter para omitir)'
    ResManual 'Teclado (prueba manual)' 'FALLA' ("Hay teclas que no responden. " + $det) 'Limpiar el teclado; si sigue, reemplazarlo.'
}

# 6. Touchpad y pantalla táctil
Write-Host ''; Write-Host '   [6/8] TOUCHPAD' -ForegroundColor White
if (Pregunta '¿El touchpad mueve bien el cursor y funcionan clic izquierdo, clic derecho y desplazamiento con dos dedos?') { ResManual 'Touchpad (prueba manual)' 'OK' 'Funciona bien.' }
else { ResManual 'Touchpad (prueba manual)' 'FALLA' 'El touchpad no funciona bien.' }
$hayTactil = @($pnp | Where-Object { $_.Class -eq 'HIDClass' -and $_.FriendlyName -match 'touch ?screen|pantalla t.ctil' }).Count -gt 0
if ($hayTactil) {
    if (Pregunta 'Tiene pantalla táctil: tocá bordes, esquinas y centro. ¿Responde en todas las zonas?') { ResManual 'Pantalla táctil (prueba manual)' 'OK' 'Responde en toda la pantalla.' }
    else { ResManual 'Pantalla táctil (prueba manual)' 'FALLA' 'Hay zonas de la pantalla táctil que no responden.' }
}

# 7. Cargador
Write-Host ''; Write-Host '   [7/8] CARGADOR' -ForegroundColor White
if ($bat.Count) {
    Read-Host '   Desenchufá el cargador y presioná Enter' | Out-Null
    Start-Sleep -Seconds 4; $a = EstadoCargador
    Read-Host '   Volvé a enchufar el cargador y presioná Enter' | Out-Null
    Start-Sleep -Seconds 6; $b = EstadoCargador
    $carga = ''
    try { $carga = [System.Windows.Forms.SystemInformation]::PowerStatus.BatteryChargeStatus.ToString() } catch {}
    if ($a -eq 'Offline' -and $b -eq 'Online') { ResManual 'Cargador (prueba manual)' 'OK' "Detecta bien cuando se enchufa y desenchufa (estado de carga: $carga)." }
    elseif ($b -ne 'Online') { ResManual 'Cargador (prueba manual)' 'FALLA' 'Con el cargador enchufado, Windows no lo detecta (cargador, ficha o puerto de carga).' }
    else { ResManual 'Cargador (prueba manual)' 'REVISAR' 'Al desenchufarlo, Windows seguía detectando el cargador. Repetir la prueba.' }
} else { Out-R 'Cargador: sin batería, prueba omitida.' }

# 8. Puertos USB
Write-Host ''; Write-Host '   [8/8] PUERTOS USB' -ForegroundColor White
if (Pregunta '¿Tenés un pendrive o mouse USB a mano para probar los puertos?') {
    $n = 0; $malos = @()
    while ($n -lt 8) {
        $base = CuentaUSB
        $r = Read-Host "   Conectá el dispositivo en el puerto USB #$($n + 1) y presioná Enter (o escribí F y Enter para terminar)"
        if ($r -match '^\s*[fF]') { break }
        $n++
        Start-Sleep -Seconds 4
        if ((CuentaUSB) -gt $base) { Write-Host '   -> Detectado' -ForegroundColor Green; Out-R "Puerto USB #$n : OK" }
        else { Write-Host '   -> NO detectado' -ForegroundColor Red; Out-R "Puerto USB #$n : NO detectó el dispositivo"; $malos += $n }
        Read-Host '   Desconectalo y presioná Enter' | Out-Null
        Start-Sleep -Seconds 2
    }
    if ($n -eq 0) { Out-R 'Puertos USB: no se probó ninguno.' }
    elseif ($malos.Count) { ResManual 'Puertos USB (prueba manual)' 'FALLA' ("No detectaron el dispositivo los puertos #" + ($malos -join ', #') + " de $n probados.") }
    else { ResManual 'Puertos USB (prueba manual)' 'OK' "Los $n puertos probados funcionan." }
} else { Out-R 'Puertos USB: prueba omitida.' }

Save-PruebasManuales -Resultados $Resultados -Notas $Notas
Write-TallerLog 'Pruebas manuales' ("{0} pruebas registradas" -f $Resultados.Count)
Write-Host ''
Write-Host '   Listo. Volvé a McKay System y corré el Diagnóstico: va a incluir estas pruebas.' -ForegroundColor Green
Read-Host '   Presioná Enter para cerrar' | Out-Null
