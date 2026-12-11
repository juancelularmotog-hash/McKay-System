# Avisos de terceros

McKay System es Copyright (c) 2026 Juan, con la Licencia Orión 1.0 (ver `Licencia-Orion.txt`).
Una parte del código está adaptada de otro proyecto de código abierto y conserva su propia licencia:

## Bulk Crap Uninstaller

- Proyecto: https://github.com/Klocman/Bulk-Crap-Uninstaller
- Copyright (c) Marcin Szeniak
- Licencia: Apache License 2.0 — https://www.apache.org/licenses/LICENSE-2.0

Archivo de McKay System que contiene código derivado: `app/core/BuscaRestos.cs`
(búsqueda de restos de programas desinstalados, puntaje de confianza y comparación
de nombres Sift4). Basado en:

- `UninstallTools/Junk/Confidence`
- `UninstallTools/Junk/Finders/Drive/CommonDriveJunkScanner.cs`
- `UninstallTools/Junk/Finders/Registry/SoftwareRegKeyScanner.cs`
- `KlocTools/Tools/Sift4.cs`

Cambios hechos: se tradujo a C# 5 sin LINQ para que compile dentro de Windows
PowerShell 5.1, se redujo a lo necesario, los motivos se escribieron en castellano y
se agregaron reglas propias para no ofrecer carpetas del sistema ni de controladores.

El texto completo de la licencia Apache 2.0 está en `Apache-2.0.txt`, en esta misma carpeta.
