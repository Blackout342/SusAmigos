//
//  RepositorioNegocio.swift
//  Operaciones que las vistas hacían directo sobre el viewContext.
//  CoreDataRepositorio las manda al contexto activo (real o de demostración).
//

import CoreData
import SwiftUI

/// Lectura y escritura del negocio. Las vistas hablan con esto, no con el viewContext.
protocol RepositorioNegocio {
    var contexto: NSManagedObjectContext { get }
    func guardar() throws
    func eliminar(_ objeto: NSManagedObject)
    func asignar(_ objeto: NSManagedObject)
    func nuevaVenta() -> Venta
    func nuevaCompra() -> Compra
    func nuevoGasto() -> Gasto
    func nuevoAbono() -> Abono
    func nuevoContacto() -> Contacto
    func nuevaLinea() -> Linea
    func ventas() throws -> [Venta]
    func compras() throws -> [Compra]
    func gastos() throws -> [Gasto]
    func abonos() throws -> [Abono]
    func contactos(tipo: TipoContacto?) throws -> [Contacto]
    func lineasInventario() throws -> [Linea]
    func contar<T: NSManagedObject>(_ solicitud: NSFetchRequest<T>) throws -> Int
}

/// Implementación sobre Core Data. El contexto sale de Persistence (incluye el modo demo).
struct CoreDataRepositorio: RepositorioNegocio {
    /// Solo para pruebas: otro contexto en lugar del activo.
    var contextoFijo: NSManagedObjectContext? = nil
    var contexto: NSManagedObjectContext { contextoFijo ?? PersistenceController.shared.contextoActivo }

    func guardar() throws {
        try Guardado.guardar(contexto)
    }

    func eliminar(_ objeto: NSManagedObject) {
        contexto.delete(objeto)
    }

    func asignar(_ objeto: NSManagedObject) {
        PersistenceController.shared.asignar(objeto)
    }

    func nuevaVenta() -> Venta { insertar(Venta(context: contexto)) }
    func nuevaCompra() -> Compra { insertar(Compra(context: contexto)) }
    func nuevoGasto() -> Gasto { insertar(Gasto(context: contexto)) }
    func nuevoAbono() -> Abono { insertar(Abono(context: contexto)) }
    func nuevoContacto() -> Contacto { insertar(Contacto(context: contexto)) }
    func nuevaLinea() -> Linea { insertar(Linea(context: contexto)) }

    func ventas() throws -> [Venta] { try contexto.fetch(Venta.fetchRequest()) }
    func compras() throws -> [Compra] { try contexto.fetch(Compra.fetchRequest()) }
    func gastos() throws -> [Gasto] { try contexto.fetch(Gasto.fetchRequest()) }
    func abonos() throws -> [Abono] { try contexto.fetch(Abono.fetchRequest()) }

    func contactos(tipo: TipoContacto?) throws -> [Contacto] {
        let solicitud = Contacto.fetchRequest()
        if let tipo { solicitud.predicate = Contacto.predicado(tipo) }
        solicitud.sortDescriptors = [NSSortDescriptor(key: "nombre", ascending: true)]
        return try contexto.fetch(solicitud)
    }

    /// Renglones de cuartos que alimentan el inventario (compras y ventas no canceladas).
    func lineasInventario() throws -> [Linea] {
        let solicitud = Linea.fetchRequest()
        solicitud.predicate = NSPredicate(
            format: "producto == 'cuartoRes' AND ((venta != nil AND venta.estado != 'cancelada') OR (compra != nil AND compra.estado != 'cancelada'))")
        return try contexto.fetch(solicitud).filter(\.vigente)
    }

    func contar<T: NSManagedObject>(_ solicitud: NSFetchRequest<T>) throws -> Int {
        try contexto.count(for: solicitud)
    }

    /// Inserta y liga el objeto a la empresa del mismo contexto.
    private func insertar<T: NSManagedObject>(_ objeto: T) -> T {
        PersistenceController.shared.asignar(objeto)
        return objeto
    }
}

private struct RepositorioKey: EnvironmentKey {
    static let defaultValue: any RepositorioNegocio = CoreDataRepositorio()
}

extension RepositorioNegocio {
    /// nil si se guardó; si no, el motivo para mostrarlo en el formulario.
    func errorAlGuardar() -> String? {
        do { try guardar(); return nil } catch { return error.localizedDescription }
    }
}

extension EnvironmentValues {
    /// Repositorio del negocio. Las vistas lo usan en lugar del viewContext.
    var repositorio: any RepositorioNegocio {
        get { self[RepositorioKey.self] }
        set { self[RepositorioKey.self] = newValue }
    }
}
