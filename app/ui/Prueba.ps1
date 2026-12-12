#requires -version 5.1
# MCKAY SYSTEM - Prueba automática de la interfaz (McKaySystem.ps1 -Prueba)
# Se carga con punto (dot-source) desde McKaySystem.ps1 al final, en lugar de mostrar la ventana.

# ---------- Prueba automática de la interfaz (sin mostrar la ventana) ----------
# Ejecuta cada pantalla con datos de ejemplo y busca errores de programación:
# conversiones imposibles, métodos mal llamados, parámetros mal pasados.
$fallas = New-Object System.Collections.Generic.List[string]
$avisos = New-Object System.Collections.Generic.List[string]
function Probar { param([string]$Nombre, [scriptblock]$Paso)
    $Error.Clear()
    try { & $Paso } catch { $Error.Insert(0, $_) }
    foreach ($e in @($Error)) {
        $ex = $e.Exception; if (-not $ex) { continue }
        $donde = if ($e.InvocationInfo) { " (línea $($e.InvocationInfo.ScriptLineNumber): $("$($e.InvocationInfo.Line)".Trim()))" } else { '' }
        $grave = $ex -is [System.Management.Automation.MethodException] -or $ex -is [System.Management.Automation.PSInvalidCastException] -or
                 $ex -is [System.Management.Automation.ParameterBindingException] -or $ex -is [System.Management.Automation.ArgumentTransformationMetadataException] -or
                 $ex -is [System.Management.Automation.CommandNotFoundException] -or $ex.Message -match 'Cannot convert|cannot be found on this object|Unable to find type'
        if ($grave) { $fallas.Add("$Nombre`: $($ex.Message)$donde") } else { $avisos.Add("$Nombre`: $($ex.Message)$donde") }
    }
}
$ejemploHist = @(
    [pscustomobject]@{ Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Total = 69; Estado = 'Regular'; Html = ''; Categorias = @([pscustomobject]@{ Nombre = 'Hardware'; Valor = 55 }, [pscustomobject]@{ Nombre = 'Windows'; Valor = 84 }); Prioridades = @([pscustomobject]@{ Componente = 'Errores de hardware'; Nivel = 'REVISAR'; Detalle = 'x'; Modulo = '' }) },
    [pscustomobject]@{ Fecha = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd HH:mm'); Total = 80; Estado = 'Bueno'; Html = ''; Categorias = @([pscustomobject]@{ Nombre = 'Hardware'; Valor = 71 }, [pscustomobject]@{ Nombre = 'Windows'; Valor = 60 }); Prioridades = @([pscustomobject]@{ Componente = 'Batería'; Nivel = 'FALLA'; Detalle = 'x'; Modulo = '' }) }
)
Probar 'Inicio' { Show-Pagina 'Inicio'; Update-Inicio; Update-Sugerencia; Show-Evolucion $ejemploHist; Update-Cambios $ejemploHist; $lstUltimos.ItemsSource = @(Get-UltimasAcciones) }
Probar 'Ahora mismo' {
    $script:Vivo.Cpu = 37; $script:Vivo.RamTotal = 8GB; $script:Vivo.RamUsada = 5.1GB; $script:Vivo.Baja = 2400000.0; $script:Vivo.Sube = 300000.0; $script:Vivo.Arranque = (Get-Date).AddDays(-8)
    $script:Vivo.Top = @([pscustomobject]@{ Nombre = 'Google Chrome'; Ram = 1.8GB; Cpu = 12.0 }, [pscustomobject]@{ Nombre = 'Explorador'; Ram = 250MB; Cpu = 0.0 })
    $script:Vivo.Prot = [pscustomobject]@{ Rt = $true; Edad = 5; OtroAV = ''; Firewall = $false; Reinicio = $true }
    $script:Vivo.Disco = [pscustomobject]@{ Salud = 'Healthy'; Tipo = 'SSD'; Bus = 'NVMe'; Desgaste = 3; Temp = 41 }
    $script:Vivo.ProtVer = 7
    Show-Pagina 'Inicio'; Update-Vivo
}
foreach ($m in $Menu) { if ($m.K -and $m.K -notin 'Inicio', 'Asistente', 'Espacio') { $k = $m.K; Probar "Pantalla $k" { Show-Pagina $k } } }
Probar 'Qué ocupa el disco' {
    $script:ModActual = 'Espacio'
    $lista = foreach ($d in @(
        @('info:espd|C: · |C: Windows|total=62577382689;libre=397321000000;sobra=25000000000;tuyo=22000000000;juegos=9000000000;windows=18000000000', '_esp', ''),
        @('info:espd|D: · |D: Datos|total=900000000000;libre=50000000000;sobra=0;tuyo=700000000000;juegos=100000000000;windows=0', '_esp', ''),
        @('del:papelera|C:\Users\x\AppData\Local\Viejo', 'C: · Se puede borrar', '12,0 GB'),
        @('del:vaciar|C:\Users\x\Videos\Captures', 'C: · Revisalo vos · Videos y grabaciones', '3,1 GB'),
        @('info:9', 'D: · Juegos instalados', '9,0 GB'),
        @('info:10', 'D: · Más detalle · Archivos más grandes', '1,0 GB'))) {
        $it = New-Object McKay.Item; $it.Id = $d[0]; $it.Grupo = $d[1]; $it.Titulo = 'x'; $it.Tamano = $d[2]; $it.VerCheck = 'Visible'; $it
    }
    $script:ModItems = @($lista); $lstMod.ItemsSource = $script:ModItems
    Show-EspacioPanel; Set-EspDisco 'D: · '; Set-EspTab 'tuyo'; Set-EspDisco 'todos'; Update-Seleccion
}
Probar 'Reportar un problema' {
    Show-Pagina 'Acerca'; Show-Reporte -Seccion 'Qué ocupa el disco' -Extra 'Cancelado'
    $txtRepDesc.Text = "Prueba automática desde $env:USERPROFILE"
    $r = Get-ReporteActual
    if ($r -notmatch 'REPORTE DE PROBLEMA' -or ($env:USERNAME.Length -ge 3 -and $r -match [regex]::Escape($env:USERPROFILE))) { throw [System.Management.Automation.MethodException]::new('El reporte no se armó bien o tiene la carpeta del usuario') }
    $c = Get-CorreoReporte -Descripcion 'x' -Seccion 'Prueba' -Archivo 'C:\x\McKay-reporte.txt'
    if (-not $c.Asunto -or $c.Cuerpo.Length -gt 2000) { throw [System.Management.Automation.MethodException]::new('El correo del reporte es demasiado largo') }
    $btnRepVista.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $ovRep.Visibility = 'Collapsed'
}
Probar 'Saludo' {
    $script:NombreWindows = 'Ana'
    if ((Get-TextoSaludo '') -notmatch ', Ana$' -or (Get-TextoSaludo '-') -match ',' -or (Get-TextoSaludo 'Juli') -notmatch ', Juli$') { throw [System.Management.Automation.MethodException]::new('El saludo no usa bien el nombre') }
    [void](Get-NombreWindows)
}
Probar 'Fin con error y reporte' { Show-Pagina 'Limpiar'; Set-ModFin 'error' 'Algo salió mal' 'Detalle: prueba'; if ($btnModReportar.Visibility -ne 'Visible') { throw [System.Management.Automation.MethodException]::new('No aparece Reportar un problema') }; Set-ModEstado 'inicio' }
# Captura de la pantalla de carga
if ($env:MCKAY_CAPTURA -and $TemaActual -eq 'Dedalo') {
    Probar 'Captura de la pantalla de carga' {
        $sw = New-SplashVentana
        $sp = $sw.Content; $sp.Measure((New-Object System.Windows.Size(600, 360))); $sp.Arrange((New-Object System.Windows.Rect(0, 0, 600, 360))); $sp.UpdateLayout()
        $sw.FindName('bdSplashBar').Width = 300; $sp.UpdateLayout()
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(1200, 720, 192, 192, [System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($sp)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        if (-not (Test-Path $env:MCKAY_CAPTURA)) { New-Item -ItemType Directory $env:MCKAY_CAPTURA -Force | Out-Null }
        $fs = [IO.File]::Create((Join-Path $env:MCKAY_CAPTURA 'pantalla-de-carga.png'))
        try { $enc.Save($fs) } finally { $fs.Close() }
    }
}
# Captura de Inicio con los colores del tema (la usan las versiones publicadas como vista previa)
if ($env:MCKAY_CAPTURA) {
    # Deja correr la interfaz (temporizadores, módulos en segundo plano) sin mostrar la ventana
    function Wait-Ui { param([int]$Ms)
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds($Ms)
        $t.Add_Tick({ $t.Stop(); $frame.Continue = $false }.GetNewClosure())
        $t.Start(); [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    }
    function Wait-Modulo { for ($i = 0; $i -lt 240 -and $script:TrabajoMod; $i++) { Wait-Ui 500 }; Wait-Ui 800 }
    # [pantalla, sufijo, qué hacer antes]
    foreach ($pag in @(@('Inicio', '', ''), @('Diag', '-diagnostico', ''), @('Acerca', '-ajustes', ''), @('Asistente', '-asistente', 'esperar'), @('Limpiar', '-limpiar', 'analizar'))) {
    $script:PagCaptura = $pag
    Probar "Captura $($pag[0])" {
        Wait-Modulo
        Show-Pagina $script:PagCaptura[0]; if ($script:PagCaptura[0] -eq 'Inicio') { Update-Vivo }
        if ($script:PagCaptura[2] -eq 'analizar') { Start-Modulo 'Analizar' }
        if ($script:PagCaptura[2]) { Wait-Ui 500; Wait-Modulo }
        foreach ($pg in $pgInicio, $pgDiag, $pgAcerca, $pgModulo) { $pg.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null); $pg.Opacity = 1; $pg.RenderTransform = $null }
        $raiz = $Win.Content; $ancho = 1240; $alto = 720; $prefijo = 'colores'
        # Capturas para la ficha de Microsoft Store (piden 1366x768 o más)
        if ("$env:MCKAY_CAPTURA_TAM" -match '^(\d+)x(\d+)$') { $ancho = [int]$matches[1]; $alto = [int]$matches[2]; $prefijo = 'tienda' }
        $raiz.Measure((New-Object System.Windows.Size($ancho, $alto)))
        $raiz.Arrange((New-Object System.Windows.Rect(0, 0, $ancho, $alto)))
        $raiz.UpdateLayout()
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $dc.DrawRectangle((Pincel $Pal.BG), $null, (New-Object System.Windows.Rect(0, 0, $ancho, $alto)))
        $dc.Close()
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($ancho, $alto, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($dv)
        $bmp.Render($raiz)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        if (-not (Test-Path $env:MCKAY_CAPTURA)) { New-Item -ItemType Directory $env:MCKAY_CAPTURA -Force | Out-Null }
        $fs = [IO.File]::Create((Join-Path $env:MCKAY_CAPTURA "$prefijo-$($TemaActual.ToLower())$($script:PagCaptura[1]).png"))
        try { $enc.Save($fs) } finally { $fs.Close() }
    }
    }
}
foreach ($a in $avisos) { Write-Host "::warning::$a" }
foreach ($f in $fallas) { Write-Host "::error::$f" }
Write-Host ("::notice::Interfaz probada ({0}): {1} fallas, {2} avisos" -f $TemaActual, $fallas.Count, $avisos.Count)
$PruebaCodigo = $(if ($fallas.Count) { 1 } else { 0 })
