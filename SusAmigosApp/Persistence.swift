//
//  Persistence.swift
//  SusAmigosApp
//
//  Core Data + CloudKit con dos bases:
//  - privada: los datos del dueño (tu papá)
//  - compartida: los datos que el dueño le comparte a este usuario
//  Todo cuelga de una sola `Empresa`; al compartirla se comparte el negocio completo.
//

import CoreData
import CloudKit

final class PersistenceController {
    static let shared = PersistenceController()

    /// Cambia esto si tu contenedor de iCloud tiene otro nombre.
    static let containerID = "iCloud.com.Jose.SusAmigosApp"

    /// Ponlo en `true` cuando tengas la cuenta de Apple Developer y la capability de iCloud.
    /// En `false` todo se guarda solo en este dispositivo (sirve para desarrollar).
    static let usarICloud = false

    /// Nombre del negocio por defecto (se puede cambiar en Ajustes → Negocio).
    static let nombreNegocio = "Obrador Sus Amigos"

    @MainActor
    static let preview: PersistenceController = {
        let result = PersistenceController(inMemory: true)
        let ctx = result.container.viewContext
        let c = Contacto(context: ctx)
        c.id = UUID(); c.nombre = "Cliente de prueba"; c.tipo = "cliente"; c.creadoEn = .now
        try? ctx.save()
        return result
    }()

    let container: NSPersistentCloudKitContainer
    private(set) var privateStore: NSPersistentStore?
    private(set) var sharedStore: NSPersistentStore?
    /// Si algo falla al abrir la base, aquí queda el mensaje (se muestra en Ajustes).
    private(set) var errorCarga: String?

    init(inMemory: Bool = false) {
        container = NSPersistentCloudKitContainer(name: "Negocio")

        guard let baseDescription = container.persistentStoreDescriptions.first,
              let baseURL = baseDescription.url?.deletingLastPathComponent() else {
            fatalError("No se encontró la descripción del store")
        }

        // --- Store privado ---
        let privateDesc = NSPersistentStoreDescription(url: inMemory
            ? URL(fileURLWithPath: "/dev/null")
            : baseURL.appendingPathComponent("privado.sqlite"))
        privateDesc.configuration = "Default"
        Self.configure(privateDesc)
        if !inMemory && Self.usarICloud {
            let opts = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.containerID)
            opts.databaseScope = .private
            privateDesc.cloudKitContainerOptions = opts
        }

        var descriptions = [privateDesc]

