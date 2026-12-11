#requires -version 5.1
<#
    MCKAY SYSTEM - Puntaje de salud
    ----------------------------
    Convierte los hallazgos del diagnóstico en un puntaje de 0 a 100.

    * Cada hallazgo resta según su gravedad: FALLA 30, REVISAR 12, MEJORA 4.
    * Por categoría: 100 * e^(-penalización / 70). Así un detalle chico baja poco
      y muchos detalles chicos no hunden el puntaje como una falla grave.
    * El total pondera: Hardware 30 %, Windows 25 %, Seguridad 25 %, Rendimiento 20 %.
    * Si hay alguna FALLA, el total no puede pasar de 69 (no puede quedar como "Bueno").
#>

$PesoNivel     = @{ FALLA = 30; REVISAR = 12; MEJORA = 4; INFO = 0; OK = 0 }
$OrdenNivel    = @{ FALLA = 0; REVISAR = 1; MEJORA = 2; INFO = 3; OK = 4 }
$PesoCategoria = [ordered]@{ Hardware = 0.30; Windows = 0.25; Seguridad = 0.25; Rendimiento = 0.20 }

function Get-EstadoPuntaje { param([int]$Valor)
    if ($Valor -ge 85) { 'Excelente' } elseif ($Valor -ge 70) { 'Bueno' } elseif ($Valor -ge 50) { 'Regular' } else { 'Malo' }
}

function Get-Puntaje { param($Lista)
    # Copia a un arreglo nuevo (reasignar el parámetro rompe en PowerShell 5.1)
    $todos = New-Object System.Collections.Generic.List[object]
    foreach ($h in $Lista) { $todos.Add($h) }
    $cats = @(foreach ($c in $PesoCategoria.Keys) {
        $hs  = @($todos | Where-Object { $_.Categoria -eq $c })
        $pen = 0
        foreach ($h in $hs) { $pen += [int]$PesoNivel["$($h.Nivel)"] }
        [pscustomobject]@{
            Nombre    = $c
            Valor     = [int][math]::Round(100 * [math]::Exp(-$pen / 70))
            Fallas    = @($hs | Where-Object { $_.Nivel -eq 'FALLA' }).Count
            Revisar   = @($hs | Where-Object { $_.Nivel -eq 'REVISAR' }).Count
            Revisados = $hs.Count
        }
    })

    $total = 0.0
    foreach ($c in $cats) { $total += $c.Valor * $PesoCategoria[$c.Nombre] }
    $total = [int][math]::Round($total)

    $cuenta = [ordered]@{}
    foreach ($n in 'FALLA', 'REVISAR', 'MEJORA', 'INFO', 'OK') { $cuenta[$n] = @($todos | Where-Object { $_.Nivel -eq $n }).Count }
    if ($cuenta['FALLA'] -gt 0 -and $total -gt 69) { $total = 69 }

    $veredicto = if ($cuenta['FALLA']) { 'CON PROBLEMAS: hay fallas que conviene resolver antes de confiar en el equipo.' }
                 elseif ($cuenta['REVISAR']) { 'APTO CON OBSERVACIONES: funciona, pero hay puntos para revisar.' }
                 else { 'APTO: no se encontraron problemas.' }

    # Qué hacer primero: lo más grave arriba; a igual gravedad, la categoría que más pesa
    $prio = @($todos |
        Where-Object { $_.Nivel -in 'FALLA', 'REVISAR', 'MEJORA' -or ($_.Nivel -eq 'INFO' -and $_.Modulo) } |
        Sort-Object @{ e = { $OrdenNivel["$($_.Nivel)"] } }, @{ e = { $PesoCategoria["$($_.Categoria)"] }; Descending = $true } |
        Select-Object -First 10)

    [pscustomobject]@{
        Total       = $total
        Estado      = (Get-EstadoPuntaje $total)
        Veredicto   = $veredicto
        Categorias  = $cats
        Cuenta      = [pscustomobject]$cuenta
        Prioridades = $prio
    }
}
