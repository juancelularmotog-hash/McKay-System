# McKay System en Microsoft Store: todo lo que pide Partner Center

Textos listos para copiar y pegar al crear la ficha de la app. Están en el orden en que aparecen en Partner Center.

---

## 1. Datos de la app (Product identity)

Se completan solos al reservar el nombre **McKay System**. Copiá estos tres valores en `store/identidad.json`, o pasáselos a Claude, y GitHub arma el paquete en cada versión.

| Campo de Partner Center | Va en `identidad.json` como |
|---|---|
| Package/Identity/Name | `Name` |
| Package/Identity/Publisher | `Publisher` (empieza con `CN=`) |
| Package/Properties/PublisherDisplayName | `PublisherDisplayName` |

## 2. Precio y disponibilidad

- **Precio:** gratis.
- **Mercados:** todos. La app está en castellano y funciona en cualquier país.
- **Visibilidad:** pública.

## 3. Propiedades

- **Categoría:** Utilidades y herramientas (Utilities & tools). Subcategoría: Copia de seguridad y administración (o la que más se acerque a "mantenimiento").
- **Política de privacidad (URL):** https://juancelularmotog-hash.github.io/McKay-System/privacidad.html
- **Sitio web:** https://juancelularmotog-hash.github.io/McKay-System/
- **Contacto de soporte:** mckaysystem.soporte@gmail.com (desde la 3.6.0; antes: https://github.com/juancelularmotog-hash/McKay-System/issues)
- **Requisitos del sistema:** Windows 10 versión 1809 o posterior, o Windows 11. 64 bits. Teclado y mouse.
- **Requiere internet:** no para revisar la PC; sí para actualizar programas, buscar drivers y medir la velocidad.

## 4. Clasificación por edad

Partner Center hace un cuestionario (IARC). Respuestas:

- **Tipo de app:** utilidad, no es un juego.
- **Violencia, contenido sexual, lenguaje, drogas, juegos de azar:** no.
- **Comparte la ubicación del usuario:** no.
- **Permite que los usuarios se comuniquen o compartan contenido entre sí:** no.
- **Compras dentro de la app:** no.
- **Navegador web sin restricciones:** no. Solo abre enlaces en el navegador del sistema.

Resultado esperado: apta para todo público (3+).

## 5. Paquete

Subí `McKay-System-para-Store.msix`, que está en la versión publicada en GitHub (Releases). Ese archivo aparece cuando `identidad.json` tiene los datos reales.

### Capacidad restringida: runFullTrust (justificación)

Partner Center pide explicar por qué la app usa `runFullTrust`. Texto para pegar:

> McKay System is a classic desktop (Win32) maintenance tool for Windows. It needs full trust to run the built-in Windows tools it relies on (PowerShell, DISM, SFC, winget, Windows Update) in order to diagnose the PC and, only after the user reviews and confirms each change, clean temporary files, repair Windows components and update installed programs. Changes that require administrator rights trigger the standard Windows UAC prompt. The app collects no personal data and every change can be undone from its change history.

### Notas para la certificación (Notes for certification)

> No account or login is needed. To test: open McKay System; the Home page shows a live summary. "Diagnóstico" → "Diagnosticar ahora" runs a read-only analysis (5–8 minutes) and shows a health score. "Limpiar" → "Analizar ahora" lists what can be cleaned; nothing is deleted until the user presses the apply button. Administrator rights are only requested (UAC) when applying changes that need them. The app is in Spanish.

## 6. Ficha de la Store (idioma: español)

### Nombre

McKay System

### Descripción corta (hasta 100 caracteres)

Revisá tu PC, entendé qué tiene y arreglala con tu permiso. Gratis y sin publicidad.

### Descripción

McKay System revisa tu PC con Windows de punta a punta, te dice qué tiene en palabras simples y lo arregla solo cuando vos decís que sí. Todo lo que cambia se puede deshacer.

**Sabé cómo está tu PC en un par de minutos.** El diagnóstico revisa el hardware, los discos y su salud, los drivers, Windows y la seguridad, y te da un puntaje de 0 a 100 con lo que conviene hacer primero.

**Contale qué le pasa.** ¿Anda lenta, no hay internet, no se escucha, se calienta, tuvo un pantallazo azul? Marcás el síntoma y revisa solo eso, con arreglos de lo más simple a lo más profundo.

**Ves cada cambio antes de que pase.** Limpiar, optimizar, actualizar o reparar: siempre aparece la lista exacta y lo que podría ser tuyo viene desmarcado. Tus fotos, documentos y descargas nunca se tocan.

**Todo en una sola app:**
- Diagnóstico con puntaje de salud e informe para guardar
- ¿Qué le pasa a mi PC?, para revisar por síntoma
- Limpieza de temporales, cachés y restos de programas
- Optimización del arranque, de la publicidad y de las apps que sobran
- Actualización de programas, empezando por los que tienen fallas de seguridad
- Desinstalación a fondo, con todos los restos y un respaldo
- Reparación de Windows con sus herramientas oficiales (DISM y SFC)
- Drivers, seguridad, internet y red, rendimiento y qué ocupa el disco
- Historial de cambios con su botón para volver atrás
- Ficha técnica del equipo, ideal para vender o comprar una PC usada

**Pensada para no romper nada.** No tiene publicidad, cuentas ni versión paga. No envía tus datos a ningún lado. Pide permisos de administrador solo cuando aplicás algo que los necesita.

### Novedades de esta versión

Usar el texto de `app/novedades.json` de la versión que se sube. Lo muestra también la página de Releases.

### Características (una por línea, hasta 20)

- Diagnóstico completo con puntaje de salud de 0 a 100
- Revisión por síntoma: lenta, sin internet, sin sonido, se calienta
- Muestra cada cambio antes de hacerlo y todo se puede deshacer
- Tus archivos personales nunca se tocan
- Limpieza de temporales, cachés y restos de programas
- Optimización del arranque y de las apps que sobran
- Actualización de programas con prioridad en seguridad
- Desinstalación a fondo con respaldo
- Reparación de Windows con DISM y SFC
- Revisión de drivers y de seguridad
- Prueba de velocidad de internet y DNS
- Ficha técnica para imprimir
- Tres colores: Dédalo, Oscuro y Claro
- Sin publicidad, sin cuentas y sin envío de datos

### Palabras clave (hasta 7)

mantenimiento, limpiar PC, optimizar Windows, diagnóstico, reparar Windows, drivers, acelerar PC

### Capturas de pantalla

Usar las imágenes `tienda-dedalo*.png` de la vista previa de GitHub. Son de 1920×1080; la Store pide 1366×768 o más. Orden sugerido:

1. `tienda-dedalo.png`: Inicio
2. `tienda-dedalo-diagnostico.png`: Diagnóstico
3. `tienda-dedalo-asistente.png`: ¿Qué le pasa a mi PC?
4. `tienda-dedalo-limpiar.png`: Limpiar

Texto de cada captura (opcional): "Tu PC de un vistazo", "Un puntaje de salud con lo que conviene hacer primero", "Revisá solo lo que le pasa", "Ves cada cambio antes de que pase".

### Logos de la ficha

- **Logo 1:1 (300×300 y 1080×1080):** `store/logo-tienda-300.png` y `store/logo-tienda-1080.png`
- Los logos del paquete ya están en `store/Assets`.

### Copyright y marca

- **Copyright:** © 2026 Juan. Todos los derechos reservados.
- **Información adicional de licencia:** Licencia Orión 1.0. Incluye código adaptado de Bulk Crap Uninstaller (Apache 2.0), detallado en la app, en Acerca de › Licencias.

---

## Revisión de derechos (hecha antes de publicar)

- **Código propio:** todo es de Juan (© 2026, Licencia Orión 1.0), salvo la búsqueda de restos de Desinstalar a fondo, adaptada de Bulk Crap Uninstaller (Apache 2.0). Eso está permitido mientras se mantenga el aviso: está en `app/licencias` y en Acerca de.
- **Logo, pantalla de carga e íconos:** son dibujos propios. Los íconos de la app son los de Windows (Segoe Fluent Icons), que vienen con el sistema.
- **Nombres:** "McKay" es un apellido común. El color Dédalo y la Licencia Orión usan nombres de la mitología griega. En la ficha, la página y la app no se nombran series, personajes ni marcas ajenas, y así tiene que seguir.
- **Marcas de terceros:** Windows, Microsoft Defender, Cloudflare, Google y los fabricantes aparecen solo para decir con qué funciona la app o adónde lleva un enlace. Es un uso descriptivo y no da a entender que la recomienden.
- **Capturas:** son de la app misma, en una PC de pruebas.
