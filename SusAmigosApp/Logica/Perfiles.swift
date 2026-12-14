//
//  Perfiles.swift
//  Perfiles de las personas que usan la app. Cada dispositivo recuerda quién es su usuario.
//  El nombre del perfil es el que queda en la bitácora y en "registrado por".
//

import Foundation
import CoreData

enum Perfiles {
    private static let claveID = "usuarioActualID"

    static var idActual: UUID? {
        get { UserDefaults.standard.string(forKey: claveID).flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: claveID) }
    }

    static func todos(ctx: NSManagedObjectContext) -> [Usuario] {
        let r = Usuario.fetchRequest()
        r.predicate = NSPredicate(format: "activo == YES")
        r.sortDescriptors = [NSSortDescriptor(key: "nombre", ascending: true)]
        return (try? ctx.fetch(r)) ?? []
    }

    static func actual(ctx: NSManagedObjectContext) -> Usuario? {
        guard let id = idActual else { return nil }
        let r = Usuario.fetchRequest()
        r.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        return try? ctx.fetch(r).first
    }

    /// Este dispositivo pasa a ser de este usuario.
    static func usar(_ u: Usuario) {
        idActual = u.id
        UsuarioActual.nombre = u.nombre ?? "Sin nombre"
        PersistenceController.shared.container.viewContext.transactionAuthor = UsuarioActual.nombre
    }

    static func cerrarSesion() {
        idActual = nil
        UserDefaults.standard.removeObject(forKey: "usuarioActualNombre")
    }

    /// Quien ya había escrito su nombre (versión anterior) obtiene un perfil automáticamente.
    static func migrarNombreViejo(ctx: NSManagedObjectContext) {
        guard idActual == nil,
              let nombre = UserDefaults.standard.string(forKey: "usuarioActualNombre"), !nombre.isEmpty else { return }
        if let existente = todos(ctx: ctx).first(where: { $0.nombre == nombre }) {
            usar(existente)
            return
        }
        let u = crear(nombre: nombre, ctx: ctx)
        try? ctx.save()
        usar(u)
    }

    static func crear(nombre: String, ctx: NSManagedObjectContext) -> Usuario {
        let u = Usuario(context: ctx)
        PersistenceController.shared.asignar(u)
        u.id = UUID()
        u.nombre = nombre
        u.activo = true
        u.creadoEn = .now
        u.color = colores.randomElement()
        return u
    }

    static let colores = ["blue", "green", "orange", "pink", "purple", "teal", "red", "indigo"]

    /// Foto por nombre (para la bitácora, donde solo se guardó el nombre).
    static func foto(de nombre: String?, en usuarios: [Usuario]) -> Data? {
        usuarios.first { $0.nombre == nombre }?.foto
    }
}
