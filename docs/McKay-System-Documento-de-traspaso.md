# McKay System: documento de traspaso

- **Autor y dueño del proyecto:** Juan (Buenos Aires, Argentina)
- **Fecha de este documento:** 12 de diciembre de 2026
- **Versión actual de la app:** 3.5.1

**Para qué sirve este documento:** guardar en un solo lugar qué es McKay System, cómo está hecho, qué decisiones se tomaron y en qué estado quedó. Sirve para retomar el proyecto en otra sesión, con otra cuenta o con otra IA. La sección 13 trae un mensaje listo para pegar.

---

## 1. Qué es McKay System

McKay System es una app gratuita de diagnóstico y mantenimiento para Windows 10 y 11, con ventana estilo Windows 11 y textos en español rioplatense.

- Revisa la PC de punta a punta (hardware, discos, drivers, Windows, seguridad) y le pone un **puntaje de salud de 0 a 100**, con lo que conviene hacer primero.
- Explica todo en palabras simples, para gente que no sabe de computadoras.
- **Nunca cambia nada sin permiso.** Cada módulo funciona en dos pasos: *Analizar* (solo lee) y *Aplicar lo marcado* (con confirmación y registro). Casi todo se puede deshacer desde el Historial de cambios.
- No recopila datos personales: todo queda en la PC, en `%LOCALAPPDATA%\McKaySystem`.

El nombre viene del científico Rodney McKay, de la serie *Stargate Atlantis*. Antes se llamaba **Taller PC**. Empezó como scripts CMD para uso propio y para pasar a amigos, y terminó como una app completa publicada en la web y enviada a Microsoft Store.

## 2. Links y datos clave

| Qué | Dato |
|---|---|
| Repositorio (público) | https://github.com/juancelularmotog-hash/McKay-System (antes se llamaba `taller-pc`) |
| Página web | https://juancelularmotog-hash.github.io/McKay-System/ |
| Política de privacidad | https://juancelularmotog-hash.github.io/McKay-System/privacidad.html |
| Descarga directa | https://github.com/juancelularmotog-hash/McKay-System/releases/latest/download/McKay-System.exe |
| Instalar por comando | Ver abajo |
| Cuenta de GitHub | `juancelularmotog-hash` |
| Microsoft Partner Center | Cuenta de desarrollador individual, nombre de editor **juangates** |
| Identidad del paquete (Store) | Name `juangates.McKaySystem` · Publisher `CN=E1E7BD21-F030-4586-9138-F2354220F6D4` · PublisherDisplayName `juangates` |
| Copyright | © 2026 Juan (solo "Juan", sin apellido, por decisión propia) |
| Licencia | Licencia Orión 1.0 (propia, no es de código abierto). Hasta la 3.0.0 era MIT |

Comando para instalar desde PowerShell:

```
irm https://raw.githubusercontent.com/juancelularmotog-hash/McKay-System/main/run.ps1 | iex
```

## 3. Reglas y decisiones del proyecto

Estas reglas las fijó Juan y valen para cualquier cambio futuro.

**Qué tiene que ser la app**

- **Universal:** tiene que andar en cualquier PC o notebook, de marca o armada. Nada atado a un fabricante (nada de Dell SupportAssist, Lenovo Vantage, etc.).
- **Actualizar** no usa Windows Update, ni herramientas de fabricantes, ni la Microsoft Store. Usa winget y detecta componentes que faltan.
- **Limpiar nunca borra archivos personales.** Hay un candado: nunca toca Escritorio, Documentos, Descargas, Imágenes, Videos, Música ni OneDrive.
- Lo que podría ser del usuario viene **desmarcado**.
- **Sin funciones semanales ni programadas**, ni mantenimiento automático. Sin relleno ni funciones que no aportan.
- La **batería nunca entra en el puntaje** (hay PCs que se usan siempre enchufadas).
- El menú lateral queda con todas las secciones sueltas, **sin agrupar**.
- La app no tiene que abrir ninguna consola de PowerShell visible.

**Funciones que se descartaron a propósito:** instalar apps en lote, respaldo, llevar en pendrive, antivirus de terceros, copia de programas entre PCs, más cachés estilo BleachBit, temperaturas con LibreHardwareMonitor (se sacó la temperatura de la placa porque no era real), y "programas que no abrís hace meses".

