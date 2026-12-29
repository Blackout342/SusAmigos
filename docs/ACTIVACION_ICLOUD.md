# Activar iCloud por primera vez

No ejecutar hasta tener la licencia y los respaldos probados. El código ya está; `usarICloud` sigue en `false`.

## Decidir antes

- **Equipo principal:** el único que sube datos. Con la cuenta de iCloud del dueño del negocio.
- Los datos actuales de la Mac son ficticios: la Mac **no** es el principal.

## 1. Apple Developer y Xcode

- [ ] Signing & Capabilities → equipo de pago.
- [ ] iCloud → CloudKit → contenedor `iCloud.com.Jose.SusAmigosApp`.
- [ ] Push Notifications. En iOS, Background Modes → Remote notifications ya está.
- [ ] Revisar que el archivo `.entitlements` quede en Git.
- [ ] `Persistence.swift`: `usarICloud = true`.

## 2. Development, con datos de prueba

- [ ] Ajustes → «Subir esquema a CloudKit» (solo Debug).
- [ ] Invitar a una segunda cuenta y aceptar: crea el tipo que usa compartir.
- [ ] Pasar todas las pruebas de abajo.

## 3. Production

- [ ] CloudKit Console → Deploy Schema Changes. Después solo se puede agregar.
- [ ] TestFlight usa Production: repetir la invitación ahí.

## 4. Datos reales

1. Respaldo en archivo de **cada** equipo. Restaurar uno de prueba.
2. Equipos secundarios y la Mac: con su respaldo guardado, borrar la app. La base ficticia se va con ella.
3. Principal: abrir la versión nueva → Ajustes → iCloud y compartir → «Usar este equipo como principal». Guarda una copia y empieza a subir.
4. Esperar «Todo guardado en iCloud».
5. Uno por uno, instalar en los demás. Con la misma cuenta: esperar, **no** tocar «Crear». Con otra cuenta: aceptar la invitación.
6. Comparar en cada equipo: ventas, compras, deudas, existencia y caja.

Si aparece «Hay 2 negocios distintos», no captures: elige el real. El otro se guarda en un respaldo y se quita.

## Pruebas con dos equipos y dos cuentas

- [ ] Ambos sin internet, 3 ventas cada uno, volver la red: 6 ventas, sin folios repetidos.
- [ ] Editar la misma nota en los dos sin internet: no se duplican kilos, e Inicio avisa.
- [ ] Cancelar en uno y editar en el otro: queda cancelada.
- [ ] Restaurar el mismo respaldo en los dos: cada venta queda una vez.
- [ ] Crear el negocio en ambos sin internet: vacío se une; con datos, pregunta.
- [ ] Quitar el acceso al invitado con la app abierta: «Ya no tienes acceso al negocio».
- [ ] Invitar a alguien sin sesión de iCloud: al entrar y reabrir, lo toma.
- [ ] Vender sin señal, cerrar sesión, volver a entrar y recuperar los pendientes.
- [ ] Entrar con otra cuenta: no aparece el negocio anterior como propio.
- [ ] iCloud lleno: avisa y sigue guardando en el equipo.

## Qué cuidar siempre

- Cerrar sesión o apagar iCloud para la app borra la copia local. Lo que no subió solo queda en el respaldo.
- Los respaldos de Archivos siguen en el equipo aunque cambie la cuenta. Bórralos si lo entregas a otra persona.
