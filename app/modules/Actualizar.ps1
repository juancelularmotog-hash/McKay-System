#requires -version 5.1
<#
    TALLER PC - Módulo Actualizar
    -----------------------------
    Analizar: programas con versión nueva (winget, incluye Visual C++ y .NET),
              actualizaciones de Windows y firmas de Microsoft Defender.
    Ejecutar: instala solo lo marcado. Lo que desmarcás queda recordado y la
              próxima vez aparece sin marcar.
    Consola:  .\Actualizar.ps1            (solo muestra la lista)
              .\Actualizar.ps1 -Modo Ejecutar -Ids 'winget:Google.Chrome','defender'
#>
[CmdletBinding()]
param(
    [ValidateSet('Analizar', 'Ejecutar')][string]$Modo = 'Analizar',
    [string[]]$Ids = @(),
    [string[]]$Desmarcados = @(),
    $Sync
)
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$AppDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Tareas.ps1')

$winget = Get-WingetPath
$config = Get-Config

if ($Modo -eq 'Analizar') {
    # 1. Programas
    Paso 'Buscando programas con versión nueva (winget)' 3
    if ($winget) {
        $excl = @($config.ExcluidosWinget)
        $lista = @(Get-WingetActualizaciones $winget)
        foreach ($a in $lista) {
            $marcar = $a.Id -notin $excl
            $det = if ($a.Version -match 'Unknown|Desconocid|^<') { "Versión instalada desconocida → $($a.Disponible)" } else { "$($a.Version) → $($a.Disponible)" }
            if (-not $marcar) { $det += '  (lo desmarcaste la vez anterior)' }
            Add-Item -Id "winget:$($a.Id)" -Grupo 'Programas' -Titulo $a.Nombre -Detalle $det -Marcado $marcar
        }
        Log ("   {0} programa(s) con versión nueva." -f $lista.Count)
    } else {
        Log '   winget no está instalado. Se puede instalar desde la Microsoft Store ("Instalador de aplicación").' 'Yellow'
        Add-Item -Id 'link:winget' -Grupo 'Programas' -Titulo 'Instalar winget (Instalador de aplicación)' -Detalle 'Hace falta para actualizar programas. Se instala gratis desde la Microsoft Store.' -Url 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' -Marcado $false
    }

    # 2. Windows Update
    Paso 'Buscando actualizaciones de Windows' 3
    try {
        $wu = @(Get-WUPendientes 'Software' | Where-Object { $_.Title -notmatch '(?i)Security Intelligence|inteligencia de seguridad|KB2267602' })
        foreach ($u in $wu) {
            $mb = [double]$u.MaxDownloadSize
            $opc = -not $u.AutoSelectOnWebSites   # opcionales (vista previa, etc.) vienen sin marcar
            Add-Item -Id "wu:$($u.Identity.UpdateID)" -Grupo 'Windows Update' -Titulo $u.Title -Detalle $(if ($opc) { 'Opcional' } else { 'Recomendada' }) -Tamano (Format-Tamano $mb) -Marcado (-not $opc)
        }
        Log ("   {0} actualización(es) de Windows pendiente(s)." -f $wu.Count)
    } catch { Log "   No se pudo consultar Windows Update: $($_.Exception.Message)" 'Yellow' }

    # 3. Defender
    Paso 'Revisando las firmas de Microsoft Defender' 3
    $mp = $null; try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
    if ($mp) {
        $edad = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalHours)
        Add-Item -Id 'defender' -Grupo 'Seguridad' -Titulo 'Firmas de Microsoft Defender' -Detalle ("Última actualización hace {0} horas" -f $edad) -Marcado ($edad -ge 12)
    }
    Publish-Items
    Write-TallerLog 'Actualizar' ("Análisis: {0} ítem(s)" -f $Items.Count)
    return
}

# ===================== EJECUTAR =====================
$total = @($Ids | Where-Object { $_ -like 'winget:*' }).Count + [int](@($Ids | Where-Object { $_ -like 'wu:*' }).Count -gt 0) + [int]('defender' -in $Ids) + 1
$ok = 0; $mal = 0; $reinicio = $false

# Recordar lo que el usuario desmarcó (y olvidar lo que volvió a marcar)
$excl = @(@($config.ExcluidosWinget) + @($Desmarcados | Where-Object { $_ -like 'winget:*' } | ForEach-Object { $_.Substring(7) }) | Where-Object { $_ -and "winget:$_" -notin $Ids } | Select-Object -Unique)
$config | Add-Member -NotePropertyName ExcluidosWinget -NotePropertyValue $excl -Force
Save-Config $config

Paso 'Creando punto de restauración' $total
[void](New-PuntoRestauracion 'Taller PC - antes de actualizar')

foreach ($id in ($Ids | Where-Object { $_ -like 'winget:*' })) {
    $pkg = $id.Substring(7)
    Paso "Actualizando $pkg" $total
    $code = Invoke-Externo $winget "upgrade --id `"$pkg`" --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity"
    # 0 = OK; -1978335189 = ya está actualizado; -1978335215 / 3010 = OK con reinicio
    if ($code -in 0, -1978335189) { $ok++; Log "   Listo: $pkg" 'Green' }
    elseif ($code -in 3010, 1641, -1978335215) { $ok++; $reinicio = $true; Log "   Listo (pide reiniciar): $pkg" 'Green' }
    else { $mal++; Log ("   No se pudo actualizar {0} (código {1})." -f $pkg, $code) 'Red' }
    Write-TallerLog 'Actualizar' ("{0}: código {1}" -f $pkg, $code)
}

$wuIds = @($Ids | Where-Object { $_ -like 'wu:*' } | ForEach-Object { $_.Substring(3) })
if ($wuIds.Count) {
    Paso 'Instalando actualizaciones de Windows' $total
    try {
        $r = Install-WUActualizaciones $wuIds
        $ok += $r.Ok; $mal += $r.Error
        if ($r.Reinicio) { $reinicio = $true }
        Write-TallerLog 'Actualizar' ("Windows Update: {0} bien, {1} con error" -f $r.Ok, $r.Error)
    } catch { $mal += $wuIds.Count; Log "   Error de Windows Update: $($_.Exception.Message)" 'Red' }
}

if ('defender' -in $Ids) {
    Paso 'Actualizando firmas de Defender' $total
    try { Update-MpSignature -ErrorAction Stop; $ok++; Log '   Firmas actualizadas.' 'Green' }
    catch { $mal++; Log "   No se pudieron actualizar: $($_.Exception.Message)" 'Red' }
}

$txt = "Se actualizaron $ok elemento(s)."
if ($mal) { $txt += " $mal no se pudieron actualizar: el detalle está en el registro de abajo." }
Set-Resumen -Titulo $(if ($mal) { 'Actualización terminada con avisos' } else { 'Todo actualizado' }) -Texto $txt -Reinicio $reinicio