**Diseño**

- Aspecto Windows 11 nativo, pero premium. Que no parezca "hecho por IA".
- Colores con significado: verde = bien, ámbar = revisar, rojo = problema, gris = información, azul = botones.
- Temas: **Dédalo** (de fábrica: gris acero de nave con una franja azul de consola arriba), **Oscuro** y **Claro**. El Azul marino se quitó.
- Pantalla de carga con ambiente espacial: el borde de un planeta visto desde órbita.

**Nombres y derechos**

- Los nombres internos salen de la mitología de la serie: **Orión** (la licencia), **Dédalo** (el tema de fábrica), **Aurora** (nombre propuesto para la 4.0), **Pegaso** (reservado).
- El logo y todo el arte tienen que ser **originales**. No se usan imágenes, naves ni logos de Stargate, porque son material con copyright.
- No se inventan testimonios, reseñas ni cantidades de descargas en la web.
- Aviso de marcas en la web y el README: "Windows y Microsoft Store son marcas de Microsoft. McKay System no está afiliado a Microsoft."

## 4. Qué hace (secciones de la app)

| Sección | Qué hace |
|---|---|
| Inicio | Resumen en vivo, último mantenimiento, sugerencia |
| Diagnóstico | Hardware, discos (SMART), batería, RAM, drivers, eventos de 90 días, programas, restos y seguridad. Solo lee. Da el puntaje |
| Puntaje e informe | Puntaje por categoría, "qué hacer primero", informe HTML, TXT para pasarle a una IA, historial por equipo |
| ¿Qué le pasa a mi PC? | Asistente por síntomas: lenta, internet, sonido, calor, cuelgues, pantallazo azul (con códigos explicados), arranque, espacio, batería |
| Internet y red | Velocidad (Cloudflare, 4 conexiones), ping, pérdida, Wi-Fi, canales vecinos, comparación de DNS con cambio y vuelta atrás |
| Pruebas manuales | Parlantes, micrófono, cámara, pantalla, teclado, touchpad, cargador, USB |
| Actualizar | Programas con fallas de seguridad o sin soporte, componentes faltantes (Visual C++, .NET, WebView2), versiones nuevas con winget, firmas de Defender, volver a la versión anterior |
| Limpiar | Temporales, registros, volcados, drivers viejos (con respaldo), restos de instaladores de NVIDIA/AMD, cachés de shaders, navegadores y apps, restos de programas desinstalados, accesos rotos. Con el candado de carpetas personales |
| Reparar Windows | Punto de restauración, DISM, SFC, chkdsk, Windows Update, red, Tienda |
| Drivers | Respaldo de todos los drivers, dispositivos con problemas, links al fabricante |
| Rendimiento | Prueba de velocidad con historial, plan de energía, TRIM, optimización de discos, RAM sin XMP, placa de video |
| Seguridad | Lo que Defender no muestra: acceso remoto, cuentas extra, carpetas compartidas, SMBv1, DNS cambiado, tareas y servicios sospechosos, navegador secuestrado, hosts, exclusiones, protecciones de Windows |
| Qué ocupa el disco | Resumen en palabras simples ("Sobra", "Revisalo vos", "Juegos", "No tocar"), con borrado seguro a la papelera desde ahí |
| Optimizar | Arranque, programas de inicio, tareas, actualizadores de fondo, apps preinstaladas, funciones de IA (Copilot, Recall), publicidad, privacidad, efectos visuales. Todo se deshace |
| Desinstalar a fondo | Programas, apps de la Store, juegos de Steam, programas sin desinstalador y componentes ocultos. Busca restos con el puntaje de confianza de Bulk Crap Uninstaller (adaptado, Apache 2.0). Todo va a respaldo |
| Mantenimiento completo | Analiza seis módulos juntos y aplica solo lo recomendado |
| Historial de cambios | Todo lo que cambió la app, con vuelta atrás |
| Ficha técnica | Página imprimible con el hardware, la salud de los discos y la licencia de Windows |
| Acerca de | Versión, ajustes (tema), licencia, privacidad, actualizar y volver a la versión anterior (estos dos últimos solo en la versión de GitHub) |

