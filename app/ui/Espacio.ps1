#requires -version 5.1
# MCKAY SYSTEM - Qué ocupa el disco: barra por disco, tarjetas y pestañas
# Se carga con punto (dot-source) desde McKaySystem.ps1: usa sus variables y controles.

# ---------- Qué ocupa el disco: barra, tarjetas y pestañas ----------
# Una fila de datos por disco revisado (la manda el módulo como info:espd|prefijo|nombre|total=..;libre=..;...)
function Get-EspDiscos {
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($i in @($script:ModItems | Where-Object { "$($_.Id)" -like 'info:espd|*' })) {
        $p = "$($i.Id)".Split('|')
        if ($p.Count -lt 4) { continue }
        $o = [ordered]@{ Pre = $p[1]; Nombre = $p[2]; total = 0.0; libre = 0.0; sobra = 0.0; tuyo = 0.0; juegos = 0.0; windows = 0.0 }
        foreach ($kv in $p[3].Split(';')) {
            $k, $v = $kv.Split('=', 2); $n = 0.0
            if ($k -and [double]::TryParse("$v", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $o[$k] = [double]$n }
        }
        $lista.Add([pscustomobject]$o)
    }
    $lista.ToArray()
}
function New-EspBarra { param($D)
    [double]$sob = $D.sobra; [double]$tu = $D.tuyo; [double]$jue = $D.juegos; [double]$tot = $D.total; [double]$lib = $D.libre
    [double]$winN = [math]::Max([double]0, [double]$D.windows - $sob)       # los restos suelen estar dentro de "programas": no se cuentan dos veces
    [double]$otros = [math]::Max([double]0, $tot - $sob - $tu - $jue - $winN)
    $lleno = ($lib -gt 0 -and ($lib / ($tot + $lib)) -lt 0.10)
    $fila = New-Object System.Windows.Controls.StackPanel
    $fila.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $cab = New-Object System.Windows.Controls.Grid
    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = if ($lleno) { "$($D.Nombre) · casi lleno" } else { "$($D.Nombre)" }
    $t1.FontWeight = [System.Windows.FontWeights]::SemiBold; $t1.FontSize = 13.5
    $t1.Foreground = Pincel $(if ($lleno) { $Pal.BAD } else { $Pal.INK })
    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = if ($lib -gt 0) { "$(Format-Bytes $lib) libres de $(Format-Bytes ($tot + $lib))" } else { "$(Format-Bytes $tot) revisados" }
    $t2.FontSize = 12; $t2.Foreground = Pincel $Pal.MUTE; $t2.HorizontalAlignment = 'Right'; $t2.VerticalAlignment = 'Center'
    [void]$cab.Children.Add($t1); [void]$cab.Children.Add($t2)
    $bd = New-Object System.Windows.Controls.Border
    $bd.Height = 12; $bd.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0); $bd.Background = Pincel '#E8EBF0'; $bd.CornerRadius = New-Object System.Windows.CornerRadius(6)
    $g = New-Object System.Windows.Controls.Grid
    $col = 0
    foreach ($seg in @(@($sob, '#0C8A6A'), @($tu, '#D98A1C'), @($jue, '#8A96AD'), @($winN, '#4A5568'), @($otros, '#C3CAD5'), @($lib, 'Transparent'))) {
        if ([double]$seg[0] -le 0) { continue }
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = New-Object System.Windows.GridLength([double]$seg[0], [System.Windows.GridUnitType]::Star)
        $g.ColumnDefinitions.Add($cd)
        $b = New-Object System.Windows.Controls.Border
        $b.Background = Pincel $(if ($lleno -and $seg[1] -eq 'Transparent') { $Pal.BADT } else { $seg[1] })
        [System.Windows.Controls.Grid]::SetColumn($b, $col); $col++
        [void]$g.Children.Add($b)
    }
    $bd.Child = $g
    $bd.Add_SizeChanged({ param($sender, $e)
        try { $sender.Clip = New-Object System.Windows.Media.RectangleGeometry((New-Object System.Windows.Rect(0, 0, $sender.ActualWidth, $sender.ActualHeight)), 6, 6) } catch {}
    })
    [void]$fila.Children.Add($cab); [void]$fila.Children.Add($bd)
    $fila
}
function Show-EspacioPanel {
    $script:EspDiscosDatos = @(Get-EspDiscos)
    $script:ModEspacio = ($script:ModActual -eq 'Espacio' -and $script:EspDiscosDatos.Count -gt 0)
    $bxEspacio.Visibility = if ($script:ModEspacio) { 'Visible' } else { 'Collapsed' }
    if (-not $script:ModEspacio) { return }
    # Botones para elegir disco (solo si se revisó más de uno)
    $wpEspDiscos.Children.Clear()
    $varios = $script:EspDiscosDatos.Count -gt 1
    $wpEspDiscos.Visibility = if ($varios) { 'Visible' } else { 'Collapsed' }
    if ($varios) {
        $ops = New-Object System.Collections.Generic.List[object]
        $ops.Add(@('todos', 'Todos'))
        foreach ($d in $script:EspDiscosDatos) { $ops.Add(@($d.Pre, ("$($d.Nombre)" -split ' ')[0])) }
        foreach ($op in $ops) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $Win.FindResource('BtnSm'); $b.Content = $op[1]; $b.Tag = $op[0]; $b.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
            $b.Add_Click({ Set-EspDisco "$($this.Tag)" })
            [void]$wpEspDiscos.Children.Add($b)
        }
    }
    Set-EspDisco 'todos'
}
function Set-EspDisco { param([string]$Disco)
    $script:EspDisco = $Disco
    foreach ($b in $wpEspDiscos.Children) {
        $sel = ("$($b.Tag)" -eq $Disco)
        $b.FontWeight = if ($sel) { [System.Windows.FontWeights]::Bold } else { [System.Windows.FontWeights]::Normal }
        $b.BorderBrush = Pincel $(if ($sel) { $Pal.ACC } else { $Pal.LINE })
        $b.Foreground = Pincel $(if ($sel) { $Pal.ACC } else { $Pal.INK })
    }
    $ver = @($script:EspDiscosDatos | Where-Object { $Disco -eq 'todos' -or $_.Pre -eq $Disco })
    # Una barra por disco
    $spEspBarras.Children.Clear()
    foreach ($d in $ver) { [void]$spEspBarras.Children.Add((New-EspBarra $d)) }
    # Tarjetas: totales de lo que se está viendo
    [double]$sob = 0; [double]$tu = 0; [double]$jue = 0; [double]$wn = 0
    foreach ($d in $ver) { $sob += [double]$d.sobra; $tu += [double]$d.tuyo; $jue += [double]$d.juegos; $wn += [double]$d.windows }
    $txtEspSobra.Text = Format-Bytes $sob; $txtEspTuyo.Text = Format-Bytes $tu; $txtEspJuegos.Text = Format-Bytes $jue; $txtEspWindows.Text = Format-Bytes $wn
    $primera = 'detalle'
    foreach ($t in 'sobra', 'tuyo', 'juegos') { if (@($script:ModItems | Where-Object { Test-EspTab $_ $t }).Count) { $primera = $t; break } }
    Set-EspTab $(if ($script:EspTab -and @($script:ModItems | Where-Object { Test-EspTab $_ $script:EspTab }).Count) { $script:EspTab } else { $primera })
}
function Test-EspTab { param($o, [string]$Tab)
    $g = "$($o.Grupo)"
    if ($g -eq '_esp') { return $false }
    if ($script:EspDisco -and $script:EspDisco -ne 'todos' -and -not $g.StartsWith($script:EspDisco)) { return $false }
    switch ($Tab) {
        'sobra'   { return $g.Contains('Se puede borrar') }
        'tuyo'    { return $g.Contains('Revisalo vos') }
        'juegos'  { return $g.Contains('Juegos instalados') }
        default   { return $g.Contains('Más detalle') }
    }
}
function Set-EspTab { param([string]$Tab)
    $script:EspTab = $Tab
    $lstMod.Items.Filter = [Predicate[object]]{ param($o) try { Test-EspTab $o $script:EspTab } catch { $true } }
    $colores = @{ sobra = '#0C8A6A'; tuyo = '#D98A1C'; juegos = '#8A96AD'; detalle = '#4A5568' }
    foreach ($par in @(@('sobra', $bdEspSobra), @('tuyo', $bdEspTuyo), @('juegos', $bdEspJuegos), @('detalle', $bdEspWindows))) {
        $sel = ($par[0] -eq $Tab)
        $par[1].BorderBrush = Pincel $(if ($sel) { $colores[$par[0]] } else { $Pal.LINE })
        $par[1].BorderThickness = New-Object System.Windows.Thickness($(if ($sel) { 2 } else { 1 }))
        $par[1].Background = Pincel $(if ($sel) { '#FFFFFF' } else { $Pal.SUR })
    }
    $txtEspTab.Text = switch ($Tab) {
        'sobra'   { 'Restos de programas que ya no tenés, temporales e instaladores que quedaron. Marcá lo que quieras y tocá Borrar: va a la papelera, carpeta incluida.' }
        'tuyo'    { 'Es tuyo: solo vos sabés qué sirve. Lo que tiene casilla se puede borrar desde acá (va a la papelera); lo demás, abrilo y decidí.' }
        'juegos'  { 'Para no perder partidas guardadas, los juegos se desinstalan desde su launcher (Steam, Epic, Xbox...).' }
        default   { 'Lo que Windows necesita y el detalle completo: qué tipo de archivos ocupan más, carpetas principales y archivos más grandes.' }
    }
    if (-not @($script:ModItems | Where-Object { Test-EspTab $_ $Tab }).Count) { $txtEspTab.Text = 'No hay nada en esta parte.' }
}
foreach ($b in $btnEspSobra, $btnEspTuyo, $btnEspJuegos, $btnEspWindows) { $b.Add_Click({ Set-EspTab "$($this.Tag)" }) }