        // --- Store compartido ---
        if !inMemory && Self.usarICloud {
            let sharedDesc = NSPersistentStoreDescription(url: baseURL.appendingPathComponent("compartido.sqlite"))
            sharedDesc.configuration = "Default"
            Self.configure(sharedDesc)
            let opts = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.containerID)
            opts.databaseScope = .shared
            sharedDesc.cloudKitContainerOptions = opts
            descriptions.append(sharedDesc)
        }

        container.persistentStoreDescriptions = descriptions

        container.loadPersistentStores { [self] desc, error in
            if let error = error as NSError? {
                errorCarga = "\(error.localizedDescription) \(error.userInfo)"
                fatalError("Error cargando store: \(error), \(error.userInfo)")
            }
            guard let url = desc.url else { return }
            let store = container.persistentStoreCoordinator.persistentStore(for: url)
            if desc.cloudKitContainerOptions?.databaseScope == .shared {
                sharedStore = store
            } else {
                privateStore = store
            }
        }

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.transactionAuthor = UsuarioActual.nombre

        if !inMemory { vincularHuerfanos() }

        #if DEBUG
        // Sube el esquema a CloudKit (Development). Descomenta UNA vez con iCloud activo y vuelve a comentar.
        // try? container.initializeCloudKitSchema(options: [])
        #endif
    }

    private static func configure(_ d: NSPersistentStoreDescription) {
        d.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        d.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        d.shouldMigrateStoreAutomatically = true
        d.shouldInferMappingModelAutomatically = true
    }

    // MARK: - Empresa (raíz)

    /// La empresa con la que trabaja este dispositivo.
    /// Si alguien nos compartió un negocio, se usa ese; si no, la propia.
    func empresaActual() -> Empresa {
        let ctx = container.viewContext
        let r = Empresa.fetchRequest()
        r.sortDescriptors = [NSSortDescriptor(key: "creadoEn", ascending: true)]
        let todas = (try? ctx.fetch(r)) ?? []
        if let shared = sharedStore, let compartida = todas.first(where: { $0.objectID.persistentStore == shared }) {
            return compartida
        }
        if let propia = todas.first {
            // El nombre que traía por defecto pasa a ser el del negocio.
            if propia.nombre == "Mi negocio" || propia.nombre == "Sus Amigos" { propia.nombre = Self.nombreNegocio; try? ctx.save() }
            return propia
        }
        let e = Empresa(context: ctx)
        if let p = privateStore { ctx.assign(e, to: p) }
        e.id = UUID()
        e.nombre = Self.nombreNegocio
        e.creadoEn = .now
        try? ctx.save()
        return e
    }

    /// ¿Este dispositivo trabaja sobre un negocio que otro le compartió?
    var esInvitado: Bool {
        guard let shared = sharedStore else { return false }
        return empresaActual().objectID.persistentStore == shared
    }

    /// Prepara un objeto recién creado: lo pone en la misma base que la empresa
    /// y lo liga a ella (para que se comparta con los demás usuarios).
    func asignar(_ object: NSManagedObject) {
        let empresa = empresaActual()
        if let store = empresa.objectID.persistentStore {
            container.viewContext.assign(object, to: store)
        }
        if object.entity.relationshipsByName["empresa"] != nil {
            object.setValue(empresa, forKey: "empresa")
        }
    }

    /// Liga a la empresa todo lo que se creó antes de que existiera (datos viejos).
    private func vincularHuerfanos() {
        let ctx = container.viewContext
        let empresa = empresaActual()
        guard empresa.objectID.persistentStore == privateStore || sharedStore == nil else { return }
        var cambios = false
        for nombre in ["Contacto", "Venta", "Compra", "Abono", "Gasto", "Bitacora"] {
            let r = NSFetchRequest<NSManagedObject>(entityName: nombre)
            r.predicate = NSPredicate(format: "empresa == nil")
            if let privado = privateStore { r.affectedStores = [privado] }
            for obj in (try? ctx.fetch(r)) ?? [] {
                obj.setValue(empresa, forKey: "empresa")
                cambios = true
            }
        }
        if cambios { try? ctx.save() }
    }

    // MARK: - Compartir

    /// Comparte la empresa completa (y todo lo que cuelga de ella).
    /// Si ya estaba compartida, regresa el mismo CKShare.
    func compartirEmpresa() async throws -> CKShare {
        let empresa = empresaActual()
        if let existentes = try? container.fetchShares(matching: [empresa.objectID]),
           let share = existentes[empresa.objectID] {
            return share
        }
        let (_, share, _) = try await container.share([empresa], to: nil)
        share[CKShare.SystemFieldKey.title] = empresa.nombre ?? "Negocio"
        share.publicPermission = .none
        return share
    }

    /// Acepta una invitación recibida.
    func aceptar(_ metadata: CKShare.Metadata) async throws {
        guard let shared = sharedStore else { return }
        try await container.acceptShareInvitations(from: [metadata], into: shared)
    }

    var ckContainer: CKContainer { CKContainer(identifier: Self.containerID) }
}

// MARK: - Usuario actual (para la bitácora)

enum UsuarioActual {
    private static let key = "usuarioActualNombre"
    static var nombre: String {
        get { UserDefaults.standard.string(forKey: key) ?? "Sin nombre" }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
