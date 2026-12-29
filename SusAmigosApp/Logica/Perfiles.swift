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
        Guardado.intentar(ctx)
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

    // MARK: Admin

    /// En pantalla se llama «Admin». El valor guardado no cambia, para no perder el de los equipos que ya lo tienen.
    static let dueno = "dueno"

    enum ErrorPermiso: LocalizedError {
        case soloDueno, ultimoDueno
        var errorDescription: String? {
            switch self {
            case .soloDueno: "Solo el admin puede hacer esto."
            case .ultimoDueno: "Tiene que quedar al menos un admin. Nombra a otro primero."
            }
        }
    }

    static func duenos(ctx: NSManagedObjectContext) -> [Usuario] { todos(ctx: ctx).filter { $0.rol == dueno } }

    /// Sin ningún admin todavía, nadie queda bloqueado: la app pide elegirlo.
    static func puede(_ quien: Usuario?, ctx: NSManagedObjectContext) -> Bool {
        if quien?.rol == dueno, quien?.activo == true { return true }
        return duenos(ctx: ctx).isEmpty
    }

    /// La persona que tiene la sesión. En demostración se puede ver todo.
    static func administra(ctx: NSManagedObjectContext) -> Bool {
        PersistenceController.shared.enDemo || puede(actual(ctx: ctx), ctx: ctx)
    }

    static func restablecerPIN(_ u: Usuario, por quien: Usuario?, ctx: NSManagedObjectContext) throws {
        guard puede(quien, ctx: ctx) else { throw ErrorPermiso.soloDueno }
        PIN.quitar(u)
        Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: u.id, detalle: "Restableció el PIN de \(u.nombre ?? "")")
        try Guardado.guardar(ctx)
    }

    static func desactivar(_ u: Usuario, por quien: Usuario?, ctx: NSManagedObjectContext) throws {
        guard puede(quien, ctx: ctx) else { throw ErrorPermiso.soloDueno }
        guard duenos(ctx: ctx) != [u] else { throw ErrorPermiso.ultimoDueno }
        u.activo = false
        Registro.anotar(ctx, accion: "canceló", entidad: "Usuario", referencia: u.id, detalle: "Desactivó el perfil de \(u.nombre ?? "")")
        try Guardado.guardar(ctx)
    }

    static func hacerDueno(_ u: Usuario, _ si: Bool, por quien: Usuario?, ctx: NSManagedObjectContext) throws {
        guard (u.rol == dueno) != si else { return }
        guard puede(quien, ctx: ctx) else { throw ErrorPermiso.soloDueno }
        if !si, duenos(ctx: ctx) == [u] { throw ErrorPermiso.ultimoDueno }
        u.rol = si ? dueno : nil
        Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: u.id,
                        detalle: si ? "\(u.nombre ?? "") ahora es admin" : "\(u.nombre ?? "") dejó de ser admin")
        try Guardado.guardar(ctx)
    }

    /// Una sola persona en su propio negocio: es admin. Con varias, se elige en Ajustes.
    static func asignarDuenoUnico(ctx: NSManagedObjectContext) {
        let lista = todos(ctx: ctx)
        guard lista.count == 1, lista[0].rol == nil, !PersistenceController.shared.esInvitado else { return }
        lista[0].rol = dueno
        Guardado.intentar(ctx)
    }

    static let colores = ["blue", "green", "orange", "pink", "purple", "teal", "red", "indigo"]

    /// Foto por nombre (para la bitácora, donde solo se guardó el nombre).
    static func foto(de nombre: String?, en usuarios: [Usuario]) -> Data? {
        usuarios.first { $0.nombre == nombre }?.foto
    }
}
