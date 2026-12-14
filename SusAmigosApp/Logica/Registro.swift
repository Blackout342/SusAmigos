//
//  Registro.swift
//  Escribe en la bitácora quién hizo qué y cuándo.
//

import Foundation
import CoreData

enum Registro {
    static func anotar(_ ctx: NSManagedObjectContext, accion: String, entidad: String,
                       referencia: UUID?, folio: Int64 = 0, detalle: String, autor: String? = nil) {
        let b = Bitacora(context: ctx)
        PersistenceController.shared.asignar(b)
        b.id = UUID()
        b.fecha = .now
        // Siri manda su propio autor; el resto queda a nombre de quien tiene la sesión.
        b.usuario = autor ?? UsuarioActual.nombre
        b.accion = accion
        b.entidad = entidad
        b.referenciaID = referencia
        b.folio = folio
        b.detalle = detalle
    }
}
