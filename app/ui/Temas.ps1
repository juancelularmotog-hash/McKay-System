#requires -version 5.1
# MCKAY SYSTEM - Colores de la app: Claro, Oscuro y Azul
# Copyright (c) 2026 Juan. Todos los derechos reservados. Licencia Orión 1.0.
# Se carga con punto (dot-source) desde McKaySystem.ps1, antes de armar cualquier ventana.
# En los tres se respeta la regla: verde = bien · ámbar = revisar · rojo = problema · gris = info;
# el azul es solo para botones, links y lo seleccionado.

$McKayTemas = [ordered]@{
    Claro = @{
        BG = '#EDF0F4'; SUR = '#F7F8FA'; SRF = '#FFFFFF'; INK = '#13161B'; INK2 = '#2C323B'; MUTE = '#5B6370'; SOFT = '#8B93A0'
        LINE = '#E2E6EC'; LINE2 = '#EDF0F4'; HOV = '#E6E9EE'; BORD = '#D6DBE2'; BTNH = '#F3F5F8'; NAVH = '#E1E5EB'; NAVP = '#D5DAE1'
        ACC = '#1D5BD6'; ACCH = '#1A50BD'; ACCP = '#17459F'; ACCT = '#EBF2FE'; ACCB = '#C7D8F8'
        OK = '#0B7A55'; OKT = '#E3F4EC'; WARN = '#9A5700'; WARNT = '#FDF0DC'; BAD = '#B4291F'; BADT = '#FCE8E6'; GRAYT = '#EEF0F3'
        INFO = '#41506A'; INFOT = '#ECEFF4'; VERDE = '#0C8A6A'; VERDET = '#E1F3EE'
        TRACK = '#E9EDF2'; CHK = '#A5ADB9'; THUMB = '#C3CAD4'; THUMBH = '#9EA7B3'; ROWH = '#F4F6F9'; CHIP = '#E4E8EE'
        BAR2 = '#BCC4CF'; CHART = '#A3ACB9'; SHD = '#101828'; OVL = '#5913161B'
        ES1 = '#0C8A6A'; ES2 = '#D98A1C'; ES3 = '#8A96AD'; ES4 = '#4A5568'; ES5 = '#C3CAD5'
    }
    Oscuro = @{
        BG = '#121519'; SUR = '#181C22'; SRF = '#1F242C'; INK = '#E7EAEF'; INK2 = '#D2D7DF'; MUTE = '#A1AAB8'; SOFT = '#78818F'
        LINE = '#2F3540'; LINE2 = '#262B33'; HOV = '#2A303A'; BORD = '#3A414D'; BTNH = '#2A303A'; NAVH = '#2A303A'; NAVP = '#333A46'
        ACC = '#3B82F6'; ACCH = '#5A95F7'; ACCP = '#2D6BD8'; ACCT = '#1B2A44'; ACCB = '#2C4778'
        OK = '#3CC48E'; OKT = '#163129'; WARN = '#E5A84A'; WARNT = '#382C18'; BAD = '#F2756A'; BADT = '#3B2020'; GRAYT = '#29303A'
        INFO = '#AAB6CB'; INFOT = '#262E3B'; VERDE = '#3CC48E'; VERDET = '#163129'
        TRACK = '#2C323C'; CHK = '#687181'; THUMB = '#464E5B'; THUMBH = '#5C6574'; ROWH = '#252A33'; CHIP = '#2C323C'
        BAR2 = '#4C5563'; CHART = '#6E7787'; SHD = '#000000'; OVL = '#A0000000'
        ES1 = '#3CC48E'; ES2 = '#E5A84A'; ES3 = '#8E9AB2'; ES4 = '#6D7C96'; ES5 = '#4C5563'
    }
    Azul = @{
        BG = '#D6E7FA'; SUR = '#E8F2FD'; SRF = '#F8FBFF'; INK = '#0B1F3F'; INK2 = '#1E3352'; MUTE = '#44597A'; SOFT = '#7489A8'
        LINE = '#C5DAF2'; LINE2 = '#DCEAFA'; HOV = '#CFE2F8'; BORD = '#B9D0EC'; BTNH = '#EAF3FD'; NAVH = '#C8DDF6'; NAVP = '#B8D2F2'
        ACC = '#1C5FE0'; ACCH = '#1852C4'; ACCP = '#13429E'; ACCT = '#D5E6FD'; ACCB = '#A9C8F5'
        OK = '#0B7A55'; OKT = '#E1F3EC'; WARN = '#9A5700'; WARNT = '#FCEFDA'; BAD = '#B4291F'; BADT = '#FBE6E4'; GRAYT = '#E0EBF7'
        INFO = '#34507A'; INFOT = '#DCE8F6'; VERDE = '#0C8A6A'; VERDET = '#DFF2EE'
        TRACK = '#D3E2F4'; CHK = '#8EA8CA'; THUMB = '#AFC6E2'; THUMBH = '#89A7CC'; ROWH = '#EDF5FE'; CHIP = '#D3E2F4'
        BAR2 = '#A9BFDB'; CHART = '#8EA8CA'; SHD = '#0B1F5C'; OVL = '#590B1F3F'
        ES1 = '#0C8A6A'; ES2 = '#D98A1C'; ES3 = '#8A96AD'; ES4 = '#4A5568'; ES5 = '#B3C8E2'
    }
}
$McKayTemaNombres = @{ Claro = 'Claro'; Oscuro = 'Oscuro'; Azul = 'Azul' }

$TemaActual = "$((Get-AjustesApp).Tema)"
if ($env:MCKAY_TEMA) { $TemaActual = $env:MCKAY_TEMA }   # lo usan las pruebas automáticas
if (-not $McKayTemas.Contains($TemaActual)) { $TemaActual = 'Claro' }
# Se parte del claro: si a un tema le falta un color, usa el del claro
$Pal = @{}
foreach ($k in $McKayTemas.Claro.Keys) { $Pal[$k] = $McKayTemas.Claro[$k] }
foreach ($k in $McKayTemas[$TemaActual].Keys) { $Pal[$k] = $McKayTemas[$TemaActual][$k] }

# Barra de título de Windows con el color del tema (Windows 11; en Windows 10 no hace nada)
function Set-BarraTitulo { param($Ventana)
    try {
        $h = (New-Object System.Windows.Interop.WindowInteropHelper($Ventana)).Handle
        $oscuro = [int]($TemaActual -eq 'Oscuro')
        [void][McKay.Dwm]::DwmSetWindowAttribute($h, 20, [ref]$oscuro, 4)
        foreach ($par in @(@(35, $Pal.BG), @(36, $Pal.INK))) {
            $c = [System.Windows.Media.ColorConverter]::ConvertFromString($par[1])
            $v = [int]$c.R -bor ([int]$c.G -shl 8) -bor ([int]$c.B -shl 16)   # COLORREF: 0x00BBGGRR
            [void][McKay.Dwm]::DwmSetWindowAttribute($h, $par[0], [ref]$v, 4)
        }
    } catch {}
}
