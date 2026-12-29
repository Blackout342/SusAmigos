//
//  Respaldo.swift
//  Exportar / restaurar TODOS los datos a un archivo .json.
//  iCloud sincroniza, pero no es respaldo: si algo se daña, se daña en todos los equipos.
//  Este archivo se restaura en cualquier equipo.
//

import CryptoKit
import Foundation
import CoreData
import SwiftUI
import UniformTypeIdentifiers

enum Respaldo {
    /// Orden importa: primero lo que otros referencian.
    static let entidades = ["Empresa", "Usuario", "Contacto", "Venta", "Compra", "Linea", "Abono", "Gasto", "Bitacora", "FondoCaja", "Equipo"]
    /// No salen en el archivo: el PIN se podría adivinar, y `copia` es propia de cada equipo.
    static let privados: Set<String> = ["pinHash", "pinSal", "copia"]

    /// Versión del modelo de datos con la que se escribió.
    static let esquema = 9
    private static let formato = "sus-amigos-respaldo"

    // MARK: Exportar

    /// `desde`: solo lo creado o modificado después de esa fecha (respaldo de pendientes sin subir).
    /// `soloDe`: un solo negocio, si en la base hay más de uno.
    /// Con código, el archivo sale cifrado. Sin él, se puede leer.
    static func exportar(ctx: NSManagedObjectContext, desde: Date? = nil, soloDe: Empresa? = nil,
                         codigo: String? = CofreRespaldo.codigo) throws -> Data {
        let datos = try JSONSerialization.data(withJSONObject: contenido(ctx: ctx, desde: desde, soloDe: soloDe), options: [.sortedKeys])
        return try envolver(datos, codigo: codigo)
    }

    /// Sobre versión 2. La huella (o el cifrado) descubre un archivo cortado o cambiado antes de leerlo.
    static func envolver(_ datos: Data, codigo: String?) throws -> Data {
        var sobre: [String: Any] = ["formato": formato, "version": 2, "fecha": Date().timeIntervalSince1970]
        if let codigo {
            let sal = CofreRespaldo.nuevaSal()
            sobre["cifrado"] = "AES-256-GCM"
            sobre["sal"] = sal.base64EncodedString()
            sobre["contenido"] = try CofreRespaldo.cerrar(datos, codigo: codigo, sal: sal).base64EncodedString()
        } else {
            sobre["cifrado"] = "no"
            sobre["sha256"] = huella(datos)
            sobre["contenido"] = datos.base64EncodedString()
        }
        return try JSONSerialization.data(withJSONObject: sobre, options: [.sortedKeys])
    }

    private static func huella(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// El negocio completo en diccionarios. Es lo que documenta docs/FORMATO_DATOS.md.
    static func contenido(ctx: NSManagedObjectContext, desde: Date? = nil, soloDe: Empresa? = nil) throws -> [String: Any] {
        let p = PersistenceController.shared
        let empresa = soloDe ?? p.empresa(en: ctx, crear: false)
        var raiz: [String: Any] = ["version": 2, "esquema": esquema, "app": Diagnostico.version,
                                   "fecha": Date().timeIntervalSince1970,
                                   "negocio": empresa?.nombre ?? PersistenceController.nombreNegocio,
                                   "demo": p.enDemo && ctx === p.contextoActivo, "parcial": desde != nil]
        if let id = empresa?.id { raiz["negocioID"] = id.uuidString }
        var notasIncluidas = Set<NSManagedObjectID>()
        var conteos: [String: Int] = [:]
        for nombre in entidades {
            let r = NSFetchRequest<NSManagedObject>(entityName: nombre)
            var filtros: [NSPredicate] = []
            if let desde {
                let d = desde as NSDate
                switch nombre {
                case "Venta", "Compra", "Abono", "Gasto": filtros.append(NSPredicate(format: "creadoEn > %@ OR modificadoEn > %@", d, d))
                case "Bitacora": filtros.append(NSPredicate(format: "fecha > %@", d))
                default: break
                }
            }
            if let soloDe {
                switch nombre {
                case "Empresa": filtros.append(NSPredicate(format: "SELF == %@", soloDe))
                case "Linea": filtros.append(NSPredicate(format: "venta.empresa == %@ OR compra.empresa == %@", soloDe, soloDe))
                default: filtros.append(NSPredicate(format: "empresa == %@", soloDe))
                }
            }
            if !filtros.isEmpty { r.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: filtros) }
            var objetos = try ctx.fetch(r)
            if desde != nil {
                if nombre == "Venta" || nombre == "Compra" { objetos.forEach { notasIncluidas.insert($0.objectID) } }
                if nombre == "Linea" {
                    objetos = objetos.filter { l in
                        let padre = (l.value(forKey: "venta") ?? l.value(forKey: "compra")) as? NSManagedObject
                        return padre.map { notasIncluidas.contains($0.objectID) } ?? false
                    }
                }
            }
            conteos[nombre] = objetos.count
            raiz[nombre] = objetos.map { serializar($0) }
        }
        raiz["conteos"] = conteos
        raiz["control"] = control(raiz)
        return raiz
    }

