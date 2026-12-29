//
//  Versionado.swift
//  Pone sello a cada registro antes de escribirlo: identidad, copia física y número de versión.
//  Está en un solo lugar para que ninguna pantalla tenga que acordarse.
//

import CoreData
import Foundation

enum Versionado {
    static func sellar(_ ctx: NSManagedObjectContext) {
        for o in ctx.insertedObjects {
            let campos = o.entity.attributesByName
            if campos["id"] != nil, o.value(forKey: "id") == nil { o.setValue(UUID(), forKey: "id") }
            if campos["copia"] != nil, o.value(forKey: "copia") == nil { o.setValue(UUID(), forKey: "copia") }
            if campos["versionRegistro"] != nil, (o.value(forKey: "versionRegistro") as? Int64 ?? 0) == 0 { o.setValue(Int64(1), forKey: "versionRegistro") }
        }
        for o in ctx.updatedObjects where o.entity.attributesByName["versionRegistro"] != nil {
            // Que a un contacto le llegue una venta más no es un cambio del contacto.
            let propios = o.changedValues().keys.filter {
                $0 != "versionRegistro" && $0 != "copia" && o.entity.relationshipsByName[$0]?.isToMany != true
            }
            guard !propios.isEmpty else { continue }
            o.setValue((o.value(forKey: "versionRegistro") as? Int64 ?? 0) + 1, forKey: "versionRegistro")
            if ["Empresa", "Usuario", "Contacto"].contains(o.entity.name ?? "") { o.setValue(Date.now, forKey: "modificadoEn") }
        }
    }
}

/// Qué renglones valen en una nota. Cada guardado escribe renglones nuevos con la misma `revision` que la nota.
/// Si dos equipos editan sin internet, quedan los renglones de ambos, pero solo cuentan los de la revisión que ganó.
enum Renglones {
    static func vigentes(_ todos: Set<Linea>, revision: UUID?, total: Decimal) -> [Linea] {
        let actuales = todos.filter { $0.revision == revision }
        if !actuales.isEmpty || todos.isEmpty { return Array(actuales) }
        // La nota y sus renglones llegaron por separado: se usan los que suman el total.
        let grupos = Dictionary(grouping: todos) { $0.revision }
        return grupos.values.first { $0.reduce(Decimal(0)) { $0 + $1.importe.valor } == total } ?? Array(todos)
    }
}

extension Linea {
    /// Falso si es de una edición que perdió contra la de otro equipo.
    var vigente: Bool {
        if let v = venta { return revision == v.revision || v.lineasArray.contains(self) }
        if let c = compra { return revision == c.revision || c.lineasArray.contains(self) }
        return true
    }
}
