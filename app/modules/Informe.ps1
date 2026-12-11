#requires -version 5.1
<#
    MCKAY SYSTEM - Informe del diagnóstico
    -----------------------------------
    Genera tres archivos por cada análisis:
      * HTML: el informe para leer (puntaje, qué hacer primero, evolución y detalle técnico).
      * TXT : el mismo contenido en texto, con instrucciones para pegarlo en una IA.
      * JSON: un resumen que se guarda en el historial del equipo (sin ocultar datos;
              queda solo en esta PC).
#>

$Inv = [Globalization.CultureInfo]::InvariantCulture

function HE { param($t) [System.Net.WebUtility]::HtmlEncode("$t") }
function F { param([string]$Formato) [string]::Format([IFormatProvider]$Inv, $Formato, [object[]]$args) }

function ColorNivel { param($n)
    switch ("$n") { 'FALLA' { '#c42b1c' } 'REVISAR' { '#9d5d00' } 'MEJORA' { '#41506a' } 'OK' { '#0f7b0f' } default { '#6b6b6b' } }
}
function ColorValor { param([int]$v) if ($v -ge 70) { '#0f7b0f' } elseif ($v -ge 50) { '#9d5d00' } else { '#c42b1c' } }

# Reemplaza datos personales (nombre del equipo, usuario, números de serie, MAC) por [OCULTO]
function Ocultar { param([string]$Texto, [string[]]$Sensibles)
    foreach ($s in (@($Sensibles) | Where-Object { $_ } | Select-Object -Unique | Sort-Object Length -Descending)) {
        $Texto = [regex]::Replace($Texto, [regex]::Escape($s), '[OCULTO]', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    [regex]::Replace($Texto, '\b([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b', '[MAC OCULTA]')
}

# ---------------------------------------------------------------------
#  TXT para IA
# ---------------------------------------------------------------------
function New-InformeTxt { param($R)
    $p = $R.Puntaje
    $Lst = New-Object System.Collections.Generic.List[string]
    $Lst.Add('#' * 78)
    $Lst.Add("  INFORME DE DIAGNÓSTICO DE PC  -  McKay System $($R.Version)")
    $Lst.Add(('  Generado: {0:yyyy-MM-dd HH:mm}   Duración: {1} min   Modo: {2}' -f $R.Fecha, $R.DuracionMin, $(if ($R.Completo) { 'Completo' } else { 'Normal' })))
    $Lst.Add(('  Como administrador: {0}   Pruebas manuales: {1}   Datos personales ocultos: {2}' -f $(if ($R.Admin) { 'Sí' } else { 'No' }), $(if ($R.Manual) { 'Sí' } else { 'No' }), $(if ($R.Anonimizado) { 'Sí' } else { 'No' })))
    $Lst.Add('#' * 78)
    $Lst.Add('')
    $Lst.Add('INSTRUCCIONES PARA LA IA QUE ANALICE ESTE INFORME')
    $Lst.Add('Sos un técnico en reparación de computadoras. Este informe lo generó un programa de solo lectura en una PC')
    $Lst.Add('con Windows. Ya trae un puntaje y una lista de prioridades automáticas; usalos como punto de partida, pero')
    $Lst.Add('corregilos si el detalle técnico muestra otra cosa. Respondé en español, en lenguaje claro:')
    $Lst.Add('1. Veredicto: ¿el equipo está APTO, APTO CON OBSERVACIONES o NO APTO? Explicá por qué en pocas líneas.')
    $Lst.Add('2. Problemas, del más grave al menos grave: qué significa cada uno, qué riesgo tiene y qué hacer.')
    $Lst.Add('3. Drivers y BIOS: con el modelo exacto y las versiones listadas, cuáles conviene actualizar.')
    $Lst.Add('4. Programas y restos: qué conviene desinstalar o limpiar. No recomiendes quitar drivers, Visual C++ ni .NET.')
    $Lst.Add('5. Hardware: batería, disco, RAM y procesador, y si conviene alguna mejora (más RAM, SSD, batería).')
    $Lst.Add('6. Qué no se puede saber con este informe (temperaturas, daños físicos, pruebas de estrés) y cómo verificarlo.')
    $Lst.Add('No inventes datos que no estén en el informe; si algo falta, decilo. "[OCULTO]" son datos ocultados por privacidad.')
    $Lst.Add('Niveles: FALLA = problema serio | REVISAR = conviene atenderlo | MEJORA = limpieza u optimización opcional |')
    $Lst.Add('         INFO = dato a tener en cuenta | OK = sin problemas.')
    $Lst.Add('')
    $Lst.Add('=' * 78)
    $Lst.Add(('  PUNTAJE DE SALUD: {0}/100 ({1})' -f $p.Total, $p.Estado))
    $Lst.Add("  VEREDICTO: $($p.Veredicto)")
    $Lst.Add(('  Fallas: {0} | Para revisar: {1} | Mejoras: {2} | Info: {3} | OK: {4}' -f $p.Cuenta.FALLA, $p.Cuenta.REVISAR, $p.Cuenta.MEJORA, $p.Cuenta.INFO, $p.Cuenta.OK))
    $Lst.Add(('  Por categoría: ' + (($p.Categorias | ForEach-Object { '{0} {1}' -f $_.Nombre, $_.Valor }) -join ' | ')))
    $Lst.Add('=' * 78)
    $Lst.Add('')
    $Lst.Add('EQUIPO')
    $Lst.Add(('{0} ({1}) | Placa: {2} | {3} | {4} GB de RAM | {5}' -f $R.Equipo.Modelo, $R.Equipo.Tipo, $R.Equipo.Placa, $R.Equipo.Procesador, $R.Equipo.RAM_GB, $R.Equipo.Windows))
    $Lst.Add('')
    $Lst.Add('QUÉ HACER PRIMERO')
    $i = 0
    foreach ($h in $p.Prioridades) { $i++; $Lst.Add(('{0,2}. [{1}] {2}: {3} {4}' -f $i, $h.Nivel, $h.Componente, $h.Detalle, $(if ($h.Accion) { "=> $($h.Accion)" } else { '' })).TrimEnd()) }
    if (-not $i) { $Lst.Add('Nada urgente.') }
    $Lst.Add('')
    $Lst.Add('RESUMEN POR COMPONENTE')
    foreach ($n in 'FALLA', 'REVISAR', 'MEJORA', 'INFO', 'OK') {
        foreach ($h in @($R.Hallazgos | Where-Object { $_.Nivel -eq $n })) { $Lst.Add(('[{0,-7}] {1}: {2}' -f $h.Nivel, $h.Componente, $h.Detalle)) }
    }
    $Lst.Add('')
    $Lst.Add('#' * 78)
    $Lst.Add('  DETALLE COMPLETO')
    $Lst.Add('#' * 78)
    foreach ($s in $R.Secciones) {
        $Lst.Add(''); $Lst.Add('=' * 78); $Lst.Add("  $($s.Titulo)"); $Lst.Add('=' * 78)
        foreach ($linea in $s.Lineas) { $Lst.Add($linea) }
    }
    $Lst.Add(''); $Lst.Add('=' * 78); $Lst.Add('  LIMITACIONES DE ESTE INFORME'); $Lst.Add('=' * 78)
    foreach ($lim in (Get-Limitaciones)) { $Lst.Add("- $lim") }
    return ($Lst -join "`r`n")
}

function Get-Limitaciones {
    @('No mide la temperatura del procesador ni la velocidad de los ventiladores (Windows no lo expone sin programas extra).',
      'No detecta daños físicos (bisagras, puerto de carga, golpes, pantalla) ni hace pruebas de estrés.',
      'La salud del disco y de la batería es la que informan sus propios chips; una batería genérica puede informar datos falsos.',
      'Para probar la RAM a fondo hace falta el "Diagnóstico de memoria de Windows" (requiere reiniciar).',
      'Este análisis no modificó nada en el equipo.')
}

# ---------------------------------------------------------------------
#  HTML
# ---------------------------------------------------------------------
$CssInforme = @'
:root{color-scheme:light dark;--bg:light-dark(#f3f3f3,#1c1c1c);--srf:light-dark(#fff,#2b2b2b);--srf2:light-dark(#f9f9f9,#242424);--ink:light-dark(#1a1a1a,#f2f2f2);--mute:light-dark(#5c5c5c,#b5b5b5);--line:light-dark(#e3e3e3,#3a3a3a);--acc:light-dark(#005fb8,#60cdff)}
*{box-sizing:border-box;min-width:0}
body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.55 "Segoe UI Variable Text","Segoe UI",system-ui,sans-serif}
h1,h2,h3{font-family:"Segoe UI Variable Display","Segoe UI",system-ui,sans-serif;font-weight:600;letter-spacing:-.01em;margin:0;line-height:1.15}
.top{background:#06122e;color:#fff;padding:28px max(4vw,16px) 30px}
.top .in{max-width:1100px;margin:0 auto}
.top h1{font-size:30px}
.top p{margin:6px 0 0;color:#c9d8f5}
.marca{display:flex;align-items:center;gap:10px;margin-bottom:14px;font-weight:600;font-size:15px;color:#e6eefc}
.marca .logo{flex:none;border-radius:8px}
.wrap{max-width:1100px;margin:0 auto;padding:22px max(4vw,16px) 48px;display:grid;gap:18px}
.card{background:var(--srf);border:1px solid var(--line);border-radius:8px;padding:20px 22px}
.card h2{font-size:20px;margin-bottom:14px}
.sum{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,6fr);gap:18px}
.score{display:flex;gap:22px;align-items:center;flex-wrap:wrap}
.ring{position:relative;width:150px;height:150px;flex:none}
.ring svg{width:100%;height:100%;transform:rotate(-90deg)}
.ring div{position:absolute;inset:0;display:grid;place-content:center;text-align:center}
.ring b{font-size:46px;font-weight:600;line-height:1}
.ring small{color:var(--mute)}
.ver{font-size:17px;font-weight:600;margin:0 0 10px}
.cnt{display:flex;gap:16px;flex-wrap:wrap;font-size:13px;color:var(--mute)}
.cnt strong{display:block;font-size:24px;color:var(--ink);line-height:1.1}
.cat{display:grid;grid-template-columns:7.5em minmax(0,1fr) 2.2em;gap:10px;align-items:center;margin:10px 0}
.cat span:last-child{text-align:right;font-variant-numeric:tabular-nums;font-weight:600}
.bar{height:8px;border-radius:4px;background:var(--line);overflow:hidden}
.bar i{display:block;height:100%;border-radius:4px}
.eq{margin-top:12px;font-size:13px;color:var(--mute)}
ol.pri{margin:0;padding:0;list-style:none;counter-reset:p}
ol.pri li{counter-increment:p;display:grid;grid-template-columns:2em auto minmax(0,1fr);gap:4px 12px;padding:14px 0;border-top:1px solid var(--line)}
ol.pri li:first-child{border-top:0;padding-top:4px}
ol.pri li::before{content:counter(p);font-weight:600;color:var(--mute);grid-row:span 3}
.lv{display:inline-block;font:600 11px/1 Consolas,monospace;padding:5px 7px;border-radius:4px;color:#fff;height:fit-content;white-space:nowrap}
ol.pri .lv{grid-row:span 3}
.pri strong{font-weight:600}
.pri p{margin:0;color:var(--mute)}
.pri .ac{color:var(--ink)}
.pri .ac b{color:var(--acc);font-weight:600}
.mod{display:inline-block;margin-left:6px;font-size:12px;border:1px solid var(--line);border-radius:99px;padding:1px 9px;color:var(--mute);white-space:nowrap}
.evo svg{width:100%;height:170px;display:block}
.evo text{font-size:12px;fill:var(--mute)}
table{width:100%;border-collapse:collapse;font-size:14px}
td{padding:8px 6px;border-top:1px solid var(--line);vertical-align:top}
td:first-child{width:6.5em}
td:nth-child(2){width:28%;font-weight:600}
.catt{font-size:15px;margin:18px 0 6px;color:var(--mute)}
details{border-top:1px solid var(--line)}
details:first-of-type{border-top:0}
summary{cursor:pointer;padding:11px 0;font-weight:600}
pre{margin:0 0 14px;padding:12px;background:var(--srf2);border:1px solid var(--line);border-radius:6px;overflow-x:auto;font:12px/1.45 "Cascadia Mono",Consolas,monospace;white-space:pre}
.ia{display:flex;gap:14px;align-items:center;flex-wrap:wrap}
.ia p{margin:0;color:var(--mute);flex:1 1 18em}
button{font:600 14px "Segoe UI",system-ui,sans-serif;background:var(--acc);color:light-dark(#fff,#002642);border:0;border-radius:4px;min-height:38px;padding:0 16px;cursor:pointer}
ul.lim{margin:0;padding-left:20px;color:var(--mute)}
footer{color:var(--mute);font-size:13px;text-align:center}
@media(max-width:760px){.sum{grid-template-columns:minmax(0,1fr)}ol.pri li{grid-template-columns:auto minmax(0,1fr)}ol.pri li::before{display:none}td:nth-child(2){width:auto}}
@media print{.ia{display:none}details{break-inside:avoid}details>*{display:block}}
'@

$JsInforme = @'
document.getElementById('cp').addEventListener('click',function(){var b=this,t=document.getElementById('ia');function ok(){b.textContent='Copiado';setTimeout(function(){b.textContent='Copiar para una IA'},1800)}
if(navigator.clipboard&&window.isSecureContext){navigator.clipboard.writeText(t.value).then(ok,fb)}else{fb()}
function fb(){t.style.display='block';t.select();try{document.execCommand('copy');ok()}catch(e){b.textContent='Seleccioná y copiá'}t.style.display='none'}});
'@

function New-InformeHtml { param($R, [string]$Txt, $Historial, [scriptblock]$O)
    $p  = $R.Puntaje
    $sb = New-Object System.Text.StringBuilder
    $A  = { param([string]$s) [void]$sb.Append($s) }
    $Tx  = { param($s) HE (& $O $s) }   # texto ocultado si corresponde y escapado para HTML

    & $A '<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
    & $A ('<title>Diagnóstico {0:yyyy-MM-dd HH:mm} - McKay System</title><style>' -f $R.Fecha)
    & $A $CssInforme
    & $A '</style></head><body>'

    # Encabezado
    $modo = if ($R.Completo) { 'completo' } else { 'normal' }
    & $A ('<header class="top"><div class="in"><div class="marca">{0}McKay System</div><h1>Informe de diagnóstico</h1>' -f $McKayLogoSvg)
    & $A ('<p>{0} · {1:dd/MM/yyyy HH:mm} · análisis {2} de {3} min{4}</p></div></header>' -f (& $Tx $R.Equipo.Modelo), $R.Fecha, $modo, $R.DuracionMin, $(if (-not $R.Admin) { ' · sin permisos de administrador (datos parciales)' } else { '' }))
    & $A '<main class="wrap">'

    # Puntaje + categorías
    $circ = 2 * [math]::PI * 52
    $dash = F '{0:0.0} {1:0.0}' ($circ * $p.Total / 100) $circ
    $col  = ColorValor $p.Total
    & $A '<section class="sum"><div class="card"><div class="score">'
    & $A ('<div class="ring"><svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="52" fill="none" stroke="var(--line)" stroke-width="10"/><circle cx="60" cy="60" r="52" fill="none" stroke="{0}" stroke-width="10" stroke-linecap="round" stroke-dasharray="{1}"/></svg><div><b>{2}</b><small>{3}</small></div></div>' -f $col, $dash, $p.Total, (HE $p.Estado))
    & $A ('<div><p class="ver">{0}</p><div class="cnt">' -f (HE $p.Veredicto))
    foreach ($n in @(@('FALLA', 'fallas'), @('REVISAR', 'para revisar'), @('MEJORA', 'mejoras'), @('OK', 'en orden'))) {
        & $A ('<div><strong style="color:{0}">{1}</strong>{2}</div>' -f $(if ($n[0] -eq 'OK') { 'var(--ink)' } else { ColorNivel $n[0] }), $p.Cuenta.($n[0]), $n[1])
    }
    & $A '</div></div></div>'
    $e = $R.Equipo
    & $A ('<p class="eq">{0} · {1} · {2} GB de RAM · {3}</p></div>' -f (& $Tx $e.Placa), (HE $e.Procesador), $e.RAM_GB, (HE $e.Windows))
    & $A '<div class="card"><h2>Salud por categoría</h2>'
    foreach ($c in $p.Categorias) {
        & $A ('<div class="cat"><span>{0}</span><div class="bar"><i style="width:{1}%;background:{2}"></i></div><span>{1}</span></div>' -f (HE $c.Nombre), $c.Valor, (ColorValor $c.Valor))
    }
    & $A '<p class="eq">El puntaje resta más por las fallas que por los detalles. Con alguna falla, el total no pasa de 69.</p></div></section>'

    # Qué hacer primero
    & $A '<section class="card"><h2>Qué hacer primero</h2>'
    if (@($p.Prioridades).Count) {
        & $A '<ol class="pri">'
        foreach ($h in $p.Prioridades) {
            & $A ('<li><span class="lv" style="background:{0}">{1}</span><strong>{2}{3}</strong><p>{4}</p>' -f (ColorNivel $h.Nivel), $h.Nivel, (& $Tx $h.Componente), $(if ($h.Modulo) { '<span class="mod">Módulo ' + (HE $h.Modulo) + '</span>' } else { '' }), (& $Tx $h.Detalle))
            if ($h.Accion) { & $A ('<p class="ac"><b>Qué hacer:</b> {0}</p>' -f (& $Tx $h.Accion)) } else { & $A '<p></p>' }
            & $A '</li>'
        }
        & $A '</ol>'
    } else { & $A '<p>No hay nada urgente. La PC está en orden.</p>' }
    & $A '</section>'

    # Evolución (este análisis + los anteriores)
    $puntos = @(@($Historial | Sort-Object { $_.Fecha }) | ForEach-Object { [pscustomobject]@{ Fecha = "$($_.Fecha)"; Total = [int]$_.Total } })
    $puntos += [pscustomobject]@{ Fecha = $R.Fecha.ToString('yyyy-MM-dd HH:mm'); Total = [int]$p.Total }
    if ($puntos.Count -ge 2) {
        $ultimos = @($puntos | Select-Object -Last 12)
        $Ancho = 1000; $Alto = 170; $ml = 36; $mr = 20; $mt = 16; $mb = 30
        $dx = ($Ancho - $ml - $mr) / [math]::Max(1, $ultimos.Count - 1)
        $Y = { param($v) $mt + ($Alto - $mt - $mb) * (1 - $v / 100) }
        & $A '<section class="card evo"><h2>Evolución del puntaje</h2>'
        & $A (F '<svg viewBox="0 0 {0} {1}" preserveAspectRatio="none" role="img" aria-label="Puntaje en los últimos análisis">' $Ancho $Alto)
        foreach ($g in 0, 50, 100) { & $A (F '<line x1="{0}" x2="{1}" y1="{2:0.0}" y2="{2:0.0}" stroke="var(--line)"/><text x="0" y="{3:0.0}">{4}</text>' $ml ($Ancho - $mr) (& $Y $g) ((& $Y $g) + 4) $g) }
        $pts = @(foreach ($i in 0..($ultimos.Count - 1)) { F '{0:0.0},{1:0.0}' ($ml + $i * $dx) (& $Y $ultimos[$i].Total) })
        & $A ('<polyline fill="none" stroke="var(--acc)" stroke-width="3" points="{0}"/>' -f ($pts -join ' '))
        for ($i = 0; $i -lt $ultimos.Count; $i++) {
            $x = $ml + $i * $dx; $yv = & $Y $ultimos[$i].Total
            & $A (F '<circle cx="{0:0.0}" cy="{1:0.0}" r="5" fill="var(--acc)"/>' $x $yv)
            if ($i -eq 0 -or $i -eq $ultimos.Count - 1 -or $ultimos.Count -le 6) {
                $anc = if ($i -eq 0) { 'start' } elseif ($i -eq $ultimos.Count - 1) { 'end' } else { 'middle' }
                & $A (F '<text x="{0:0.0}" y="{1}" text-anchor="{2}">{3} ({4})</text>' $x ($Alto - 8) $anc ("$($ultimos[$i].Fecha)".Substring(0, 10)) $ultimos[$i].Total)
            }
        }
        & $A '</svg></section>'
    }

    # Todo lo revisado
    & $A '<section class="card"><h2>Todo lo revisado</h2>'
    foreach ($c in $PesoCategoria.Keys) {
        $hs = @($R.Hallazgos | Where-Object { $_.Categoria -eq $c } | Sort-Object @{ e = { $OrdenNivel["$($_.Nivel)"] } })
        if (-not $hs.Count) { continue }
        & $A ('<h3 class="catt">{0}</h3><table>' -f $c)
        foreach ($h in $hs) { & $A ('<tr><td><span class="lv" style="background:{0}">{1}</span></td><td>{2}</td><td>{3}</td></tr>' -f (ColorNivel $h.Nivel), $h.Nivel, (& $Tx $h.Componente), (& $Tx $h.Detalle)) }
        & $A '</table>'
    }
    & $A '</section>'

    # Detalle técnico
    & $A '<section class="card"><h2>Detalle técnico</h2>'
    foreach ($s in $R.Secciones) {
        & $A ('<details><summary>{0}</summary><pre>{1}</pre></details>' -f (& $Tx $s.Titulo), (& $Tx (($s.Lineas | ForEach-Object { $_ }) -join "`n").Trim("`n")))
    }
    & $A '</section>'

    # Copiar para IA + limitaciones
    & $A '<section class="card ia"><button type="button" id="cp">Copiar para una IA</button><p>Copia el informe completo con instrucciones para que una IA (Claude, ChatGPT) te dé una segunda opinión. El archivo .txt de la misma carpeta tiene lo mismo.</p>'
    & $A ('<textarea id="ia" style="display:none" readonly>{0}</textarea></section>' -f (HE $Txt))
    & $A '<section class="card"><h2>Límites de este informe</h2><ul class="lim">'
    foreach ($l in (Get-Limitaciones)) { & $A ('<li>{0}</li>' -f (HE $l)) }
    & $A '</ul></section>'
    & $A ('<footer>McKay System {0} · {2} · github.com/{1}</footer></main><script>' -f $R.Version, $McKayRepo, $McKayCopyright)
    & $A $JsInforme
    & $A '</script></body></html>'
    return $sb.ToString()
}

# ---------------------------------------------------------------------
#  Guardar todo
# ---------------------------------------------------------------------
function Save-Diagnostico { param($Resultado, [string[]]$Sensibles, [string]$Salida)
    if (-not $Salida) { $Salida = Join-Path $McKayDatos 'informes' }
    if (-not (Test-Path $Salida)) { New-Item -ItemType Directory -Path $Salida -Force | Out-Null }
    $anon = [bool]$Resultado.Anonimizado
    $sens = $Sensibles
    # Sin GetNewClosure: así el bloque ve las funciones del script (Ocultar) y,
    # por el alcance dinámico de PowerShell, también $anon y $sens.
    $O = { param($t) if ($anon) { Ocultar "$t" $sens } else { "$t" } }

    $base     = 'Diagnostico_{0:yyyy-MM-dd_HHmm}' -f $Resultado.Fecha
    $txtPath  = Join-Path $Salida "$base.txt"
    $htmlPath = Join-Path $Salida "$base.html"
    $hist     = @(Get-Historial -Max 11)

    $txt  = & $O (New-InformeTxt $Resultado)
    $html = New-InformeHtml -R $Resultado -Txt $txt -Historial $hist -O $O
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    [IO.File]::WriteAllText($txtPath, $txt, $utf8)
    [IO.File]::WriteAllText($htmlPath, $html, $utf8)

    # Resumen para el historial (queda solo en esta PC)
    $p = $Resultado.Puntaje
    $resumen = [pscustomobject]@{
        Fecha       = $Resultado.Fecha.ToString('yyyy-MM-dd HH:mm')
        Version     = $Resultado.Version
        Completo    = $Resultado.Completo
        Total       = $p.Total
        Estado      = $p.Estado
        Veredicto   = $p.Veredicto
        Cuenta      = $p.Cuenta
        Categorias  = @($p.Categorias | Select-Object Nombre, Valor)
        Prioridades = @($p.Prioridades | Select-Object -First 8 Componente, Nivel, Detalle, Accion, Modulo, Categoria)
        Equipo      = $Resultado.Equipo
        Html        = $htmlPath
        Txt         = $txtPath
    }
    $jsonPath = Join-Path $McKayDatos ('historial\{0:yyyyMMdd_HHmmss}.json' -f $Resultado.Fecha)
    [IO.File]::WriteAllText($jsonPath, ($resumen | ConvertTo-Json -Depth 6), $utf8)

    [pscustomobject]@{ Html = $htmlPath; Txt = $txtPath; Json = $jsonPath }
}
