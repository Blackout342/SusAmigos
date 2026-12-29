# Migración futura a Cloudflare

Propuesta. **Nada de esto está implementado.** Consultado el 29 de diciembre de 2026; revisar los límites antes de empezar.

## Arquitectura

App (Core Data local, trabaja sin internet) → API en Workers → D1 (datos) y R2 (fotos y respaldos).

La app nunca habla directo con D1 ni R2 y nunca lleva credenciales de Cloudflare. Entra con una sesión por persona y equipo, que se puede revocar. El Worker comprueba en cada petición que esa persona pertenece al negocio.

## Límites que cambian el diseño

| Límite | Efecto |
| --- | --- |
| [2 MB por fila o valor](https://developers.cloudflare.com/d1/platform/limits/) | Las fotos van a R2 |
| [100 parámetros por consulta](https://developers.cloudflare.com/d1/platform/limits/) | Importar en bloques pequeños |
| [10 GB por base; 500 MB en el plan gratis](https://developers.cloudflare.com/d1/platform/limits/) | Sobra para un negocio |
| [`batch()` es una transacción; no se aceptan BEGIN ni COMMIT](https://developers.cloudflare.com/d1/worker-api/d1-database/) | Nota, renglones y pago van en un mismo `batch` |
| [Llaves foráneas activas](https://developers.cloudflare.com/d1/sql-api/foreign-keys/) | Respetar el orden, o `PRAGMA defer_foreign_keys = on` |
| [Time Travel: 30 días en plan de pago, 7 en el gratis](https://developers.cloudflare.com/d1/reference/time-travel/) | Ayuda, pero no reemplaza el respaldo propio. Regresar reescribe la base entera |

## Cómo se guardan los valores

- **Dinero:** `INTEGER` en centavos. SQLite suma enteros sin error; los decimales flotantes no.
- **Kilos:** `INTEGER` en gramos. **Precio por kilo:** `INTEGER` en milésimas de peso.
- Si un valor del respaldo no cabe exacto en esas unidades, la importación se detiene. No se redondea.
- **Fechas:** `INTEGER` en microsegundos Unix UTC. **Día de caja:** `TEXT` `AAAA-MM-DD`, en la zona del negocio.
- **UUID:** `TEXT` en mayúsculas, el mismo de hoy.

## Tablas

Todas llevan `negocio_id`, `version` y `cambio` (número que el servidor sube con cada escritura). Llave primaria: `(negocio_id, id)`. `cambio` es único por negocio.

```sql
CREATE TABLE negocio (
  id TEXT PRIMARY KEY, nombre TEXT NOT NULL, creado_en INTEGER NOT NULL,
  telefono_ticket TEXT, direccion_ticket TEXT, mensaje_ticket TEXT,
  responsable TEXT, domicilio TEXT, correo TEXT,
  zona TEXT NOT NULL DEFAULT 'America/Monterrey',
  version INTEGER NOT NULL DEFAULT 1, ultimo_cambio INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE contacto (
  negocio_id TEXT NOT NULL REFERENCES negocio(id), id TEXT NOT NULL,
  nombre TEXT NOT NULL, tipo TEXT NOT NULL CHECK (tipo IN ('cliente','proveedor','ambos')),
  negocio_nombre TEXT, telefono TEXT, telefono2 TEXT, correo TEXT, direccion TEXT, ciudad TEXT, notas TEXT,
  limite_centavos INTEGER NOT NULL DEFAULT 0, foto_r2 TEXT, activo INTEGER NOT NULL DEFAULT 1,
  creado_por TEXT, creado_en INTEGER, modificado_en INTEGER,
  version INTEGER NOT NULL, cambio INTEGER NOT NULL,
  PRIMARY KEY (negocio_id, id)
);
-- Venta y Compra comparten forma; tipo las distingue.
CREATE TABLE nota (
  negocio_id TEXT NOT NULL REFERENCES negocio(id), id TEXT NOT NULL,
  tipo TEXT NOT NULL CHECK (tipo IN ('venta','compra')),
  folio INTEGER NOT NULL, fecha INTEGER NOT NULL, contacto_id TEXT NOT NULL,
  total_centavos INTEGER NOT NULL CHECK (total_centavos >= 0),
  estado TEXT NOT NULL CHECK (estado IN ('activa','editada','cancelada')),
  forma_pago TEXT, notas TEXT, revision TEXT,
  creado_por TEXT, creado_en INTEGER, creado_dispositivo TEXT,
  modificado_por TEXT, modificado_en INTEGER, modificado_dispositivo TEXT,
  version INTEGER NOT NULL, cambio INTEGER NOT NULL,
  PRIMARY KEY (negocio_id, id),
  FOREIGN KEY (negocio_id, contacto_id) REFERENCES contacto(negocio_id, id)
);
CREATE INDEX nota_fecha ON nota(negocio_id, tipo, fecha);
CREATE INDEX nota_contacto ON nota(negocio_id, contacto_id);
CREATE TABLE renglon (
  negocio_id TEXT NOT NULL, id TEXT NOT NULL, nota_id TEXT NOT NULL, revision TEXT,
  orden INTEGER NOT NULL, producto TEXT NOT NULL, cuartos INTEGER NOT NULL DEFAULT 0,
  gramos INTEGER NOT NULL, precio_milesimas INTEGER NOT NULL, importe_centavos INTEGER NOT NULL,
  PRIMARY KEY (negocio_id, id),
  FOREIGN KEY (negocio_id, nota_id) REFERENCES nota(negocio_id, id)
);
CREATE INDEX renglon_nota ON renglon(negocio_id, nota_id);
CREATE TABLE abono (
  negocio_id TEXT NOT NULL, id TEXT NOT NULL, contacto_id TEXT NOT NULL, nota_id TEXT,
  direccion TEXT NOT NULL CHECK (direccion IN ('cobro','pago')), monto_centavos INTEGER NOT NULL,
  forma_pago TEXT NOT NULL, fecha INTEGER NOT NULL,
  estado TEXT NOT NULL CHECK (estado IN ('activa','editada','cancelada')), notas TEXT,
  creado_por TEXT, creado_en INTEGER, creado_dispositivo TEXT,
  modificado_por TEXT, modificado_en INTEGER, modificado_dispositivo TEXT,
  version INTEGER NOT NULL, cambio INTEGER NOT NULL,
  PRIMARY KEY (negocio_id, id),
  FOREIGN KEY (negocio_id, contacto_id) REFERENCES contacto(negocio_id, id),
  FOREIGN KEY (negocio_id, nota_id) REFERENCES nota(negocio_id, id)
);
CREATE INDEX abono_fecha ON abono(negocio_id, fecha);
CREATE INDEX abono_contacto ON abono(negocio_id, contacto_id);
-- gasto: como abono, sin contacto ni nota, con categoria y concepto.
-- fondo_caja: (negocio_id, dia) UNIQUE, monto_centavos.
-- equipo: (negocio_id, letra) UNIQUE.
-- persona: sin PIN. El PIN sigue siendo de cada aparato.
CREATE TABLE bitacora (
  negocio_id TEXT NOT NULL, id TEXT NOT NULL, fecha INTEGER NOT NULL, usuario TEXT, dispositivo TEXT,
  accion TEXT NOT NULL, entidad TEXT NOT NULL, referencia_id TEXT, folio INTEGER, detalle TEXT, cambio INTEGER NOT NULL,
  PRIMARY KEY (negocio_id, id)
);
-- Cada petición trae su identificador: repetirla no la aplica dos veces.
CREATE TABLE operacion (
  negocio_id TEXT NOT NULL, id TEXT NOT NULL, dispositivo_id TEXT NOT NULL, recibida INTEGER NOT NULL, resultado TEXT NOT NULL,
  PRIMARY KEY (negocio_id, id)
);
```

| Core Data | D1 |
| --- | --- |
| Empresa | negocio |
| Venta, Compra | nota |
| Linea | renglon |
| Contacto, Abono, Gasto, Bitacora, FondoCaja, Equipo | una tabla cada una |
| Usuario | persona, sin PIN |
| Contacto.foto, Usuario.foto | R2: `negocio/{id}/fotos/{sha256}`, privado |

`copia` no se migra: existe por CloudKit. Con llave primaria en el servidor no hay registros repetidos.

## Sincronización

- **Subir:** cada guardado crea una operación con su UUID, los registros y la versión que leyó. Se reintenta con el mismo UUID.
- **Conflicto:** si la versión no coincide, el servidor responde 409 con lo actual. No decide por fecha. La persona elige, como hoy con las notas encimadas.
- **Cancelar gana siempre:** el servidor rechaza pasar de `cancelada` a otro estado.
- **Bajar:** la app pide lo que tenga `cambio` mayor al último que recibió, por páginas, y guarda el avance en la misma transacción.
- **Borrar:** nada financiero. Un contacto se desactiva.
- **Accesos:** al revocar un equipo, su sesión deja de servir. Lo que ya tenía sigue en ese aparato hasta que se borre.

### Outbox: después, no ahora

Un registro local de operaciones pendientes será necesario con una API propia. Hoy CloudKit lleva su propia cola; tener dos podría aplicar un cambio dos veces. `versionRegistro`, `revision` e `id` ya dejan lista la base para agregarlo.

## Pasar los datos sin perder nada

Requisito: la importación se escribe y se prueba meses antes, con datos sintéticos.

1. Respaldo completo de cada equipo, restaurado y comprobado en otro.
2. Elegir la fuente principal.
3. Confirmar que no haya pendientes por subir ni avisos de «Revisa una nota».
4. Exportar con el formato 2.
5. Validar identificadores, relaciones, `conteos` y `control`.
6. Importar en una base de **pruebas**.
7. Cantidad por entidad e igualdad de los UUID.
8. Ventas por mes. 9. Compras por mes.
10. Deuda de **cada** contacto.
11. Abonos por contacto y forma de pago.
12. Existencia de cuartos y kilos por producto.
13. Caja de cada día, con su fondo.
14. Utilidad de cada mes.
15. Cierre de cada día.
16. Fotos: cantidad y huella.
17. Huérfanos: `PRAGMA foreign_key_check` y abonos sin contacto.
18. Importar otra vez: cero cambios.
19. Piloto de 2 a 4 semanas con un equipo, comparando a diario.
20. Cambio definitivo.
21. Reversa disponible por 60 días.

Una sola diferencia de identidad, relación, estado o importe detiene el proceso. Que coincida el total de registros no basta.

### El día del cambio

1. De noche, con todos los equipos conectados y al día.
2. Versión de la app que pone CloudKit en solo lectura: avisa y no deja capturar unos minutos.
3. Última exportación, importación y comparación.
4. Se enciende la API. Cada equipo confirma que su último registro llegó.
5. Un equipo que llegó tarde no escribe directo: sus pendientes se restauran por el mismo camino, que no duplica.

### Reversa

El servidor puede exportar en formato 2. Para regresar: detener captura, exportar, restaurar en un equipo limpio con la versión anterior y comparar igual que arriba. CloudKit no se borra durante esos 60 días.

## Privacidad: qué cambiaría

Hoy no se usa Cloudflare y la política no debe mencionarlo. Al migrar, el desarrollador sí tendría acceso técnico a los datos:

- [ ] Política: qué se guarda, dónde, por cuánto tiempo, quién accede, y Cloudflare como proveedor.
- [ ] App Store: declarar datos recopilados (contacto, información financiera, identificadores).
- [ ] `PrivacyInfo.xcprivacy`: datos recopilados.
- [ ] Consentimiento antes de subir datos.
- [ ] Eliminar cuenta y datos desde la app.
- [ ] Aviso de privacidad del negocio para sus clientes. Consultarlo con un abogado.

## Preparación actual

Listo: identidad permanente, versiones, revisiones, formato con importes exactos, validación por sumas, restauración repetible, reglas separadas de las pantallas. Falta, y conviene dejarlo para entonces: outbox, API, sesión de usuario, comparador de importación.
