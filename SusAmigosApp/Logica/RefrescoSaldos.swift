//
//  RefrescoSaldos.swift
//  El saldo de un contacto sale de sus notas y abonos. Al cancelar una nota el contacto no cambia,
//  y las pantallas que siguen abiertas dejaban en pantalla el saldo viejo.
//  Aquí se avisa a lo que depende de cada nota o abono: contacto, renglones (inventario) y nota pagada.
//

import Combine
import CoreData
import Foundation

final class RefrescoSaldos {
    static let shared = RefrescoSaldos()

    private var observador: NSObjectProtocol?
    private var pendientes: Set<NSManagedObjectID> = []
    private var programado = false

    /// Escucha los cambios de este equipo y los que lleguen de otros por iCloud.
    func iniciar() {
        guard observador == nil else { return }
        observador = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextObjectsDidChange, object: nil, queue: nil
        ) { n in
            var ids: Set<NSManagedObjectID> = []
            for clave in [NSUpdatedObjectsKey, NSRefreshedObjectsKey] {
                for o in (n.userInfo?[clave] as? Set<NSManagedObject>) ?? []
                where ["Venta", "Compra", "Abono"].contains(o.entity.name ?? "") && !o.objectID.isTemporaryID {
                    ids.insert(o.objectID)
                }
            }
            guard !ids.isEmpty, let contexto = n.object as? NSManagedObjectContext else { return }
            let quien = ObjectIdentifier(contexto)
            let cambiados = ids
            Task { @MainActor in RefrescoSaldos.shared.anotar(cambiados, de: quien) }
        }
    }

    private func anotar(_ ids: Set<NSManagedObjectID>, de quien: ObjectIdentifier) {
        // Las pruebas y las copias usan otros contextos: no se ven en pantalla.
        guard quien == ObjectIdentifier(PersistenceController.shared.contextoActivo) else { return }
        pendientes.formUnion(ids)
        guard !programado else { return }
        programado = true
        Task { @MainActor in
            programado = false
            let lote = pendientes
            pendientes = []
            Self.refrescar(lote, ctx: PersistenceController.shared.contextoActivo)
        }
    }

    /// No cambia ningún dato: solo hace que las listas y los totales se vuelvan a calcular.
    static func refrescar(_ ids: Set<NSManagedObjectID>, ctx: NSManagedObjectContext) {
        var tocar: Set<NSManagedObject> = []
        for id in ids where id.persistentStore?.persistentStoreCoordinator === ctx.persistentStoreCoordinator {
            guard let objeto = try? ctx.existingObject(with: id) else { continue }
            if let v = objeto as? Venta {
                if let c = v.cliente { tocar.insert(c) }
                for l in (v.lineas as? Set<Linea>) ?? [] { tocar.insert(l) }
            } else if let c = objeto as? Compra {
                if let p = c.proveedor { tocar.insert(p) }
                for l in (c.lineas as? Set<Linea>) ?? [] { tocar.insert(l) }
            } else if let a = objeto as? Abono {
                if let c = a.contacto { tocar.insert(c) }
                if let v = a.venta { tocar.insert(v) }
                if let c = a.compra { tocar.insert(c) }
            }
        }
        for o in tocar where !o.isDeleted && !o.isInserted && o.managedObjectContext === ctx {
            o.objectWillChange.send()
            ctx.refresh(o, mergeChanges: true)
        }
        ctx.processPendingChanges()
    }
}
