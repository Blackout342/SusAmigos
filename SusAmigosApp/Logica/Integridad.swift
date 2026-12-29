//
//  Integridad.swift
//  Revisa la base después de sincronizar o restaurar: cancelaciones, registros repetidos y notas que no suman.
//

import CoreData
import Foundation
import Observation

@Observable
final class Integridad {
    static let shared = Integridad()
    /// Lo que una persona tiene que mirar.
    private(set) var pendientes: [String] = []
    @ObservationIgnored private var programado: Task<Void, Never>?

    /// Espera a que termine de llegar un lote de cambios y revisa una sola vez.
    func programar() {
        programado?.cancel()
        programado = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.revisar()
        }
    }

    func revisar() {
        let p = PersistenceController.shared
        guard p.listo, !p.enDemo else { return }
        let ctx = p.container.viewContext
        Self.unirRepetidos(ctx: ctx)
        Self.reaplicarCancelaciones(ctx: ctx)
        Guardado.intentar(ctx)
        let hace60 = Calendar.current.date(byAdding: .day, value: -60, to: .now) ?? .now
        pendientes = Self.notasPorRevisar(desde: hace60, ctx: ctx)
    }

    // MARK: Cancelaciones

    /// La bitácora solo crece: una cancelación anotada ahí nunca se pierde por un choque entre equipos.
    /// Si una nota aparece activa pero ya se había cancelado, vuelve a quedar cancelada.
    @discardableResult
    static func reaplicarCancelaciones(ctx: NSManagedObjectContext) -> Int {
        let r = Bitacora.fetchRequest()
        let entidades = ["Venta", "Compra", "Abono", "Gasto"]
        r.predicate = NSPredicate(format: "accion == 'canceló' AND entidad IN %@ AND referenciaID != nil", entidades)
        var porEntidad: [String: Set<UUID>] = [:]
        for b in (try? ctx.fetch(r)) ?? [] {
            if let id = b.referenciaID { porEntidad[b.entidad ?? "", default: []].insert(id) }
        }
        var n = 0
        for entidad in entidades {
            guard let ids = porEntidad[entidad], !ids.isEmpty else { continue }
            let pedido = NSFetchRequest<NSManagedObject>(entityName: entidad)
            pedido.predicate = NSPredicate(format: "estado != %@ AND id IN %@", Estado.cancelada, Array(ids))
            for o in (try? ctx.fetch(pedido)) ?? [] {
                o.setValue(Estado.cancelada, forKey: "estado")
                n += 1
            }
        }
        return n
    }

    // MARK: Repetidos

    /// El mismo registro restaurado en dos equipos llega dos veces con el mismo `id`. Se queda uno.
    /// Todos los equipos eligen el mismo (mayor versión y luego menor `copia`), así ninguno borra el que otro conservó.
    @discardableResult
    static func unirRepetidos(ctx: NSManagedObjectContext) -> Int {
        var quitados = 0
        for nombre in Respaldo.entidades where nombre != "Empresa" {
            let r = NSFetchRequest<NSDictionary>(entityName: nombre)
            r.resultType = .dictionaryResultType
            r.propertiesToFetch = ["id"]
            r.predicate = NSPredicate(format: "id != nil")
            var vistos = Set<UUID>(), repetidos = Set<UUID>()
            for d in (try? ctx.fetch(r)) ?? [] {
                guard let id = d["id"] as? UUID else { continue }
                if !vistos.insert(id).inserted { repetidos.insert(id) }
            }
            for id in repetidos {
                let q = NSFetchRequest<NSManagedObject>(entityName: nombre)
                q.predicate = NSPredicate(format: "id == %@", id as CVarArg)
                let lista = ((try? ctx.fetch(q)) ?? []).filter { !$0.isDeleted }
                // Sin `copia` no hay forma de que todos elijan igual: no se toca.
                guard lista.count > 1, lista.allSatisfy({ $0.value(forKey: "copia") as? UUID != nil }),
                      Set(lista.map { $0.objectID.persistentStore }).count == 1 else { continue }
                let orden = lista.sorted { a, b in
                    let va = version(a), vb = version(b)
                    return va == vb ? copia(a) < copia(b) : va > vb
                }
                for sobra in orden.dropFirst() {
                    absorber(sobra, en: orden[0])
                    ctx.delete(sobra)
                    quitados += 1
                }
            }
        }
        return quitados
    }

    private static func version(_ o: NSManagedObject) -> Int64 {
        o.entity.attributesByName["versionRegistro"] == nil ? 0 : o.value(forKey: "versionRegistro") as? Int64 ?? 0
    }
    private static func copia(_ o: NSManagedObject) -> String { (o.value(forKey: "copia") as? UUID)?.uuidString ?? "" }

    /// Pasa a `queda` lo que colgaba del repetido, para que al borrarlo no se lleve nada.
    private static func absorber(_ sobra: NSManagedObject, en queda: NSManagedObject) {
        for (nombre, rel) in sobra.entity.relationshipsByName {
            if rel.isToMany {
                guard let inversa = rel.inverseRelationship?.name else { continue }
                for hijo in (sobra.value(forKey: nombre) as? Set<NSManagedObject>) ?? [] { hijo.setValue(queda, forKey: inversa) }
            } else if queda.value(forKey: nombre) == nil {
                queda.setValue(sobra.value(forKey: nombre), forKey: nombre)
            }
        }
    }

    // MARK: Notas que no suman

    /// Notas editadas en dos equipos a la vez, o cuyo total no es la suma de sus renglones.
    static func notasPorRevisar(desde: Date, ctx: NSManagedObjectContext) -> [String] {
        var lista: [String] = []
        let filtro = NSPredicate(format: "estado != %@ AND fecha >= %@", Estado.cancelada, desde as NSDate)
        func ver(_ que: String, _ folio: String, _ todas: Set<Linea>, _ vigentes: [Linea], _ total: Decimal) {
            if Set(todas.map(\.revision)).count > 1 {
                lista.append("\(que) \(folio): se editó en dos equipos a la vez. Ábrela, revisa los renglones y guárdala.")
            } else if !vigentes.isEmpty, vigentes.reduce(Decimal(0), { $0 + $1.importe.valor }) != total {
                lista.append("\(que) \(folio): el total no es la suma de sus renglones. Ábrela y guárdala otra vez.")
            }
        }
        let rv = Venta.fetchRequest(); rv.predicate = filtro
        for v in (try? ctx.fetch(rv)) ?? [] { ver("Venta", v.folioTexto, (v.lineas as? Set<Linea>) ?? [], v.lineasArray, v.total.valor) }
        let rc = Compra.fetchRequest(); rc.predicate = filtro
        for c in (try? ctx.fetch(rc)) ?? [] { ver("Compra", c.folioTexto, (c.lineas as? Set<Linea>) ?? [], c.lineasArray, c.total.valor) }
        return lista
    }
}
