# Auditoría de producción: estado de los hallazgos

Actualizado el 29 de diciembre de 2026.

✅ Corregido y verificado · 🟡 Corregido, pendiente de verificación · 🟠 Parcialmente resuelto · 🔴 Pendiente · ⚪ Requiere configuración externa · 🔵 Decisión del propietario

«Prueba» es una prueba automática que pasó en un iPhone o en la Mac, en Debug. No sustituye las de dos equipos ni las de Release.

**Total: 11 ✅ · 18 🟡 · 2 🟠 · 1 🔴 · 1 ⚪**

| ID | Prioridad | Problema | Estado | Solución y archivos | Prueba y resultado | Riesgo pendiente | ¿Bloquea? |
| --- | --- | --- | --- | --- | --- | --- | --- |
| DAT-01 | P0 | Datos de ejemplo mezclados con el negocio | 🟡 | No se unen dos negocios con datos: se bloquea y se elige. iCloud no sube nada sin autorizar el equipo. Los ejemplos ya no se cargan en la base real. `Persistence`, `NegociosSeparadosView`, `AjustesView` | «Dos negocios con datos no se mezclan solos»: pasa | La Mac todavía tiene datos ficticios. Falta con iCloud real | Antes de iCloud |
| PRO-01 | P1 | Sin compilar en Release | 🟠 | Debug para iPhone compila. `Pruebas` | iPhone 47 de 47 (modelo 8), Mac 49 de 49 (modelo 9) | Faltan Release, Archive y subir a Git | Sí |
| LEG-01 | P1 | Correo de relleno | ✅ | Correo y teléfono definitivos. `Utilidad`, `privacidad.md` | Búsqueda: no queda ninguno | Publicar la página | No |
| DAT-02 | P1 | Restaurar en dos equipos duplica | 🟡 | Se queda uno por `id`, elegido igual en todos. `Integridad`, modelo 8 | «El mismo registro restaurado en dos equipos queda una vez»: pasa | Falta con dos equipos | Antes de iCloud |
| DAT-03 | P1 | Dos ediciones duplican renglones | 🟡 | Cuentan solo los de la revisión vigente; avisa. Impide guardar sobre una versión vieja. `OperacionesNota`, `Versionado` | «Dos equipos editan la misma nota» y «Guardar sobre una nota que otro cambió»: pasan | Falta con dos equipos | Antes de iCloud |
| DAT-04 | P1 | Una cancelada revive | 🟡 | No se edita una cancelada, y la bitácora la vuelve a cancelar. `Integridad`, `OperacionesNota` | «Una nota cancelada no revive»: pasa, también con respaldos | Falta con dos equipos | Antes de iCloud |
| ICL-01 | P1 | iCloud apagado y sin probar | ⚪ | Código preparado. `ACTIVACION_ICLOUD.md` | Ninguna posible sin licencia | Es la parte menos probada | Solo si serán varios equipos |
| ICL-02 | P1 | Cerrar sesión borra la copia local | 🟡 | No presenta una base vacía como si fuera el negocio; ofrece restaurar; avisa. `Persistence`, `PrimerosPasos` | Ninguna automática | Falta con iCloud real | Antes de iCloud |
| SEG-01 | P1 | Respaldos legibles, con datos del PIN | 🟡 | Sin PIN. Cifrado con código de recuperación, opcional. `Respaldo`, `CofreRespaldo`, `RestaurarView` | «Respaldo cifrado» y «El respaldo no lleva los PIN»: pasan | Activarlo y probar pantalla y Llavero. Los archivos de antes siguen legibles | Sí, activarlo |
| FIN-01 | P1 | «A crédito» incorrecto | ✅ | Suma lo que faltó pagar de cada nota ese día. `CierreDia`, `CierreDiaView` | $10,000 con cobros viejos de $8,000 da $10,000 | — | No |
| FIN-02 | P2 | Siri invierte la deuda | 🟡 | Dice quién debe a quién. `NegocioIntents` | La frase: pasa | Falta decirlo a Siri | No |
| FIN-03 | P2 | Saldo mal descrito en compras | 🟡 | «Nos debe» o «Le debemos». `CompraFormView` | El cálculo: pasa | Falta verlo. Hoy la app no crea contactos «ambos» | No |
| FIN-04 | P2 | Ticket sin el pago | ✅ | Líneas «Pagó» y «Otros movimientos». `Reportes` | «El ticket con pago cuadra a la vista»: pasa | Imprimir uno | No |
| FIN-05 | P2 | Preguntar guarda tarjeta como efectivo | ✅ | Reconoce tarjeta. `AccionesAsistente`, `Asistente` | «Preguntar reconoce tarjeta y el lado del pago»: pasa | — | No |
| FIN-06 | P2 | Pago registrado como cobro | 🟡 | Respeta lo dicho; si no queda claro, pregunta. `AccionesAsistente` | El lado: pasa | Falta la conversación completa | No |
| ICL-03 | P2 | Invitación perdida, acceso retirado | 🟡 | Conserva la invitación; pantalla «Ya no tienes acceso». `Persistence` | Ninguna automática | Falta con dos cuentas | Antes de invitar |
| SEG-02 | P2 | Intentos del PIN se reinician | ✅ | Se guardan; la espera crece hasta 15 minutos. `PIN` | «Cerrar la app no reinicia los intentos»: pasa | — | No |
| SEG-03 | P2 | Todos pueden todo | 🟡 | Perfil de admin (modelo 9, `Usuario.rol`). Solo él agrega o desactiva personas, restablece PIN, respalda, restaura, invita y cambia los datos del negocio. `Perfiles`, `UsuarioViews`, `AjustesView`, `AccesoView` | Prueba automática en Mac; faltan las pantallas a mano | Es un límite de la app, no cifrado: quien tenga el código del equipo puede llegar a los archivos | No |
| SEG-04 | P2 | Cifras en el selector de apps | 🟡 | Se cubre la pantalla. `CubiertaPrivada` | Ninguna automática | Falta verlo en el iPhone | No |
| SEG-05 | P2 | Siri y avisos sin PIN | 🟡 | Interruptores para ambos. `PuertaIntent`, `CierreDia` | Ninguna automática | Siguen encendidos de fábrica | No |
| RES-01 | P2 | Restaurar sin explicar | 🟡 | Muestra fecha, negocio, formato, ventas, cantidades y diferencias. Copia previa obligatoria. Todo o nada. `Respaldo`, `RestaurarView` | Dañado, incompleto, antiguo, más nuevo, de otro negocio: pasan | Falta recorrer la pantalla | Sí, probarlo |
| RES-02 | P2 | Respaldo de demostración | ✅ | No se exporta en demostración y se rechaza al restaurar | «Un respaldo de otro negocio o de demostración no entra»: pasa | — | No |
| REN-01 | P2 | Reportes largos llenan la memoria | 🟡 | Solo el formato visible, y página por página. `ReportesView` | Ninguna automática | Falta medir uno largo | No |
| REN-02 | P2 | Pantalla congelada con mucha información | 🟠 | Bitácora y filtros por lotes, índices. El respaldo **medido** no lo necesita: 8,040 registros en 0.08 s | «Medir respaldo y restauración»: pasa | No se midieron 10,000 ventas con 100,000 movimientos ni Inicio con miles de contactos | No |
| UX-01 | P2 | Cancelar sin confirmar | 🟡 | Pregunta con nombre y monto. `Componentes`, Caja, Gastos, Contactos | Ninguna automática | Falta verlo | No |
| UX-02 | P2 | El manual contradice a la app | ✅ | Formas de pago, Siri, respaldo y PIN. `Manual` | Revisión del texto | — | No |
| LIM-01 | P3 | Código sin uso | ✅ | Quitado | Compila | — | No |
| LIM-02 | P3 | Temporales | 🟡 | Se borran al abrir. `Respaldo` | Ninguna automática | — | No |
| LIM-03 | P3 | CSV con saltos de línea | 🟡 | Se protegen. `Respaldo` | Ninguna automática | Abrir uno en Excel | No |
| LIM-04 | P3 | Archivos personales en Git | 🔴 | Comandos en «Acciones manuales» | — | No entran en la app | No |
| LIM-05 | P3 | 42 advertencias | ✅ | Quedan 3, sin efecto: 2 de Siri y 1 sugerencia de Xcode | Compilación | — | No |
| LIM-06 | P3 | WhatsApp corta «&» | ✅ | `Avisos` | Incluido en «Preguntar reconoce…»: pasa | — | No |
| LIM-07 | P3 | Texto técnico | ✅ | «No crea un negocio nuevo» | Revisión del texto | — | No |

