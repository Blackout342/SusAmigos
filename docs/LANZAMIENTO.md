# Lanzamiento de Sus Amigos

## 1. Antes de pagar la licencia

- [ ] Subir los cambios a Git.
- [ ] Pruebas automáticas sin fallas en iPhone y Mac.
- [ ] `PRUEBAS_REGRESION.md`, parte a mano.
- [ ] Archive en Release para iPhone y Mac.
- [ ] Proteger los respaldos, anotar el código y restaurar en otro equipo.
- [ ] Decidir: ¿un equipo o varios? Con uno, iCloud no hace falta para lanzar y se ocultan sus opciones.
- [ ] Decidir la cuenta de Apple que publica.
- [ ] Confirmar las reglas de costo e inventario (`ARQUITECTURA_DATOS.md`).

## 2. Con la licencia

- [ ] `ACTIVACION_ICLOUD.md` completo, si serán varios equipos.
- [ ] TestFlight con la familia, una o dos semanas.

## 3. App Store Connect

- [ ] Página pública con `privacidad.md` y página de soporte con el contacto.
- [ ] Privacidad de la app, clasificación por edad, categoría Negocios.
- [ ] Capturas hechas con la demostración, sin clientes reales.
- [ ] Subir el número de compilación en cada envío.
- [ ] Cifrado: la app usa solo el de Apple (CryptoKit). El proyecto declara `ITSAppUsesNonExemptEncryption = NO`; confirmarlo al contestar el cuestionario.

**Notas para el revisor:** «App para el negocio familiar Obrador Sus Amigos. Es para distribución no listada. Para probarla: botón *Modo demostración*, en la primera pantalla. No necesita cuenta ni código. Los perfiles son locales; no se crean cuentas en ningún servidor.»

- [ ] Publicación manual.
- [ ] Enviar a revisión y después pedir la distribución no listada: https://developer.apple.com/contact/request/unlisted-app/
- [ ] Renovación automática de la licencia.

## 4. Apagar el sistema viejo

- [ ] De 2 a 4 semanas en paralelo.
- [ ] 10 días hábiles seguidos con caja y saldos iguales.
- [ ] Una restauración completa probada.

## 5. Después

- Cada actualización: `PRUEBAS_REGRESION.md` y respaldo antes.
- No editar un modelo de datos ya publicado.