**Cómo se calcula el puntaje:** cada hallazgo resta según su gravedad (FALLA 30, REVISAR 12, MEJORA 4). Por categoría, el puntaje es `100 · e^(-penalización/70)`. El total pondera Hardware 30 %, Windows 25 %, Seguridad 25 % y Rendimiento 20 %. Si hay alguna FALLA, el total no pasa de 69.

## 5. Arquitectura técnica

- **Lenguaje:** PowerShell 5.1 (el que viene con Windows) + WPF. La ventana es un string XAML con marcadores `{{CLAVE}}` que se reemplazan con la paleta del tema (`$Pal`, en `ui/Temas.ps1`).
- **Módulos en runspaces**, para que la ventana no se congele mientras analizan.
- **Motor común** (`core/Tareas.ps1`): todos los módulos siguen el patrón analizar → lista marcable → aplicar → registrar en el historial.
- **Partes en C#** compiladas al vuelo: `core/Escaner.cs` (recorre el disco rápido) y `core/BuscaRestos.cs` (restos de programas).
- **`core/Common.ps1`:** rutas, `$McKayVersion`, `$McKayCopyright`, `$McKayStore`, ajustes (tema de fábrica `Dedalo`), registro y la función `Start-PSOculto` (lanza scripts sin consola). Incluye la migración de datos de TallerPC a McKaySystem.
- **Permisos:** la app abre sin permisos de administrador y pide UAC solo cuando aplica algo que los necesita (`core/Elevado.ps1`).
- **Lanzador `McKay System.exe`** (`lanzador/McKaySystem.cs`, C# 5, compilado con csc de .NET Framework 4):
  - Sin argumentos, dentro de la carpeta de la app: abre `McKaySystem.ps1` sin ventana de consola.
  - `--ps <script> [--esperar] args`: corre un script oculto.
  - `--instalar`, o suelto fuera de la carpeta: instalador con ventana propia. Baja el zip de la última versión, verifica el SHA256, copia a `%LOCALAPPDATA%\McKaySystem\app` (guarda `app.anterior`), crea accesos directos (AppUserModelID `McKaySystem.App`), registra la desinstalación en Configuración y abre la app.
- **Modo Store:** `$McKayStore` vale verdadero si la app corre desde `WindowsApps` o con `MCKAY_STORE=1`. En ese modo no consulta GitHub, no muestra el aviso de versión nueva y oculta los botones de actualizar y volver atrás (la Store se encarga de eso).
- **Actualizar desde la app (versión GitHub):** prueba primero el exe con `--instalar`, después `run.ps1` bajado a TEMP y, si nada funciona, ofrece abrir la descarga desde la web.
- **Datos del usuario:** `%LOCALAPPDATA%\McKaySystem\` → `informes`, `historial`, `manual`, `logs`, `respaldos`.

### Estructura del repositorio

```
run.ps1                 instalador de una línea (solo ASCII)
index.html              página web (GitHub Pages)
privacidad.html         política de privacidad
LICENSE                 Licencia Orión 1.0
capturas/               capturas reales de la app para la web (.webp)
lanzador/McKaySystem.cs código del McKay System.exe
app/
  McKaySystem.ps1       la app (ventana WPF)
  version.txt           versión actual; cambiarla en main publica una versión nueva
  novedades.json        cambios de cada versión
  splash-fondo.jpg      fondo original de la pantalla de carga
  licencias/            Licencia Orión, avisos de terceros y Apache 2.0
  core/                 Common, Tareas, Elevado, Avisos, Restos, Desinstalar, Escaner.cs, BuscaRestos.cs
  modules/              un archivo por sección (Diagnostico, Limpiar, Actualizar, Seguridad...)
  ui/                   Temas, Inicio, Espacio, Version, Prueba (prueba automática y capturas)
ci/                     Probar.ps1 y Modulo.ps1 (pruebas automáticas)
store/                  todo lo de Microsoft Store
.github/workflows/      pruebas.yml, publicar.yml, vista-previa.yml
docs/                   este documento
```

## 6. Pruebas y publicación automática (GitHub Actions)

- **`pruebas.yml`:** en cada cambio corre `ci/Probar.ps1` en un Windows de GitHub. Revisa la sintaxis, compila el C# y el lanzador, abre la ventana en los 3 temas y prueba los módulos.
- **`publicar.yml`:** se dispara cuando cambia `app/version.txt` en `main`. Corre las pruebas (si fallan, no publica), compila el exe y arma `McKay-System.zip`, `McKay-System.exe` y sus `.sha256`. Si la identidad de la Store es real, arma también `McKay-System-para-Store.msix`. Crea la etiqueta y el release solo.
- **`vista-previa.yml`:** se dispara con un push a la rama `vista-previa`. Corre un diagnóstico real, saca capturas de todas las pantallas en cada tema (también en 1920x1080 para la Store) y las sube a un prerelease llamado "vista-previa".

**Cómo publicar una versión nueva:** cambiar el código, sumar la entrada en `app/novedades.json`, subir `app/version.txt` (por ejemplo a 3.5.2) y hacer push a `main`. Para la Store, después hay que bajar el `.msix` del release y subirlo en Partner Center como un envío nuevo.

## 7. Microsoft Store

**Por qué:** el exe sin firma digital hace aparecer el aviso azul de SmartScreen ("Windows protegió su PC"). Publicar en la Store es gratis para cuentas individuales y Microsoft firma el paquete, así que el aviso desaparece.

**Qué hay en `store/`**

- `identidad.json`: los datos de Partner Center.
- `AppxManifest.plantilla.xml`: x64, Windows 10 1809 o posterior, idioma es-AR, ejecutable `app\McKay System.exe`, capacidades `internetClient` y `runFullTrust`.
- `ArmarMsix.ps1`: arma el MSIX con makepri y makeappx. El último número de versión siempre es 0, como exige la Store.
- `Assets/`: los logos en todos los tamaños.
- `FICHA-TIENDA.md`: todos los textos de la ficha (descripción, novedades, características, palabras clave), la justificación de `runFullTrust`, las notas para certificación y las respuestas del cuestionario de edad (IARC).
- Imágenes de la ficha: logo 300 y 1080, arte de caja 1:1 (1080 y 2160), póster 9:16 (720x1080 y 1440x2160), íconos 300/150/71 y arte de superhéroe 16:9 sin título (3840x2160).

**Qué se cargó en el envío**

- Precio: gratis.
- Categoría: Utilidades y herramientas.
- Política de privacidad: el link a `privacidad.html`.
- Capturas en 1920x1080: Inicio, Diagnóstico, ¿Qué le pasa a mi PC? y Limpiar.
- Imágenes de Xbox: vacías (la app no va a Xbox).
- Justificación de `runFullTrust` (en inglés): la app es de escritorio clásica y necesita correr las herramientas de Windows (PowerShell, DISM, SFC, winget, Windows Update) para diagnosticar y, solo con confirmación, limpiar, reparar y actualizar. No recopila datos y todo cambio se puede deshacer.

**Estado:** enviado el 11/12/2026 a la noche y en certificación. Microsoft avisa por mail. Puede tardar hasta 3 días hábiles, y más por ser el primer envío y por `runFullTrust`.

**Mientras dure la certificación:** no borrar ni mover `privacidad.html` y no cambiar `version.txt`.

## 8. Página web

Está pensada para convencer, siguiendo cómo venden su producto otras empresas. Las secciones van en este orden:

1. Portada: "Tu PC sana y rápida, sin saber de computadoras".
2. Números.
3. "¿Te suena?" con problemas comunes.
4. Tres bloques de funciones con capturas reales.
5. Grilla de las 16 secciones.
6. Seguridad.
7. Comparación con "Muchos optimizadores".
8. Novedades leídas en vivo desde GitHub.
9. Descarga: botón principal al exe, y el comando y el ZIP en "Otras formas".
10. Preguntas frecuentes, incluida la de SmartScreen.
11. Llamado final.
12. Pie con copyright, licencia, privacidad y aviso de marcas.

**Cuando la Store apruebe la app:** cambiar el botón principal por "Descargar desde Microsoft Store" y dejar el exe como segunda opción.

## 9. Licencia Orión 1.0 (resumen)

- **Se puede:** usarla gratis en cualquier PC (también para ayudar a otros), leer el código y compartir los links oficiales (web, repositorio, Store) o copias sin modificar.
- **No se puede, sin autorización escrita de Juan:** modificarla, distribuir versiones modificadas, reutilizar el código, los textos, el nombre o el logo, venderla, ni quitar el aviso de derechos.
- La parte adaptada de Bulk Crap Uninstaller (Marcin Szeniak) sigue bajo Apache 2.0, con sus avisos incluidos en la app.
- Se entrega "tal como está", sin garantía.
- Tiene una sección para Microsoft Store (también valen las condiciones de la Store) y otra de privacidad (con el link a la política).

## 10. Historial de versiones

| Versión | Qué trajo |
|---|---|
| 1.x – 2.x | Época "Taller PC": de scripts CMD a la app WPF con todos los módulos |
| 3.0.0 | Cada versión se prueba sola en Windows antes de salir; actualización verificada con SHA256 y vuelta a la versión anterior |
| 3.1.0 | Nombre McKay System en todos lados, migración de datos, © 2026 Juan y Licencia Orión |
| 3.2.0 / 3.2.1 | Temas Claro, Oscuro y Azul (después Azul marino) |
| 3.3.0 / 3.3.1 | Dédalo de fábrica, pantalla de carga espacial, Inicio más limpio; arreglo de textos negros en temas oscuros |
| 3.4.0 | `McKay System.exe`: sin consolas, instalador de un solo archivo |
| 3.4.1 | Actualizar desde la app con dos caminos de respaldo (el antivirus bloqueaba el método anterior) |
| 3.5.0 | Preparación para la Store: modo Store, política de privacidad, licencia actualizada |
| 3.5.1 | Identidad real de Partner Center; primer paquete MSIX para la Store |

## 11. Problemas que aparecieron y cómo se resolvieron

- **Las pruebas automáticas no terminaban nunca:** un `exit` dentro de un script cargado con punto no cerraba la app. Ahora la prueba deja un código y la app sale con ese código.
- **La prueba de velocidad fallaba si una conexión se caía:** se reemplazó la espera de todas las tareas juntas por un bucle que tolera fallas.
- **GitHub bloqueaba subir etiquetas desde la sesión:** el flujo de publicación ahora crea la etiqueta solo cuando cambia `version.txt`.
- **Títulos en negro en los temas oscuros:** algunos controles de WPF venían con texto negro por defecto. Se les fijó el color del tema.
- **"Acceso denegado" al actualizar desde la app:** el antivirus bloqueaba `powershell -Command irm | iex`. Se sumaron caminos alternativos (el exe instalador y el script bajado a TEMP).
- **Aviso de SmartScreen con el exe nuevo:** pasa con cualquier exe sin firma digital. La solución elegida fue la Microsoft Store.

## 12. Pendientes

- Esperar la certificación. Si la rechazan, corregir según el informe y reenviar.
- Cuando se publique: instalarla desde la Store y probarla, y cambiar el botón principal de la web.
- Probar el instalador `.exe` en otras PCs (todavía no se probó en otro hardware).
- Versión 4.0 "Aurora", pensada como cierre del proyecto: pruebas en más PCs, informe de error que se pueda mandar sin internet, pruebas visuales, uso con teclado y escalado de pantalla (DPI), documentación.
- Idea opcional pendiente de decisión: revisar el estado de las copias de seguridad de Windows.
- Más adelante: mirar en Partner Center las descargas, las reseñas y los informes de errores.

## 13. Cómo retomar con otra IA

Pegá este mensaje al empezar, junto con este documento:

> Hola. Te paso el documento de traspaso de mi proyecto McKay System, una app de mantenimiento para Windows hecha en PowerShell 5.1 + WPF. El repositorio público es github.com/juancelularmotog-hash/McKay-System. Leé todo el documento, sobre todo la sección 3 (reglas que no se negocian) y la 12 (pendientes). Escribime en español rioplatense (con "vos"). Antes de cambiar código, revisá los archivos reales del repositorio. Para publicar una versión se cambia app/version.txt en main y GitHub Actions hace el resto. No uses material de Stargate en el arte, el copyright es "© 2026 Juan" y la licencia es la Licencia Orión 1.0. Lo que quiero hacer ahora es: [escribí acá lo que necesitás].

**Para trabajar con el código:** cloná el repositorio (`git clone https://github.com/juancelularmotog-hash/McKay-System`). Los archivos `.ps1` se guardan en UTF-8 con BOM y saltos de línea CRLF. `run.ps1` tiene que quedar solo en ASCII.

**Guardá este documento fuera de tu cuenta de Claude:** en el repositorio (`docs/`), en tu PC y en tu correo o en la nube.
