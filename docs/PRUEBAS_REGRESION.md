# Pruebas antes de publicar una actualización

## Automáticas

Corren solas al abrir en Debug, o en Ajustes → Pruebas. Usan bases en memoria con datos inventados. En la consola debe salir `RESULTADO FINAL` sin fallas.

| Tema | Qué cubre |
| --- | --- |
| Ventas y compras | Efectivo, transferencia, cheque, tarjeta, crédito, pago parcial y de más, centavos |
| Cambios | Editar pago, cambiar cliente, cancelar, no editar una cancelada |
| Cierre | Crédito de $10,000 con cobros viejos de $8,000, pago de otro día, caja por forma |
| Saldos | Cliente y proveedor (10,000 − 4,000 = 6,000), pantallas abiertas |
| Inventario | Compra, venta y edición simultánea |
| Respaldo | Completo, repetido, dañado, incompleto, antiguo, más nuevo, cifrado, de otro negocio, de demostración, sin PIN |
| Varios equipos | Edición encimada, cancelada que revive, registros repetidos, dos negocios, folios |
| Base | Migración desde 5, 6, 7 y 8; falla al guardar |
| Acceso | PIN nuevo, intentos después de cerrar, permisos del admin, último admin, olvido del PIN |
| Velocidad | 5,000 ventas; respaldo y restauración de 8,040 registros |

Quien corrija un error agrega primero la prueba que lo muestra.

## A mano, en iPhone y Mac

- [ ] Instalar **encima** de la versión publicada: siguen los datos, los perfiles y la carpeta.
- [ ] Una venta por forma de pago, una compra, un gasto. Caja contra papel.
- [ ] Cancelar un abono: pregunta antes.
- [ ] Imprimir ticket con pago parcial: la suma cuadra.
- [ ] Deudas abierta y selector de apps: no se ven cifras.
- [ ] Fallar 5 veces el PIN, cerrar y abrir: sigue bloqueado.
- [ ] Con un perfil que no es admin: Respaldo y Datos del negocio dicen «Solo para el admin».
- [ ] Admin, «Olvidé mi PIN»: pide el código de recuperación si los respaldos están protegidos.
- [ ] Proteger, respaldar y restaurar en otro equipo con el código.
- [ ] Dejar la app abierta pasando la medianoche: Inicio y Ventas muestran el día nuevo.
- [ ] Siri: saldo de un cliente y de un proveedor.
- [ ] Reporte de Bitácora de un mes: se desplaza sin trabarse.
- [ ] Archive en Release para iPhone y Mac.
- [ ] Con iCloud: las de `ACTIVACION_ICLOUD.md`.
