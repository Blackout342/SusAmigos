//
//  Respaldo.swift
//  Exportar / restaurar TODOS los datos a un archivo .json.
//  Es la protección mientras no haya iCloud: si la Mac o el iPhone se pierden,
//  el respaldo se restaura en otro dispositivo.
//

import Foundation
import CoreData
import SwiftUI
import UniformTypeIdentifiers

enum Respaldo {
    /// Orden importa: primero lo que otros referencian.
    static let entidades = ["Empresa", "Usuario", "Contacto", "Venta", "Compra", "Linea", "Abono", "Gasto", "Bitacora"]
    static let version = 1

    // MARK: Exportar

    /// `desde`: solo lo creado o modificado después de esa fecha (respaldo de pendientes sin subir).
    /// Los contactos y usuarios van siempre completos para que las notas se puedan enlazar al restaurar.
    static func exportar(ctx: NSManagedObjectContext, desde: Date? = nil) throws -> Data {
        var raiz: [String: Any] = ["version": version, "fecha": Date().timeIntervalSince1970,
                                   "negocio": PersistenceController.shared.nombreVisible]
        var notasIncluidas = Set<NSManagedObjectID>()
        for nombre in entidades {
            let r = NSFetchRequest<NSManagedObject>(entityName: nombre)
            if let desde {
                let d = desde as NSDate
                switch nombre {
                case "Venta", "Compra", "Abono", "Gasto":
                    r.predicate = NSPredicate(format: "creadoEn > %@ OR modificadoEn > %@", d, d)
                case "Bitacora":
                    r.predicate = NSPredicate(format: "fecha > %@", d)
                default: break
                }
            }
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
            raiz[nombre] = objetos.map { serializar($0) }
        }
        return try JSONSerialization.data(withJSONObject: raiz, options: [.sortedKeys])
    }

    private static func serializar(_ o: NSManagedObject) -> [String: Any] {
        var d: [String: Any] = [:]
        for (nombre, attr) in o.entity.attributesByName {
            guard let v = o.value(forKey: nombre) else { continue }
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

    // MARK: Restaurar (agrega lo que no exista; nunca borra)

    struct Resultado { var nuevos = 0; var existentes = 0 }

    static func restaurar(_ data: Data, ctx: NSManagedObjectContext) throws -> Resultado {
        guard let raiz = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Respaldo", code: 1, userInfo: [NSLocalizedDescriptionKey: "El archivo no es un respaldo válido."])
        }
        let versionArchivo: Int? = {
            if let n = raiz["version"] as? Int { return n }
            if let n = raiz["version"] as? NSNumber { return n.intValue }
            return nil
        }()
        guard versionArchivo == version else {
            throw NSError(domain: "Respaldo", code: 2, userInfo: [NSLocalizedDescriptionKey: "Este respaldo no es la versión \(version)."])
        }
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
            // Una sola Empresa por dispositivo: si ya hay una, no se inserta otra.
            if nombre == "Empresa", ((try? ctx.count(for: Empresa.fetchRequest())) ?? 0) > 0 {
                resultado.existentes += lista.count
                continue
            }
            for d in lista {
                guard let id = d["id"] as? String else { continue }
                if porID[id] != nil { resultado.existentes += 1; continue }
                let o = NSManagedObject(entity: entidad, insertInto: ctx)
                PersistenceController.shared.asignar(o)
                for (campo, attr) in entidad.attributesByName {
                    guard let v = d[campo], !(v is NSNull) else { continue }
                    switch attr.attributeType {
                    case .dateAttributeType:
                        if let t = v as? Double { o.setValue(Date(timeIntervalSince1970: t), forKey: campo) }
                    case .decimalAttributeType:
                        if let s = v as? String { o.setValue(NSDecimalNumber(string: s), forKey: campo) }
                    case .UUIDAttributeType:
                        if let s = v as? String { o.setValue(UUID(uuidString: s), forKey: campo) }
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
                if let id = d["→" + nombre] as? String, let destino = porID[id] {
                    o.setValue(destino, forKey: nombre)
                }
            }
        }
        try ctx.save()
        return resultado
    }

    /// Ventas, compras y gastos en CSV para abrirlos en una hoja de cálculo.
    static func exportarCSV(ctx: NSManagedObjectContext) throws -> Data {
        var filas = ["tipo,fecha,folio,contacto,kilos,total,estado"]
        func fecha(_ d: Date?) -> String {
            d?.formatted(.iso8601.year().month().day()) ?? ""
        }
        func celda(_ s: String) -> String {
            s.contains(",") || s.contains("\"") ? "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" : s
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

    // MARK: Respaldo automático diario (copia local, guarda los últimos 15)

    static var carpeta: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("Respaldos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func nombreArchivo(_ fecha: Date = .now) -> String {
        "Respaldo \(fecha.formatted(.iso8601.year().month().day())).json"
    }

    static func automatico(ctx: NSManagedObjectContext) {
        guard let carpeta else { return }
        let destino = carpeta.appendingPathComponent(nombreArchivo())
        guard !FileManager.default.fileExists(atPath: destino.path),
              let data = try? exportar(ctx: ctx) else { return }
        try? data.write(to: destino, options: .atomic)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "ultimoRespaldo")
        // Limpiar viejos
        if let archivos = try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent }),
           archivos.count > 15 {
            for viejo in archivos.dropFirst(15) { try? FileManager.default.removeItem(at: viejo) }
        }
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
