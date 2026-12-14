//
//  Persistence.swift
//  SusAmigosApp
//
//  Core Data + CloudKit con dos bases:
//  - privada: los datos del dueño
//  - compartida: los datos que el dueño le comparte a este usuario
//  Todo cuelga de una sola `Empresa`; al compartirla se comparte el negocio completo.
//  Si iCloud no está disponible, se abre un store solo local y la app sigue.
//

import CoreData
import CloudKit
import Observation
import os

/// Se queda con lo que termine primero. El perdedor se cancela y no se espera:
/// un `withTaskGroup` no regresa hasta que acaban todas las hijas, y `accountStatus()` puede no volver.
/// Tope compartido: lo usa el arranque y también Siri si el store aún no abrió.
nonisolated func conTope<T: Sendable>(
    _ segundos: Double,
    valorSiVence: T,
    _ op: @escaping @Sendable () async -> T
) async -> T {
    await withCheckedContinuation { continuacion in
        // `entregado` solo pasa a true una vez. El lock evita dos resume de la continuación.
        let puerta = OSAllocatedUnfairLock<(entregado: Bool, trabajo: Task<Void, Never>?, reloj: Task<Void, Never>?)>(
            initialState: (false, nil, nil)
        )
        let trabajo = Task.detached {
            let valor = await op()
            let (gane, otro) = puerta.withLock { estado -> (Bool, Task<Void, Never>?) in
                guard !estado.entregado else { return (false, nil) }
                estado.entregado = true
                return (true, estado.reloj)
            }
            guard gane else { return }
            otro?.cancel()
            continuacion.resume(returning: valor)
        }
        let reloj = Task.detached {
            try? await Task.sleep(for: .seconds(segundos))
            guard !Task.isCancelled else { return }
            let (gane, otro) = puerta.withLock { estado -> (Bool, Task<Void, Never>?) in
                guard !estado.entregado else { return (false, nil) }
                estado.entregado = true
                return (true, estado.trabajo)
            }
            guard gane else { return }
            otro?.cancel()
            continuacion.resume(returning: valorSiVence)
        }
        puerta.withLock { estado in
            estado.trabajo = trabajo
            estado.reloj = reloj
            // Si una ya ganó antes de quedar registrada, se corta la que sigue viva.
            if estado.entregado {
                estado.trabajo?.cancel()
                estado.reloj?.cancel()
            }
        }
    }
}

/// Decisión del primer arranque: crear el negocio aquí o esperar una invitación.
enum DecisionNegocio: String {
    case pendiente, crear, unirme
}

@Observable
final class PersistenceController {
    static let shared = PersistenceController()

    /// Cambia esto si tu contenedor de iCloud tiene otro nombre.
    nonisolated static let containerID = "iCloud.com.Jose.SusAmigosApp"

    // TODO: volver a true al tener la cuenta de Apple Developer y la capability de iCloud
    nonisolated static let usarICloud = false

    /// Una sola copia de Negocio.momd. Principal, reintento, demo, esquema y preview la comparten.
    static let modelo: NSManagedObjectModel = {
        guard let url = Bundle.main.url(forResource: "Negocio", withExtension: "momd"),
              let modelo = NSManagedObjectModel(contentsOf: url) else {
            return NSManagedObjectModel()
        }
        return modelo
    }()

    /// Nombre del negocio por defecto (se puede cambiar en Ajustes → Negocio).
    static let nombreNegocio = "Obrador Sus Amigos"

    private static let claveDecision = "decisionNegocio"

