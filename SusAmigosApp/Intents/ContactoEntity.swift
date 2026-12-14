//
//  ContactoEntity.swift
//  Contacto que Siri puede nombrar. La búsqueda lee el store real, nunca el de demostración.
//

import AppIntents
import CoreData

struct ContactoEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Contacto")
    static var defaultQuery = ContactoConsulta()

    var id: UUID
    var nombre: String
    var tipo: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(nombre)", subtitle: "\(tipo)")
    }
}

struct ContactoConsulta: EntityQuery, EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [ContactoEntity] {
        guard case .listo(let ctx) = await PuertaIntent.contexto() else { return [] }
        return Self.buscar(ctx, predicado: NSPredicate(format: "id IN %@", identifiers))
    }

    func suggestedEntities() async throws -> [ContactoEntity] {
        try await entities(matching: "")
    }

    /// Coincidencia por nombre. Vacío: los primeros clientes, para que Siri sugiera.
    func entities(matching string: String) async throws -> [ContactoEntity] {
        guard case .listo(let ctx) = await PuertaIntent.contexto() else { return [] }
        let texto = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let predicado: NSPredicate
        if texto.isEmpty {
            predicado = Contacto.predicado(.cliente)
        } else {
            predicado = NSPredicate(format: "activo == YES AND nombre CONTAINS[cd] %@", texto)
        }
        return Self.buscar(ctx, predicado: predicado)
    }

    private static func buscar(_ ctx: NSManagedObjectContext, predicado: NSPredicate) -> [ContactoEntity] {
        let solicitud = Contacto.fetchRequest()
        solicitud.predicate = predicado
        solicitud.sortDescriptors = [NSSortDescriptor(key: "nombre", ascending: true)]
        solicitud.fetchLimit = 12
        let lista = (try? ctx.fetch(solicitud)) ?? []
        return lista.compactMap { c in
            guard let id = c.id else { return nil }
            return ContactoEntity(id: id, nombre: c.nombre ?? "Sin nombre", tipo: c.tipoTexto)
        }
    }
}
