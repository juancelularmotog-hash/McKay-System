# McKay System en inglés: plan de trabajo

**Para la IA que lea esto:** Juan quiere que McKay System se pueda usar también en inglés. Esto **no** está hecho todavía. Es un proyecto grande, pensado como su propia versión: la **4.0 "Aurora"** o una 3.7.0, después de publicar la 3.6.0 (ver `docs/PROXIMA-VERSION.md`). Leé antes `docs/McKay-System-Documento-de-traspaso.md`.

## Tamaño real

- Unos **2.500 textos** visibles en unas **12.000 líneas** de PowerShell.
- Por archivo:
  - Diagnóstico: ~480
  - Ventana principal (`McKaySystem.ps1`): ~400
  - Seguridad: ~240
  - Espacio: ~175
  - Asistente: ~140
  - Optimizar: ~140
  - Limpiar: ~140
  - El resto: menos de 100 cada uno.
- Hay **lógica que depende del texto en español**. Hay que cambiarla primero, porque si se traduce sin tocarla, se rompe:
  - `app/ui/Espacio.ps1` (`Test-EspTab`): `$g.Contains('Se puede borrar')`, `'Revisalo vos'`, `'Juegos instalados'`, `'Más detalle'`.
  - `app/McKaySystem.ps1` (~línea 2100, íconos por grupo): `-match 'se puede borrar'`, `'revisalo'`, `'juegos'`, `'no tocar'`, `'tipo de archivo'`, `'restos seguros'`, `'exclusiones'`, `'funciones de ia'`.
  - Buscalo con: `grep -n -E "\.Contains\('|-match '[a-záéíóúñ ]{6,}'" app -r`

## Cómo hacerlo (en orden)

1. **Claves en lugar de textos para la lógica.**
   - Los grupos de cada ítem (`Add-Item -Grupo`) llevan una clave fija además del texto, por ejemplo una propiedad nueva `GrupoClave = 'sobra'`.
   - La lógica compara la clave, nunca el texto.
   - Hacelo primero en español solo y verificá que las pruebas pasen sin cambios visibles.
2. **Tablas de textos.**
   - Crear `app/idiomas/es.psd1` y `app/idiomas/en.psd1`, con un hashtable `clave = 'texto'` cada uno.
   - Agregar en `core/Common.ps1` una función `T` que devuelve el texto en el idioma activo y cae al español si falta la clave. Uso: `T 'clave'`, o `T 'clave' $arg1 $arg2` con `-f` para los textos con datos.
   - El idioma activo es `$McKayIdioma`:
     - Lo que elija la persona (ajuste nuevo `Idioma` en `Get-AjustesApp`).
     - Si no eligió: `es` si el idioma de Windows empieza con `es`, y si no, `en`.
   - Los módulos corren en otro runspace o proceso: tienen que cargar `Common.ps1` (ya lo hacen), así que también reciben `$McKayIdioma`.
3. **Ventana (XAML).**
   - Los textos fijos del XAML pasan a marcadores `{{T:clave}}`. Se reemplazan igual que los colores `{{KEY}}`, en el bloque que hace `$Xaml.Replace(...)`.
4. **Migrar por partes, de lo más visible a lo menos.**
   1. Ventana, menú, Inicio, Acerca y Ajustes (con un selector "Idioma: Español / English").
   2. Diagnóstico, puntaje e informe.
   3. Limpiar, Actualizar, Optimizar.
   4. Asistente y el resto de los módulos.
   5. Registro y textos de consola.
   - Cada parte se publica solo cuando está completa en los dos idiomas. Nada de pantallas mezcladas.
5. **Pruebas.**
   - En `ci/Probar.ps1`, correr la interfaz también con `$env:MCKAY_IDIOMA='en'`.
   - Agregar una prueba que compare que `en.psd1` tiene todas las claves de `es.psd1`.
6. **Store y web.**
   - Manifiesto `store/AppxManifest.plantilla.xml`: agregar `<Resource Language="en-US" />` y, si hace falta, los recursos de `makepri` para los dos idiomas.
   - En Partner Center: **Agregar idioma** → English (United States), con su propia ficha (descripción y capturas en inglés, que `vista-previa.yml` puede sacar con el idioma en inglés).
   - Web: `index-en.html` (o un selector de idioma) y la política de privacidad completa en inglés. Hoy solo tiene un resumen.

## Estilo de los textos

- **Español:** rioplatense, con "vos", simple y sin tecnicismos. No se cambia.
- **Inglés:** neutro estadounidense, el mismo tono simple. Ejemplos: "Your PC, healthy and fast, no computer skills needed", "Nothing changes until you say so".
- Los nombres propios no se traducen: McKay System, Dédalo (en inglés va sin tilde: "Dedalo"), Licencia Orión → "Orion License 1.0".

## Cómo pedirlo con poco presupuesto de IA

Se puede hacer por tandas, una por conversación, en una rama nueva (por ejemplo, `ingles`):

1. Tanda 1: pasos 1 y 2 (claves y función `T`), sin traducir nada.
2. Tanda 2: ventana e Inicio.
3. Siguientes tandas: un módulo por vez, empezando por Diagnóstico.

Después de cada tanda: Actions → Pruebas → Run workflow sobre la rama.
