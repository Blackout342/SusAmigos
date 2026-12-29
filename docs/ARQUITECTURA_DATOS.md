# Arquitectura de datos

Modelo actual: **Negocio 9**. Formato de respaldo: **2**.

## Capas

| Capa | Dónde | Regla |
| --- | --- | --- |
| Pantallas | `Vistas/` | Capturan y muestran. Leen con `@FetchRequest` |
| Reglas del negocio | `OperacionesNota`, `PagosNota`, `Saldos`, `Caja`, `CierreDia`, `Utilidad` | Aquí viven los cálculos y lo que cubren las pruebas |
| Escritura | `RepositorioNegocio`, `Guardado`, `Versionado` | Todo pasa por `Guardado.guardar`: sella, escribe o deshace completo |
| Revisión | `Integridad` | Después de sincronizar o restaurar |
| Base | `Persistence.swift`, Core Data | Dos archivos: `privado.sqlite` y `compartido.sqlite` |
| Exportación | `Respaldo`, `CofreRespaldo` | Formato propio, no depende de Core Data |
| Entrada | `PIN`, `Biometria`, `Sesion` | Protege la pantalla, no cifra la base |

## Entidades

Todo cuelga de una `Empresa`, que es el negocio y su identidad permanente.

| Entidad | Pertenece a | Notas |
| --- | --- | --- |
| Empresa | — | Un negocio |
| Usuario | Empresa | Perfil, PIN local y `rol` (`dueno` = Admin, o vacío) |
| Contacto | Empresa | Cliente, proveedor o ambos |
| Venta, Compra | Empresa, Contacto | Su total es la suma de sus renglones |
| Linea | Venta o Compra | Renglón. Toma el negocio de su nota |
| Abono | Empresa, Contacto y, si aplica, la nota | `cobro` o `pago` |
| Gasto | Empresa | |
| FondoCaja | Empresa | Con cuánto se abrió cada día |
| Equipo | Empresa | Letra de folio de cada aparato |
| Bitacora | Empresa | Solo crece. Nunca se edita |

## Campos de control

| Campo | En | Para qué |
| --- | --- | --- |
| `id` | Todas | Identidad. No cambia al exportar, restaurar ni sincronizar |
| `copia` | Todas | Distingue dos registros físicos con el mismo `id`. No se exporta |
| `versionRegistro` | Todas menos Linea y Bitacora | Sube en cada cambio. Detecta ediciones encimadas |
| `revision` | Venta, Compra, Linea | Los renglones vigentes traen la misma que su nota |
| `creadoEn`, `modificadoEn` | Las que se editan | Informativos. No deciden conflictos |

No se agregaron `eliminadoEn` ni `estadoCancelacion`: nada financiero se borra y la cancelación ya está en `estado` y en la bitácora.

## Reglas

- Los saldos nunca se guardan: se calculan de notas y abonos no cancelados.
- Dinero en `Decimal`, redondeado a centavos por renglón.
- Con alguien que es cliente y proveedor, el saldo es neto: positivo, nos debe.
- Costo de la carne: promedio de todas las compras hasta el fin del mes.
- Existencia: cuartos comprados menos vendidos. La res suelta no descuenta cuartos.
- «A crédito» en el cierre: lo que se fió ese día, menos lo pagado ese mismo día. No cambia después.

## Estados de una nota, un abono o un gasto

`activa` → `editada` (las veces que haga falta) → `cancelada`. De `cancelada` no se regresa.

- **Cancelar** es financiero: deja de sumar y conserva su historia.
- **Editar** corrige y anota el antes y el después.
- **Desactivar** un contacto solo lo esconde.
- **Borrar** solo ocurre con renglones reemplazados por una edición y con registros repetidos.

## Conflictos entre equipos

- **Dos ediciones de la misma nota:** quedan los renglones de ambas, pero cuentan los de la revisión que ganó. Inicio avisa para revisarla.
- **Cancelar y editar a la vez:** la cancelación está en la bitácora y se vuelve a aplicar.
- **El mismo registro dos veces:** queda el de mayor versión; si empatan, el de menor `copia`. Todos los equipos eligen igual.
- **Dos negocios con datos:** no se mezclan. Se bloquea la captura hasta que la persona elija.

## Dependencias de Core Data que permanecen

- `RepositorioNegocio` expone `NSManagedObjectContext`: los formularios editan objetos vivos.
- Las pantallas usan `@FetchRequest`. Se conserva: Core Data seguirá siendo la base local aunque cambie la nube.
- `NSManagedObjectID` se usa solo dentro de la app. Nunca se exporta.

## Permisos

| Acción | Admin | Los demás |
| --- | --- | --- |
| Ventas, compras, cobros, gastos, caja, reportes | Sí | Sí |
| Su propio perfil y su PIN | Sí | Sí |
| Agregar o desactivar personas, restablecer PIN, nombrar admin | Sí | No |
| Respaldo, restaurar, carpeta y código | Sí | No |
| Datos del negocio, iCloud, invitaciones, Siri | Sí | No |

El primer perfil es admin. Si hay varios perfiles y ningún admin, todos pueden administrar hasta que uno lo confirme con el código del equipo. No se puede quitar al último. El respaldo automático corre para cualquiera. Son límites de la app: no cifran la base.

**El admin olvida su PIN:** otro admin lo restablece; o usa el código del equipo y, si los respaldos están protegidos, el código de recuperación. Sin ese código espera 24 horas. Entrar con el PIN correcto cancela la espera.

## Versiones del modelo

De la 1 a la 9 solo se han agregado entidades y campos opcionales, así que la conversión es automática. Las 5, 6, 7 y 8 están en el proyecto y se prueban. Las 1 a 4 están en el historial de Git; ninguna versión se distribuyó. Antes de convertir, la app copia la base a `AntesDeActualizar`.

**Desde el lanzamiento:** no se edita un modelo publicado, no se quitan ni renombran campos, y cada versión nueva lleva su prueba de migración.
