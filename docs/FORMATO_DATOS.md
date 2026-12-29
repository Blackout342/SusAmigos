# Formato de respaldo, versión 2

Archivo JSON en UTF-8. Contiene el negocio completo y no depende de Core Data.

## Sobre

| Campo | Valor |
| --- | --- |
| `formato` | `sus-amigos-respaldo` |
| `version` | `2` |
| `fecha` | Segundos Unix UTC, con decimales |
| `cifrado` | `no` o `AES-256-GCM` |
| `sha256` | Huella del contenido, en hexadecimal. Solo sin cifrar |
| `sal` | 16 bytes en base64. Solo cifrado |
| `contenido` | El negocio, en base64 |

Cifrado: clave de 32 bytes con HKDF-SHA256 a partir del código de recuperación en mayúsculas y sin guiones, la `sal` y `info` = `sus-amigos-respaldo|2`. Ese mismo texto son los datos autenticados. `contenido` es nonce (12 bytes), datos y etiqueta (16 bytes), en ese orden.

## Contenido

| Campo | Valor |
| --- | --- |
| `version` | `2` |
| `esquema` | Modelo de datos: `9` |
| `app` | Versión de la app |
| `negocioID`, `negocio` | UUID y nombre |
| `demo` | `true` si son datos de demostración |
| `parcial` | `true` si solo trae lo pendiente de subir |
| `conteos` | Registros por entidad |
| `control` | Sumas no canceladas: `ventas`, `compras`, `cobros`, `pagos`, `gastos` |
| `Empresa`, `Usuario`, `Contacto`, `Venta`, `Compra`, `Linea`, `Abono`, `Gasto`, `Bitacora`, `FondoCaja`, `Equipo` | Lista de registros |

## Cómo se escribe cada valor

| Tipo | En el JSON | Ejemplo |
| --- | --- | --- |
| UUID | Texto | `"6F9619FF-8B86-4D01-B42D-00CF4FC964FF"` |
| Dinero y kilos | Texto decimal con punto | `"1234.5"` |
| Fecha | Segundos Unix UTC | `1798574400.25` |
| Día de caja | Texto local | `"2026-12-29"` |
| Folio | Entero. A-15 = `1000015` | |
| Foto | base64 | |
| Relación | `→` y el nombre, con el UUID | `"→cliente": "6F96…"` |

El dinero nunca se escribe como número: así no pierde centavos al pasar por JSON. Un campo vacío no aparece.

La cancelación está en `estado`; el historial, en `Bitacora`. El inventario se calcula de `Linea`. La única información adjunta son las fotos.

**No se exporta:** `pinHash`, `pinSal` ni `copia`. Son de cada equipo.

## Al restaurar

1. Huella o cifrado. 2. Versión y campos conocidos. 3. Conteos y sumas. 4. Mismo negocio, o equipo vacío. 5. No es demostración. 6. Copia de lo que hay. 7. Se agrega en memoria. 8. Relaciones completas. 9. En un equipo vacío, las sumas deben coincidir. 10. Se escribe todo junto, o nada.

Repetir la restauración no agrega nada.

## Versión 1

Sin sobre: el contenido directo, con `version` = 1 y sin `conteos` ni `control`. Se sigue leyendo; sus PIN se ignoran.

## Leerlo fuera de la app (sin cifrar)

```python
import base64, hashlib, json
s = json.load(open("Respaldo.json"))
d = base64.b64decode(s["contenido"])
assert hashlib.sha256(d).hexdigest() == s["sha256"]
negocio = json.loads(d)
```
