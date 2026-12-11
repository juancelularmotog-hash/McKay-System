#requires -version 5.1
<#
    MCKAY SYSTEM - Ayudante con permisos de administrador
    ----------------------------------------------------
    La ventana de McKay System se abre SIN permisos. Cuando algo los necesita
    (aplicar cambios, o revisar cosas que Windows solo muestra a un
    administrador), la ventana lanza este script con "Ejecutar como
    administrador" (Windows pide permiso una vez) y le pasa el pedido en una
    carpeta temporal:
        pedido.json    módulo, modo, ids y desmarcados
    Este script corre el módulo y va dejando:
        log.txt        las líneas del detalle técnico
        estado.json    paso actual (para la barra de progreso)
        resultado.json resumen, ítems, fase y error
        fin            listo
    Si la ventana deja un archivo "cancelar", corta lo que esté haciendo.
#>
param([Parameter(Mandatory)][string]$Dir)
$ErrorActionPreference = 'SilentlyContinue'
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Write-Archivo { param([string]$Nombre, [string]$Texto) try { [IO.File]::WriteAllText((Join-Path $Dir $Nombre), $Texto, $utf8) } catch {} }
try {
    $ped = Get-Content (Join-Path $Dir 'pedido.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $sync = [hashtable]::Synchronized(@{
        Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        Paso = 0; Total = 1; Estado = 'Preparando'; Modo = "$($ped.Modo)"
        Items = $null; Resumen = $null; Error = $null; Terminado = $false; Cancelado = $false; PidExterno = 0; Fase = ''
    })
    $iss = [initialsessionstate]::CreateDefault(); $iss.ExecutionPolicy = 'Bypass'
    $rs = [runspacefactory]::CreateRunspace($iss); $rs.ApartmentState = 'STA'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Ruta, $Modo, $Ids, $Desm, $Sync)
        try { [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
        try { & $Ruta -Modo $Modo -Ids $Ids -Desmarcados $Desm -Sync $Sync | Out-Null }
        catch { $Sync.Error = '{0} | {1}' -f $_.Exception.Message, ("$($_.InvocationInfo.PositionMessage)" -replace '\s+', ' ') }
        finally { $Sync.Terminado = $true }
    })
    [void]$ps.AddArgument("$($ped.Ruta)"); [void]$ps.AddArgument("$($ped.Modo)")
    [void]$ps.AddArgument([string[]]@($ped.Ids | Where-Object { $_ })); [void]$ps.AddArgument([string[]]@($ped.Desmarcados | Where-Object { $_ }))
    [void]$ps.AddArgument($sync)
    $h = $ps.BeginInvoke()
    $log = Join-Path $Dir 'log.txt'
    $vaciar = {
        $l = $null; $sb = New-Object System.Text.StringBuilder
        while ($sync.Log.TryDequeue([ref]$l)) { [void]$sb.AppendLine($l) }
        if ($sb.Length) { [IO.File]::AppendAllText($log, $sb.ToString(), $utf8) }
        Write-Archivo 'estado.json' (ConvertTo-Json @{ Paso = $sync.Paso; Total = $sync.Total; Estado = "$($sync.Estado)" } -Compress)
    }
    $cortado = $false
    while (-not $h.IsCompleted) {
        & $vaciar
        if (-not $cortado -and (Test-Path (Join-Path $Dir 'cancelar'))) {
            $cortado = $true; $sync.Cancelado = $true
            if ([int]$sync.PidExterno) { Stop-Process -Id ([int]$sync.PidExterno) -Force -ErrorAction SilentlyContinue }
            [void]$ps.BeginStop($null, $null)
        }
        Start-Sleep -Milliseconds 300
    }
    try { [void]$ps.EndInvoke($h) } catch {}
    & $vaciar
    Write-Archivo 'resultado.json' (ConvertTo-Json @{ Resumen = $sync.Resumen; Items = @($sync.Items); Fase = "$($sync.Fase)"; Error = $sync.Error; Cancelado = $cortado } -Depth 6)
    try { $ps.Dispose(); $rs.Close() } catch {}
} catch {
    Write-Archivo 'resultado.json' (ConvertTo-Json @{ Error = "El ayudante con permisos falló: $($_.Exception.Message)" } -Compress)
}
Write-Archivo 'fin' 'ok'