    /// Sumas de dinero de lo que no está cancelado. Sirven para comprobar que nada se perdió en el camino.
    static func control(_ raiz: [String: Any]) -> [String: String] {
        func suma(_ entidad: String, _ campo: String, _ filtro: ([String: Any]) -> Bool = { _ in true }) -> String {
            var t: Decimal = 0
            for d in raiz[entidad] as? [[String: Any]] ?? [] where d["estado"] as? String != Estado.cancelada && filtro(d) {
                t += Decimal(string: d[campo] as? String ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0
            }
            return NSDecimalNumber(decimal: t).stringValue
        }
        return ["ventas": suma("Venta", "total"), "compras": suma("Compra", "total"), "gastos": suma("Gasto", "monto"),
                "cobros": suma("Abono", "monto") { $0["direccion"] as? String != "pago" },
                "pagos": suma("Abono", "monto") { $0["direccion"] as? String == "pago" }]
    }

    /// Exporta cada atributo que tenga valor, incluidos los de dispositivo
    /// (creadoEnDispositivo, modificadoEnDispositivo, dispositivo).
    /// Un JSON viejo no trae esas llaves: al importar se quedan vacías y en pantalla se ve "—".
    private static func serializar(_ o: NSManagedObject) -> [String: Any] {
        var d: [String: Any] = [:]
        for (nombre, attr) in o.entity.attributesByName {
            guard !privados.contains(nombre), let v = o.value(forKey: nombre) else { continue }
            switch attr.attributeType {
            case .dateAttributeType: d[nombre] = (v as? Date)?.timeIntervalSince1970
            case .decimalAttributeType: d[nombre] = (v as? NSDecimalNumber)?.stringValue
            case .UUIDAttributeType: d[nombre] = (v as? UUID)?.uuidString
            case .binaryDataAttributeType: d[nombre] = (v as? Data)?.base64EncodedString()
            default: d[nombre] = v
            }
        }
        for (nombre, rel) in o.entity.relationshipsByName where !rel.isToMany && nombre != "empresa" {
            if let destino = o.value(forKey: nombre) as? NSManagedObject,
               let id = destino.value(forKey: "id") as? UUID {
                d["→" + nombre] = id.uuidString
            }
        }
        return d
    }

    // MARK: Leer

    /// Abre el sobre y revisa que esté completo antes de tocar la base. También acepta los archivos versión 1.
    static func leer(_ data: Data, codigo: String? = CofreRespaldo.codigo) throws -> [String: Any] {
        guard let sobre = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw ErrorRespaldo.noEs }
        var raiz = sobre
        if sobre["formato"] as? String == formato {
            guard (sobre["version"] as? NSNumber)?.intValue == 2 else { throw ErrorRespaldo.masNuevo }
            guard let caja = (sobre["contenido"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw ErrorRespaldo.danado }
            let datos: Data
            if sobre["cifrado"] as? String == "no" {
                guard sobre["sha256"] as? String == huella(caja) else { throw ErrorRespaldo.danado }
                datos = caja
            } else {
                guard let sal = (sobre["sal"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw ErrorRespaldo.danado }
                guard let codigo else { throw ErrorRespaldo.necesitaCodigo }
                datos = try CofreRespaldo.abrir(caja, codigo: codigo, sal: sal)
            }
            guard let dentro = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] else { throw ErrorRespaldo.danado }
            raiz = dentro
        }
        guard let version = (raiz["version"] as? NSNumber)?.intValue else { throw ErrorRespaldo.noEs }
        // Un dato que esta versión no conoce se perdería sin avisar.
        let conocidas = entidades + ["version", "esquema", "app", "fecha", "negocio", "negocioID", "demo", "parcial", "conteos", "control"]
        guard version <= 2, (raiz["esquema"] as? NSNumber)?.intValue ?? 0 <= esquema,
              Set(raiz.keys).subtracting(conocidas).isEmpty else { throw ErrorRespaldo.masNuevo }
        if let conteos = raiz["conteos"] as? [String: Int] {
            for (nombre, n) in conteos where (raiz[nombre] as? [Any])?.count ?? 0 != n { throw ErrorRespaldo.incompleto(nombre) }
        }
        if let esperado = raiz["control"] as? [String: String], esperado != control(raiz) { throw ErrorRespaldo.incompleto("importes") }
        return raiz
    }

    // MARK: Restaurar (agrega lo que no exista; nunca borra)

    struct Resultado { var nuevos = 0; var existentes = 0 }

    /// Lo que trae un archivo, para enseñarlo antes de restaurar.
    struct Contenido {
        var fecha: Date?
        var negocio: String
        var version: Int
        var protegido = false
        var nuevos = 0
        var existentes = 0
        /// Ya están aquí pero con otros datos. Se conserva lo de este equipo.
        var distintos = 0
        var ventas = "0"
    }

    /// No cambia nada. Falla si el archivo no se puede restaurar aquí.
    static func revisar(_ data: Data, codigo: String? = CofreRespaldo.codigo, ctx: NSManagedObjectContext) throws -> Contenido {
        let raiz = try leer(data, codigo: codigo)
        try comprobarOrigen(raiz, ctx: ctx)
        var c = Contenido(fecha: (raiz["fecha"] as? Double).map { Date(timeIntervalSince1970: $0) },
                          negocio: raiz["negocio"] as? String ?? "", version: (raiz["version"] as? NSNumber)?.intValue ?? 1,
                          ventas: control(raiz)["ventas"] ?? "0")
        for nombre in entidades where nombre != "Empresa" {
            var aqui: [String: NSManagedObject] = [:]
            for o in try ctx.fetch(NSFetchRequest<NSManagedObject>(entityName: nombre)) {
                if let id = o.value(forKey: "id") as? UUID { aqui[id.uuidString] = o }
            }
            for d in raiz[nombre] as? [[String: Any]] ?? [] {
                guard let id = d["id"] as? String else { continue }
                guard let o = aqui[id] else { c.nuevos += 1; continue }
                c.existentes += 1
                let mio = serializar(o)
                if ["total", "monto", "estado", "importe", "nombre"].contains(where: { mio[$0] as? String != d[$0] as? String }) { c.distintos += 1 }
            }
        }
        return c
    }

    private static func hayMovimientos(_ ctx: NSManagedObjectContext) -> Bool {
        ["Contacto", "Venta", "Compra", "Abono", "Gasto"].contains {
            ((try? ctx.count(for: NSFetchRequest<NSManagedObject>(entityName: $0))) ?? 0) > 0
        }
    }

    private static func idNegocio(_ raiz: [String: Any]) -> String? {
        raiz["negocioID"] as? String ?? (raiz["Empresa"] as? [[String: Any]])?.first?["id"] as? String
    }

    /// Un respaldo solo entra en su mismo negocio, o en un equipo todavía vacío.
    private static func comprobarOrigen(_ raiz: [String: Any], ctx: NSManagedObjectContext) throws {
        if raiz["demo"] as? Bool == true, !PersistenceController.shared.enDemo { throw ErrorRespaldo.demostracion }
        guard let suyo = idNegocio(raiz), let mio = try ctx.fetch(Empresa.fetchRequest()).first?.id?.uuidString,
              suyo != mio, hayMovimientos(ctx) else { return }
        throw ErrorRespaldo.otroNegocio(raiz["negocio"] as? String ?? "")
    }

    /// Copia local antes de restaurar. Si no se puede escribir, no se restaura.
    @discardableResult
    static func copiaPrevia(_ motivo: String = "Antes de restaurar", ctx: NSManagedObjectContext, soloDe: Empresa? = nil) throws -> URL? {
        let data = try exportar(ctx: ctx, soloDe: soloDe)
        guard try validar(data) > 0 else { return nil }   // base vacía: no hay nada que cuidar
        guard let carpeta else { throw ErrorRespaldo.sinCarpeta }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: .now)
        let hora = String(format: "%02d%02d%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        let destino = carpeta.appendingPathComponent("\(motivo) \(Date.now.claveDia) \(hora).json")
        try escribir(data, en: destino)
        limpiar(carpeta, prefijo: "\(motivo) ", conservar: 5)
        return destino
    }

    /// Todo o nada: si algo falla a la mitad, la base queda como estaba.
    static func restaurar(_ data: Data, codigo: String? = CofreRespaldo.codigo, ctx: NSManagedObjectContext) throws -> Resultado {
        let raiz = try leer(data, codigo: codigo)
        try comprobarOrigen(raiz, ctx: ctx)
        do {
            return try agregar(raiz, ctx: ctx)
        } catch {
            ctx.rollback()
            throw error
        }
    }

    private static func agregar(_ raiz: [String: Any], ctx: NSManagedObjectContext) throws -> Resultado {
        let estabaVacia = !hayMovimientos(ctx)
        let parcial = raiz["parcial"] as? Bool ?? false
        var resultado = Resultado()
        var porID: [String: NSManagedObject] = [:]
        var pendientes: [(NSManagedObject, [String: Any])] = []

        // Lo que ya existe (para no duplicar)
        for nombre in entidades {
            for o in try ctx.fetch(NSFetchRequest<NSManagedObject>(entityName: nombre)) {
                if let id = o.value(forKey: "id") as? UUID { porID[id.uuidString] = o }
            }
        }

        for nombre in entidades {
            guard let lista = raiz[nombre] as? [[String: Any]],
                  let entidad = NSEntityDescription.entity(forEntityName: nombre, in: ctx) else { continue }
            // Un solo negocio por dispositivo: si ya hay uno, no se inserta otro.
            if nombre == "Empresa", let aqui = try ctx.fetch(Empresa.fetchRequest()).first {
                if let d = lista.first {
                    // Equipo vacío: toma la identidad del negocio respaldado.
                    if estabaVacia, let id = (d["id"] as? String).flatMap({ UUID(uuidString: $0) }), id != aqui.id {
                        aqui.id = id
                        if let n = d["nombre"] as? String { aqui.nombre = n }
                        if let t = d["creadoEn"] as? Double { aqui.creadoEn = Date(timeIntervalSince1970: t) }
                    }
                    for campo in ["responsableNombre", "domicilio", "correoContacto", "telefonoTicket", "direccionTicket", "mensajeTicket"]
                    where aqui.value(forKey: campo) == nil {
                        if let v = d[campo] as? String { aqui.setValue(v, forKey: campo) }
                    }
                }
                resultado.existentes += lista.count
                continue
            }
            for d in lista {
                guard let id = d["id"] as? String else { throw ErrorRespaldo.incompleto("\(nombre) sin identificador") }
                if porID[id] != nil { resultado.existentes += 1; continue }
                let o = NSManagedObject(entity: entidad, insertInto: ctx)
                PersistenceController.shared.asignar(o)
                for (campo, attr) in entidad.attributesByName {
                    guard !privados.contains(campo), let v = d[campo], !(v is NSNull) else { continue }
                    switch attr.attributeType {
                    case .dateAttributeType:
                        if let t = v as? Double { o.setValue(Date(timeIntervalSince1970: t), forKey: campo) }
                    case .decimalAttributeType:
                        let n = NSDecimalNumber(string: v as? String, locale: Locale(identifier: "en_US_POSIX"))
                        guard n != .notANumber else { throw ErrorRespaldo.danado }
                        o.setValue(n, forKey: campo)
                    case .UUIDAttributeType:
                        guard let u = (v as? String).flatMap({ UUID(uuidString: $0) }) else { throw ErrorRespaldo.danado }
                        o.setValue(u, forKey: campo)
                    case .binaryDataAttributeType:
                        if let s = v as? String { o.setValue(Data(base64Encoded: s), forKey: campo) }
                    case .integer16AttributeType, .integer32AttributeType, .integer64AttributeType:
                        if let n = v as? NSNumber { o.setValue(n, forKey: campo) }
                    case .booleanAttributeType:
                        if let n = v as? NSNumber { o.setValue(n.boolValue, forKey: campo) }
                    default:
                        o.setValue(v, forKey: campo)
                    }
                }
                porID[id] = o
                pendientes.append((o, d))
                resultado.nuevos += 1
            }
        }
        // Relaciones
        for (o, d) in pendientes {
            for (nombre, rel) in o.entity.relationshipsByName where !rel.isToMany && nombre != "empresa" {
                guard let id = d["→" + nombre] as? String else { continue }
                if let destino = porID[id] {
                    o.setValue(destino, forKey: nombre)
                } else if !parcial {
                    throw ErrorRespaldo.incompleto("falta \(nombre) de \(o.entity.name ?? "")")
                }
            }
        }
        // En un equipo vacío, lo escrito debe sumar exactamente lo que decía el archivo.
        if estabaVacia, !parcial {
            let quedo = try control(contenido(ctx: ctx)), decia = control(raiz)
            if let mal = decia.first(where: { quedo[$0.key] != $0.value }) { throw ErrorRespaldo.noCuadra(mal.key) }
        }
        // Lo que se canceló, sigue cancelado aunque una de las dos partes lo traiga activo.
        Integridad.reaplicarCancelaciones(ctx: ctx)
        try Guardado.guardar(ctx)
        return resultado
    }

    /// Ventas, compras y gastos en CSV para abrirlos en una hoja de cálculo.
    static func exportarCSV(ctx: NSManagedObjectContext) throws -> Data {
        var filas = ["tipo,fecha,folio,contacto,kilos,total,estado"]
        func fecha(_ d: Date?) -> String {
            d?.claveDia ?? ""
        }
        func celda(_ s: String) -> String {
            s.contains { ",\"\n\r".contains($0) || $0.isNewline } ? "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" : s
        }
        for v in try ctx.fetch(Venta.fetchRequest()) {
            filas.append(["venta", fecha(v.fecha), v.folioTexto, celda(v.cliente?.nombre ?? ""),
                          "\(v.lineasArray.kilosTotal)", "\(v.total.valor)", v.estado ?? ""].joined(separator: ","))
        }
        for c in try ctx.fetch(Compra.fetchRequest()) {
            filas.append(["compra", fecha(c.fecha), c.folioTexto, celda(c.proveedor?.nombre ?? ""),
                          "\(c.lineasArray.kilosTotal)", "\(c.total.valor)", c.estado ?? ""].joined(separator: ","))
        }
        for g in try ctx.fetch(Gasto.fetchRequest()) {
            filas.append(["gasto", fecha(g.fecha), "", celda(g.concepto ?? ""), "",
                          "\(g.monto.valor)", g.estado ?? ""].joined(separator: ","))
        }
        return Data(filas.joined(separator: "\n").utf8)
    }

    // MARK: Archivos

    static var carpeta: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("Respaldos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func nombreArchivo(_ fecha: Date = .now) -> String {
        "Respaldo \(fecha.claveDia).json"
    }

    /// Revisa que el archivo se pueda leer y regresa cuántos registros trae.
    static func validar(_ data: Data) throws -> Int {
        let raiz = try leer(data)
        // Empresa, Usuario y Equipo existen aunque no haya negocio capturado.
        return entidades.filter { !["Empresa", "Usuario", "Equipo"].contains($0) }
            .reduce(0) { $0 + ((raiz[$1] as? [Any])?.count ?? 0) }
    }

    /// La persona decidió empezar otro negocio: las copias del anterior se guardan con otro nombre y dejan de compararse.
    static func apartarAnteriores() {
        guard let carpeta else { return }
        for u in (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        where u.lastPathComponent.hasPrefix("Respaldo ") {
            try? FileManager.default.moveItem(at: u, to: carpeta.appendingPathComponent("Anterior " + u.lastPathComponent))
        }
        UserDefaults.standard.removeObject(forKey: RespaldoAutomatico.claveConteo)
    }

    /// PDF, CSV y respaldos preparados para compartir en sesiones pasadas.
    static func limpiarTemporales() {
        let tmp = FileManager.default.temporaryDirectory
        for u in (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
        where ["pdf", "csv", "json"].contains(u.pathExtension) { try? FileManager.default.removeItem(at: u) }
    }

    /// Escribe, vuelve a leer y compara. La copia anterior solo se reemplaza si la nueva quedó completa.
    static func escribir(_ data: Data, en destino: URL) throws {
        try data.write(to: destino, options: .atomic)
        guard try Data(contentsOf: destino) == data else {
            throw NSError(domain: "Respaldo", code: 4, userInfo: [NSLocalizedDescriptionKey: "El respaldo no se escribió completo."])
        }
    }

    /// Deja los más nuevos que empiecen con `prefijo`. No toca ningún otro archivo de la carpeta.
    static func limpiar(_ carpeta: URL, prefijo: String, conservar: Int) {
        let archivos = ((try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix(prefijo) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for viejo in archivos.dropFirst(conservar) { try? FileManager.default.removeItem(at: viejo) }
    }

    /// El respaldo automático más reciente de este equipo.
    static var ultimo: URL? {
        guard let carpeta else { return nil }
        return ((try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Respaldo ") }
            .max { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Documento para el diálogo "Guardar respaldo como…".
nonisolated struct ArchivoRespaldo: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
