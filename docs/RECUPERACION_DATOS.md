# Recuperar el negocio

## Lo que hay que tener listo hoy

- [ ] Ajustes → Respaldo → carpeta de iCloud Drive o USB elegida.
- [ ] Respaldos protegidos y **código de recuperación anotado en papel**, fuera del equipo. Una copia con otra persona de confianza.
- [ ] Una restauración de prueba hecha en otro equipo.

El código también queda en el Llavero. Si se usa el Llavero de iCloud, puede llegar solo a un equipo nuevo con la misma cuenta. No dependas de eso: el papel es lo seguro.

## Se perdió o se rompió el equipo

1. Instala la app en el equipo nuevo.
2. En la primera pantalla: «Ya tengo un respaldo: restaurarlo aquí».
3. Elige el archivo más reciente de la carpeta.
4. Si lo pide, escribe el código.
5. Compara la fecha y las ventas que muestra. Confirma.
6. Cada persona toca su nombre y crea su PIN. El equipo necesita tener código o contraseña.
7. Compara Deudas y Caja con el último cierre impreso.

Con iCloud encendido, entra primero con la cuenta del dueño y espera: el negocio llega solo. Restaura únicamente si no llega.

Se pierde lo capturado después de la última copia.

## El respaldo está dañado

La app lo dice y no cambia nada. Usa el del día anterior: fuera del equipo hay 30 días, y dentro, 15.

## Se perdió el código

Los archivos cifrados no se pueden abrir. Si la app todavía abre en algún equipo: Ajustes → Respaldo → «Ver el código». Si no, sirve un respaldo de antes de protegerlos.

## Aparece «El negocio no está en este equipo»

La base abrió vacía donde había datos. Si se cerró la sesión de iCloud, vuelve a entrar con la misma cuenta. Si no, restaura la última copia desde esa pantalla. No toques «Crear» salvo que quieras empezar de cero.

## Se cerró sesión con ventas sin subir

En Archivos → En mi iPhone → Sus Amigos → Respaldos está `pendientes-sin-subir.json`. Entra otra vez a iCloud, espera a que llegue el negocio y restaura ese archivo.

## Una actualización falló

1. No borres la app: se perdería la base.
2. Comparte el último respaldo desde la pantalla «No se pudo abrir el negocio».
3. La base de antes de la conversión está en la carpeta interna `AntesDeActualizar`. Se saca con Xcode → Devices → Download Container.
4. Instala la versión anterior desde Git, o la corregida, y restaura.

## Algo se editó mal

Restaurar **no** deshace cambios. Busca la nota en Bitácora: dice el antes y el después. Corrígela o cancélala y captura otra.