    /// Lo que eligió este dispositivo. No crea una segunda Empresa.
    static var decision: DecisionNegocio {
        get { DecisionNegocio(rawValue: UserDefaults.standard.string(forKey: claveDecision) ?? "") ?? .pendiente }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: claveDecision) }
    }

    @MainActor
    static let preview: PersistenceController = {
        // El preview pasa por init(inMemory:), que también usa Self.modelo.
        let result = PersistenceController(inMemory: true)
        let ctx = result.container.viewContext
        let c = Contacto(context: ctx)
        c.id = UUID(); c.nombre = "Cliente de prueba"; c.tipo = "cliente"; c.creadoEn = .now
        try? ctx.save()
        return result
    }()

    /// Contenedor real (CloudKit o local). El de demostración es aparte y no se asigna aquí.
    @ObservationIgnored private(set) var container: NSPersistentCloudKitContainer
    @ObservationIgnored private(set) var privateStore: NSPersistentStore?
    @ObservationIgnored private(set) var sharedStore: NSPersistentStore?
    /// Contexto que usan las vistas. En demo apunta al contenedor en memoria.
    private(set) var contextoActivo: NSManagedObjectContext
    /// Mensaje si falló abrir la base. No bloquea la app.
    var errorCarga: String?
    /// True cuando los cambios se quedan solo en este dispositivo.
    var modoLocal = false
    /// True cuando ya se intentó abrir el store (con o sin iCloud).
    var listo = false
    /// Pantalla inicial de crear / unirse, hasta que exista una sola Empresa.
    var mostrarEleccion = false
    var estadoCuenta: CKAccountStatus = .couldNotDetermine
    var nombreCuenta: String?
    /// Modo demostración: otro contenedor en memoria, sin CloudKit y sin los datos reales.
    var enDemo = false
    /// Invitación llegada antes de que el store compartido esté abierto.
    var invitacionPendiente: CKShare.Metadata?
    @ObservationIgnored private var contenedorDemo: NSPersistentContainer?
    @ObservationIgnored private var observadorRemoto: NSObjectProtocol?
    @ObservationIgnored private let enMemoria: Bool
    @ObservationIgnored private var cargasEsperadas = 0
    @ObservationIgnored private var cargasRecibidas = 0
    @ObservationIgnored private var cargaFallo: NSError?
    @ObservationIgnored private var cargaCloud = false
    @ObservationIgnored private var cargaPuedeReintentar = false
    @ObservationIgnored private var contenedorEnCarga: NSPersistentCloudKitContainer?
    /// Evita abrir dos stores locales si el vigía y el fallo de CloudKit coinciden.
    @ObservationIgnored private var reintentoEnCurso = false

    var textoEstadoCuenta: String {
        switch estadoCuenta {
        case .available: "Disponible"
        case .noAccount: "Sin cuenta de iCloud"
        case .restricted: "Restringida"
        case .temporarilyUnavailable: "No disponible por ahora"
        case .couldNotDetermine: "No se pudo comprobar"
        @unknown default: "Desconocido"
        }
    }

    /// Nombre para títulos y tickets, sin crear una Empresa si todavía no hay.
    var nombreVisible: String {
        empresa(en: contextoActivo, crear: false)?.nombre ?? Self.nombreNegocio
    }

    var necesitaEleccion: Bool { mostrarEleccion && !enDemo }

    init(inMemory: Bool = false) {
        enMemoria = inMemory
        let nuevo = NSPersistentCloudKitContainer(name: "Negocio", managedObjectModel: Self.modelo)
        container = nuevo
        contextoActivo = nuevo.viewContext
        if inMemory {
            aplicarDescripciones(en: nuevo, cloudKit: false, inMemory: true)
            cargar(nuevo, cloudKit: false, puedeReintentar: false)
        } else {
            // La cuenta de iCloud se consulta antes de elegir el store.
            vigilarArranque()
            Task { await self.preparar() }
        }
    }

    /// Revisa la cuenta y abre CloudKit solo si está disponible.
    private func preparar() async {
        // Sin capability, CKContainer(identifier:) cierra la app. Se abre el store de este dispositivo.
        guard Self.usarICloud else {
            estadoCuenta = .couldNotDetermine
            modoLocal = true
            aplicarDescripciones(en: container, cloudKit: false, inMemory: false)
            cargar(container, cloudKit: false, puedeReintentar: false)
            return
        }
        let status = await Self.consultarCuenta()
        // El vigía de 12 s ya abrió el store local: no vuelvas a cargar CloudKit.
        guard !listo, !reintentoEnCurso else { return }
        estadoCuenta = status
        if status == .available {
            await cargarNombreCuenta()
            guard !listo, !reintentoEnCurso else { return }
            aplicarDescripciones(en: container, cloudKit: true, inMemory: false)
            cargar(container, cloudKit: true, puedeReintentar: true)
        } else {
            modoLocal = true
            aplicarDescripciones(en: container, cloudKit: false, inMemory: false)
            cargar(container, cloudKit: false, puedeReintentar: false)
        }
    }

    /// Si a los 12 s el store sigue cerrado, iCloud no contestó: se abre solo en este dispositivo.
    private func vigilarArranque() {
        guard Self.usarICloud else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(12))
            guard !self.listo, !self.reintentoEnCurso, !self.enMemoria else { return }
            self.modoLocal = true
            self.errorCarga = "iCloud no respondió; se abrió en modo local"
            self.soltarStoresCargados()
            self.reintentarLocal()
        }
    }

    /// accountStatus con un tope de 4 s. Si CloudKit no contesta, se trata como no disponible.
    private static func consultarCuenta() async -> CKAccountStatus {
        guard usarICloud else { return .couldNotDetermine }
        let id = containerID
        return await conTope(4, valorSiVence: .temporarilyUnavailable) {
            (try? await CKContainer(identifier: id).accountStatus()) ?? .temporarilyUnavailable
        }
    }

    /// Nombre visible de la cuenta, si CloudKit lo entrega en menos de 4 s.
    private func cargarNombreCuenta() async {
        guard Self.usarICloud else { nombreCuenta = nil; return }
        let id = Self.containerID
        nombreCuenta = await conTope(4, valorSiVence: nil) {
            let contenedor = CKContainer(identifier: id)
            guard let record = try? await contenedor.userRecordID(),
                  let participante = try? await contenedor.shareParticipant(forUserRecordID: record) else {
                return nil
            }
            return participante.userIdentity.nameComponents?.formatted()
        }
    }

    private func aplicarDescripciones(en contenedor: NSPersistentCloudKitContainer, cloudKit: Bool, inMemory: Bool, carpetaForzada: URL? = nil) {
        let base = contenedor.persistentStoreDescriptions.first
        // carpetaForzada se usa al subir el esquema, para no abrir los sqlite reales.
        let carpeta = carpetaForzada
            ?? base?.url?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        if base == nil && contenedor === container {
            errorCarga = "No se encontró la descripción del store. Se usa una carpeta local."
        }

        // Store privado: el de este dispositivo (y, si hay iCloud, la base privada).
        let privada = NSPersistentStoreDescription(url: inMemory
            ? URL(fileURLWithPath: "/dev/null")
            : carpeta.appendingPathComponent("privado.sqlite"))
        privada.configuration = "Default"
        Self.configure(privada)
        // Sin el flag no se arma la opción de CloudKit: también crea el contenedor.
        let conNube = cloudKit && Self.usarICloud && !inMemory
        if conNube {
            let opts = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.containerID)
            opts.databaseScope = .private
            privada.cloudKitContainerOptions = opts
        }

        var descriptions = [privada]
        // Store compartido: solo cuando iCloud está de verdad disponible.
        if conNube {
            let compartida = NSPersistentStoreDescription(url: carpeta.appendingPathComponent("compartido.sqlite"))
            compartida.configuration = "Default"
            Self.configure(compartida)
            let opts = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.containerID)
            opts.databaseScope = .shared
            compartida.cloudKitContainerOptions = opts
            descriptions.append(compartida)
        }
        contenedor.persistentStoreDescriptions = descriptions
    }

    private func cargar(_ contenedor: NSPersistentCloudKitContainer, cloudKit: Bool, puedeReintentar: Bool) {
        cargasEsperadas = contenedor.persistentStoreDescriptions.count
        cargasRecibidas = 0
        cargaFallo = nil
        cargaCloud = cloudKit
        cargaPuedeReintentar = puedeReintentar
        contenedorEnCarga = contenedor
        contenedor.loadPersistentStores { desc, error in
            let url = desc.url
            let compartido = desc.cloudKitContainerOptions?.databaseScope == .shared
            let err = error as NSError?
            let origen = contenedor
            Task { @MainActor in
                // El vigía o el reintento ya soltaron este contenedor.
                guard self.contenedorEnCarga === origen else { return }
                self.recibioStore(url: url, compartido: compartido, error: err)
            }
        }
    }

    private func recibioStore(url: URL?, compartido: Bool, error: NSError?) {
        cargasRecibidas += 1
        if let error {
            cargaFallo = error
        } else if let url, let contenedor = contenedorEnCarga {
            let store = contenedor.persistentStoreCoordinator.persistentStore(for: url)
            if compartido { sharedStore = store } else { privateStore = store }
        }
        guard cargasRecibidas >= cargasEsperadas, let contenedor = contenedorEnCarga else { return }
        if let fallo = cargaFallo {
            // CloudKit no abrió: se reintenta una vez, solo local, sin tumbar la app.
            if cargaPuedeReintentar && cargaCloud {
                errorCarga = fallo.localizedDescription
                modoLocal = true
                // Suelta los sqlite que sí abrieron, para que el contenedor local no los encuentre ocupados.
                soltarStoresCargados()
                reintentarLocal()
            } else {
                errorCarga = fallo.localizedDescription
                modoLocal = true
                listo = true
                aplicarInvitacionPendiente()
            }
            return
        }
        prepararContexto(contenedor.viewContext)
        container = contenedor
        if !enDemo { contextoActivo = contenedor.viewContext }
        if !enMemoria && !enDemo { alCargarStores() }
        if !modoLocal && !enMemoria { observarCambiosRemotos(de: contenedor) }
        listo = true
        aplicarInvitacionPendiente()
    }

    /// Quita del coordinador de CloudKit cada store que alcanzó a abrirse.
    private func soltarStoresCargados() {
        guard let contenedor = contenedorEnCarga else { return }
        let coordinador = contenedor.persistentStoreCoordinator
        for store in coordinador.persistentStores {
            try? coordinador.remove(store)
        }
        privateStore = nil
        sharedStore = nil
    }

    /// Arma otro contenedor sin opciones de CloudKit y vuelve a cargar.
    private func reintentarLocal() {
        guard !listo, !reintentoEnCurso else { return }
        reintentoEnCurso = true
        let local = NSPersistentCloudKitContainer(name: "Negocio", managedObjectModel: Self.modelo)
        privateStore = nil
        sharedStore = nil
        aplicarDescripciones(en: local, cloudKit: false, inMemory: false)
        cargar(local, cloudKit: false, puedeReintentar: false)
    }

    private func prepararContexto(_ ctx: NSManagedObjectContext) {
        ctx.automaticallyMergesChangesFromParent = true
        ctx.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        ctx.transactionAuthor = UsuarioActual.nombre
    }

    /// Después de abrir: si ya hay una Empresa no se crea otra; si no, se pregunta.
    private func alCargarStores() {
        let hay = empresa(en: container.viewContext, crear: false) != nil
        if hay {
            if Self.decision == .pendiente { Self.decision = .crear }
            vincularHuerfanos()
            mostrarEleccion = false
        } else if Self.decision == .crear {
            _ = empresa(en: container.viewContext, crear: true)
            vincularHuerfanos()
            mostrarEleccion = false
        } else {
            mostrarEleccion = true
        }
    }

    /// El usuario confirmó que este Apple ID es el dueño. Crea una sola Empresa.
    func confirmarCreacionLocal() {
        Self.decision = .crear
        _ = empresa(en: container.viewContext, crear: true)
        vincularHuerfanos()
        mostrarEleccion = false
    }

    /// Esperar invitación: no inserta Empresa.
    func elegirUnirse() {
        Self.decision = .unirme
        mostrarEleccion = empresa(en: container.viewContext, crear: false) == nil
    }

    /// Tras aceptar un share, entra al negocio si ya apareció la Empresa compartida.
    func revisarTrasCompartir() {
        mostrarEleccion = empresa(en: container.viewContext, crear: false) == nil && Self.decision != .crear
    }

    private static func configure(_ d: NSPersistentStoreDescription) {
        d.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        d.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        d.shouldMigrateStoreAutomatically = true
        d.shouldInferMappingModelAutomatically = true
    }

    // MARK: - Empresa (raíz)

    /// La empresa de ese contexto. `crear` inserta una sola vez; si ya hay una, la regresa.
    func empresa(en ctx: NSManagedObjectContext, crear: Bool) -> Empresa? {
        let solicitud = Empresa.fetchRequest()
        solicitud.sortDescriptors = [NSSortDescriptor(key: "creadoEn", ascending: true)]
        let todas = (try? ctx.fetch(solicitud)) ?? []
        if ctx === container.viewContext, let shared = sharedStore,
           let compartida = todas.first(where: { $0.objectID.persistentStore == shared }) {
            return compartida
        }
        if let propia = todas.first {
            if propia.nombre == "Mi negocio" || propia.nombre == "Sus Amigos" {
                propia.nombre = Self.nombreNegocio
                try? ctx.save()
            }
            return propia
        }
        guard crear else { return nil }
        // Segunda lectura: evita dos Empresas si esto se llama dos veces seguidas.
        if let ya = ((try? ctx.fetch(solicitud)) ?? []).first { return ya }
        let e = Empresa(context: ctx)
        if ctx === container.viewContext, let p = privateStore {
            ctx.assign(e, to: p)
        }
        e.id = UUID()
        e.nombre = Self.nombreNegocio
        e.creadoEn = .now
        try? ctx.save()
        return e
    }

    /// Empresa con la que trabaja la pantalla actual. No crea una si el dispositivo está esperando invitación.
    func empresaActual() -> Empresa? {
        let demo = esDemo(contextoActivo)
        let crear = demo || (Self.decision == .crear && contextoActivo === container.viewContext)
        return empresa(en: contextoActivo, crear: crear)
    }

    /// ¿Este dispositivo trabaja sobre un negocio que otro le compartió?
    var esInvitado: Bool {
        guard let shared = sharedStore, let empresa = empresa(en: container.viewContext, crear: false) else { return false }
        return empresa.objectID.persistentStore == shared
    }

    private func esDemo(_ ctx: NSManagedObjectContext) -> Bool {
        contenedorDemo?.viewContext === ctx
    }

    /// Prepara un objeto recién creado: lo pone en la misma base que la empresa y lo liga a ella.
    func asignar(_ object: NSManagedObject) {
        guard let ctx = object.managedObjectContext else { return }
        let crear = esDemo(ctx) || (ctx === container.viewContext && Self.decision == .crear)
        guard let empresa = empresa(en: ctx, crear: crear) else { return }
        if let store = empresa.objectID.persistentStore,
           store.persistentStoreCoordinator === ctx.persistentStoreCoordinator {
            ctx.assign(object, to: store)
        }
        if object.entity.relationshipsByName["empresa"] != nil {
            object.setValue(empresa, forKey: "empresa")
        }
    }

    /// Liga a la empresa todo lo que se creó antes de que existiera (datos viejos).
    private func vincularHuerfanos() {
        let ctx = container.viewContext
        guard let empresa = empresa(en: ctx, crear: Self.decision == .crear) else { return }
        guard empresa.objectID.persistentStore == privateStore || sharedStore == nil else { return }
        var cambios = false
        for nombre in ["Contacto", "Venta", "Compra", "Abono", "Gasto", "Bitacora", "Usuario"] {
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

    /// Comparte la empresa completa. Si ya estaba compartida, regresa el mismo CKShare.
    func compartirEmpresa() async throws -> CKShare {
        guard ckContainer != nil else { throw Self.errorSinICloud() }
        guard let empresa = empresa(en: container.viewContext, crear: false) else {
            throw NSError(domain: "Negocio", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Todavía no hay un negocio en este dispositivo."
            ])
        }
        if let existentes = try? container.fetchShares(matching: [empresa.objectID]),
           let share = existentes[empresa.objectID] {
            return share
        }
        let (_, share, _) = try await container.share([empresa], to: nil)
        share[CKShare.SystemFieldKey.title] = empresa.nombre ?? "Negocio"
        share.publicPermission = .none
        if let store = empresa.objectID.persistentStore ?? privateStore {
            try await container.persistUpdatedShare(share, in: store)
        }
        return share
    }

    /// Share ya existente, sin crear uno nuevo.
    func shareActual() -> CKShare? {
        guard ckContainer != nil else { return nil }
        guard let empresa = empresa(en: container.viewContext, crear: false) else { return nil }
        return try? container.fetchShares(matching: [empresa.objectID])[empresa.objectID]
    }

    /// Quita a un participante. Solo debe llamarse si este dispositivo es el dueño.
    func quitarParticipante(_ participante: CKShare.Participant) async throws {
        guard ckContainer != nil else { throw Self.errorSinICloud() }
        guard let empresa = empresa(en: container.viewContext, crear: false),
              let store = empresa.objectID.persistentStore,
              let share = shareActual() else { return }
        share.removeParticipant(participante)
        try await container.persistUpdatedShare(share, in: store)
    }

    /// Acepta una invitación recibida.
    func aceptar(_ metadata: CKShare.Metadata) async throws {
        guard ckContainer != nil else { throw Self.errorSinICloud() }
        guard let shared = sharedStore else { return }
        try await container.acceptShareInvitations(from: [metadata], into: shared)
        revisarTrasCompartir()
    }

    /// Único camino de AppDelegate, SceneDelegate y macOS.
    /// Si el store compartido ya está abierto, acepta; si el arranque sigue, la guarda.
    nonisolated func recibirInvitacion(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            self.aplicarInvitacion(metadata)
        }
    }

    private func aplicarInvitacion(_ metadata: CKShare.Metadata) {
        guard ckContainer != nil else {
            invitacionPendiente = nil
            errorCarga = "iCloud desactivado"
            return
        }
        if modoLocal {
            errorCarga = "Para aceptar la invitación activa iCloud en Ajustes del sistema"
            return
        }
        guard listo, sharedStore != nil else {
            invitacionPendiente = metadata
            return
        }
        Task {
            do { try await self.aceptar(metadata) }
            catch { self.errorCarga = error.localizedDescription }
        }
    }

    /// Al terminar de abrir los stores, acepta la invitación que llegó en frío.
    private func aplicarInvitacionPendiente() {
        guard let metadata = invitacionPendiente else { return }
        invitacionPendiente = nil
        aplicarInvitacion(metadata)
    }

    /// Cuando el dueño comparte, el store avisa. Si este dispositivo eligió unirse, entra solo.
    private func observarCambiosRemotos(de contenedor: NSPersistentCloudKitContainer) {
        if let observadorRemoto { NotificationCenter.default.removeObserver(observadorRemoto) }
        observadorRemoto = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: contenedor.persistentStoreCoordinator,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                guard PersistenceController.decision == .unirme else { return }
                PersistenceController.shared.revisarTrasCompartir()
            }
        }
    }

    /// Nil si iCloud está apagado. Crear CKContainer sin entitlement cierra la app.
    var ckContainer: CKContainer? {
        guard Self.usarICloud else { return nil }
        return CKContainer(identifier: Self.containerID)
    }

    private static func errorSinICloud() -> NSError {
        NSError(domain: "Negocio", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "iCloud desactivado"
        ])
    }

    /// Sube el esquema a CloudKit Development. Los sqlite viven en una carpeta temporal y se borran al terminar.
    func subirEsquemaCloudKit() -> String {
        guard ckContainer != nil else { return "iCloud desactivado" }
        let carpeta = FileManager.default.temporaryDirectory
            .appendingPathComponent("esquema-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        do {
            try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
            let temporal = NSPersistentCloudKitContainer(name: "Negocio", managedObjectModel: Self.modelo)
            aplicarDescripciones(en: temporal, cloudKit: true, inMemory: false, carpetaForzada: carpeta)
            try temporal.initializeCloudKitSchema(options: [])
            return "Esquema subido a CloudKit."
        } catch {
            return "No se pudo subir el esquema: \(error.localizedDescription)"
        }
    }

    // MARK: - Demostración

    /// Abre un NSPersistentContainer en memoria, carga ejemplos y no toca el store real ni CloudKit.
    func entrarEnDemostracion() async -> Bool {
        let demo = NSPersistentContainer(name: "Negocio", managedObjectModel: Self.modelo)
        if let desc = demo.persistentStoreDescriptions.first {
            desc.url = URL(fileURLWithPath: "/dev/null")
        }
        let abrio: Bool = await withCheckedContinuation { continuacion in
            demo.loadPersistentStores { _, error in
                continuacion.resume(returning: error == nil)
            }
        }
        guard abrio else {
            errorCarga = "No se pudo abrir el modo demostración."
            return false
        }
        prepararContexto(demo.viewContext)
        contenedorDemo = demo
        contextoActivo = demo.viewContext
        enDemo = true
        mostrarEleccion = false
        DatosEjemplo.cargar(ctx: demo.viewContext)
        return true
    }

    /// Vuelve a los datos reales y pide el PIN. La demo no deja el negocio abierto.
    func salirDeDemostracion() {
        contextoActivo = container.viewContext
        enDemo = false
        contenedorDemo = nil
        Sesion.shared.bloqueado = true
        // Al entrar a demo se ocultó la elección. Si todavía no hay Empresa, vuelve esa pantalla.
        mostrarEleccion = empresa(en: container.viewContext, crear: false) == nil && Self.decision != .crear
    }
}

// MARK: - Usuario actual (para la bitácora)

enum UsuarioActual {
    private static let key = "usuarioActualNombre"
    static var nombre: String {
        get { UserDefaults.standard.string(forKey: key) ?? "Sin nombre" }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