## Lo que faltaba de la auditoría

1. **Cambiar un contacto de «ambos» a un tipo:** ninguna pantalla lo permite. Quité el código que habría podido hacerlo.
2. **$10,000 y $4,000:** da $6,000. Tiene prueba.
3. **«Hoy» a medianoche:** era un error. Inicio, Ventas, Compras, Caja, Gastos y Avisos se quedaban en el día anterior. Corregido; falta verlo de noche.
4. **Privacy Manifest:** no hay otras funciones que declarar. Está completo.
5. **Modelos 1 a 8:** solo agregan datos. Se prueba la conversión desde 5, 6, 7 y 8.
6. **Archivos en Release:** la carpeta entra completa y `Pruebas` queda fuera por `#if DEBUG`. Falta comprobarlo en un Archive.

## Hallazgos nuevos, ya corregidos

- Un equipo que perdía su base creaba un negocio vacío en silencio.
- «Cargar datos de ejemplo» (solo Debug) escribía en la base real: así llegó la información ficticia a la Mac.
- Quitar un pago al editar una nota no dejaba la cancelación en la bitácora.
- No había copia de la base antes de convertirla a un modelo nuevo.

## Compilación

| | iPhone | Mac |
| --- | --- | --- |
| Debug | Compila con el modelo 9; 47 de 47 con el modelo 8 | Compila, 49 de 49 con el modelo 9 |
| Release | Sin construir | Sin construir |

## Acciones manuales

```bash
git rm --cached -r .DS_Store SusAmigosApp/.DS_Store SusAmigosApp/Assets.xcassets/.DS_Store SusAmigosApp.xcodeproj/xcuserdata SusAmigosApp.xcodeproj/project.xcworkspace/xcuserdata _to_delete
git add -A
git commit -m "Modelo 9, perfil de admin, respaldos cifrados y correcciones de la auditoría"
git push
```

El primer comando deja de seguir esos archivos en Git; no los borra de la Mac.

## Si algo sale mal

`_copia_antes_correcciones.tgz` tiene el proyecto de antes de esta etapa. Un equipo que ya abrió el modelo 9 no puede volver a una versión anterior con la misma base: se usa la copia de `AntesDeActualizar` o un respaldo.

## Veredicto por uso

| Uso | Veredicto |
| --- | --- |
| Local en un dispositivo | 🟡 Listo para seguir probando |
| Con información real | 🟠 Todavía no: faltan Release, restaurar en otro equipo y proteger los respaldos |
| Varios dispositivos | 🔴 No, hasta probar con dos equipos |
| CloudKit | ⚪ Preparado, sin comprobar |
| App Store | 🟠 Faltan Archive, licencia y página de privacidad |
| Migrar a Cloudflare en el futuro | 🟡 Datos y formato listos; el resto se hace entonces |
