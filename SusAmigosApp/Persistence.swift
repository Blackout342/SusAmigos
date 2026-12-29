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

/// Un negocio con datos encontrado en la base, para que la persona reconozca cuál es cuál.
struct NegocioDetectado: Identifiable {
    let id: NSManagedObjectID
    let nombre: String
    let creado: Date?
    let contactos: Int
    let ventas: Int
    let compras: Int
    let ultimo: Date?
    let equipos: String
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
    private static let claveNube = "icloudAutorizado"
    nonisolated private static let archivoCompartido = "compartido.sqlite"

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
    /// La base no abrió. Mientras tenga texto no se deja capturar.
    var fallaApertura: String?
    /// Se está cambiando de base (demo o reconexión): las pantallas se quitan antes de cambiar el contexto.
    var cambiandoBase = false
    /// Más de un negocio con datos en la misma cuenta. Mientras no se elija, no se captura.
    var negociosSeparados: [NegocioDetectado] = []
    /// Este equipo tenía un negocio y ya no está: se cerró sesión, se cambió de cuenta o se dañó la base.
    var faltaNegocio = false
    /// El dueño retiró el acceso, o dejó de compartir.
    var perdioAcceso = false
    /// Ya hay iCloud, pero este equipo tiene datos y nadie ha dicho que son los buenos.
    var faltaAutorizarNube = false
    /// La app abrió sin iCloud y ya volvió a haber cuenta.
    var puedeReconectar = false
    @ObservationIgnored private var observadorCuenta: NSObjectProtocol?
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
        } else if Self.modelo.entities.isEmpty {
            fallaApertura = "La app está incompleta. Vuelve a instalarla; tus datos siguen en el equipo."
        } else {
            // La cuenta de iCloud se consulta antes de elegir el store.
            observarCuenta()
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
        // La primera vez no se sube nada solo: lo que hay en este equipo podría ser de prueba.
        faltaAutorizarNube = false
        if !UserDefaults.standard.bool(forKey: Self.claveNube) {
            if FileManager.default.fileExists(atPath: Self.urlPrivada.path) {
                faltaAutorizarNube = true
                modoLocal = true
                aplicarDescripciones(en: container, cloudKit: false, inMemory: false)
                cargar(container, cloudKit: false, puedeReintentar: false)
                return
            }
            UserDefaults.standard.set(true, forKey: Self.claveNube)
        }
        let status = await Self.consultarCuenta()
        // El vigía de 12 s ya abrió el store local: no vuelvas a cargar CloudKit.
        guard !listo, !reintentoEnCurso else { return }
        estadoCuenta = status
        // Sin red, o si iCloud tarda, se abre igual: los datos ya están en el equipo y se sincronizan después.
        if status != .noAccount && status != .restricted {
            Task { await self.cargarNombreCuenta() }
            aplicarDescripciones(en: container, cloudKit: true, inMemory: false)
            cargar(container, cloudKit: true, puedeReintentar: true)
        } else {
            modoLocal = true
            aplicarDescripciones(en: container, cloudKit: false, inMemory: false)
            cargar(container, cloudKit: false, puedeReintentar: false)
        }
    }

    nonisolated private static var urlPrivada: URL {
        NSPersistentCloudKitContainer.defaultDirectoryURL().appendingPathComponent("privado.sqlite")
    }

    /// La persona confirmó que los datos de este equipo son los del negocio: se copian y empiezan a subir.
    func autorizarNube() async throws {
        try Respaldo.copiaPrevia("Antes de iCloud", ctx: container.viewContext)
        UserDefaults.standard.set(true, forKey: Self.claveNube)
        await reabrir()
    }

    /// Una versión nueva va a convertir la base: antes se guarda como estaba, por si hubiera que regresar.
    private func copiarAntesDeActualizar(_ descripciones: [NSPersistentStoreDescription]) {
        let gestor = FileManager.default
        for d in descripciones {
            guard let url = d.url, url.path != "/dev/null", gestor.fileExists(atPath: url.path),
                  let datos = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url),
                  !Self.modelo.isConfiguration(withName: nil, compatibleWithStoreMetadata: datos) else { continue }
            let carpeta = url.deletingLastPathComponent().appendingPathComponent("AntesDeActualizar", isDirectory: true)
            try? gestor.createDirectory(at: carpeta, withIntermediateDirectories: true)
            // La base todavía está cerrada: se copian sus archivos tal cual, incluidas las fotos.
            let soporte = ".\(url.deletingPathExtension().lastPathComponent)_SUPPORT"
            for nombre in [url.lastPathComponent, url.lastPathComponent + "-wal", url.lastPathComponent + "-shm", soporte] {
                let origen = url.deletingLastPathComponent().appendingPathComponent(nombre)
                let destino = carpeta.appendingPathComponent("\(Date.now.claveDia) \(nombre)")
                guard gestor.fileExists(atPath: origen.path), !gestor.fileExists(atPath: destino.path) else { continue }
                do { try gestor.copyItem(at: origen, to: destino) }
                catch { errorCarga = "No se pudo copiar la base antes de actualizar: \(error.localizedDescription)" }
            }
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
        // Un invitado conserva su negocio aunque hoy no haya iCloud: su copia ya está en el disco.
        let urlCompartida = carpeta.appendingPathComponent(Self.archivoCompartido)
        let yaEraInvitado = !inMemory && carpetaForzada == nil && FileManager.default.fileExists(atPath: urlCompartida.path)
        if conNube || yaEraInvitado {
            let compartida = NSPersistentStoreDescription(url: urlCompartida)
            compartida.configuration = "Default"
            Self.configure(compartida)
            if conNube {
                let opts = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.containerID)
                opts.databaseScope = .shared
                compartida.cloudKitContainerOptions = opts
            }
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
        if !enMemoria { copiarAntesDeActualizar(contenedor.persistentStoreDescriptions) }
        contenedor.loadPersistentStores { desc, error in
            let url = desc.url
            let compartido = url?.lastPathComponent == Self.archivoCompartido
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
                // Nunca se entra a capturar sin base: lo escrito no se guardaría.
                errorCarga = fallo.localizedDescription
                soltarStoresCargados()
                fallaApertura = "\(fallo.localizedDescription) (\(fallo.code))"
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
            if esInvitado { Self.decision = .unirme } else if Self.decision == .pendiente { Self.decision = .crear }
            vincularHuerfanos()
            mostrarEleccion = false
            faltaNegocio = false
            negociosSeparados = Self.detectarNegocios(ctx: container.viewContext, en: privateStore)
        } else if Self.decision == .crear, RespaldoAutomatico.registrosAntes() > 0 {
            // Aquí había un negocio. No se presenta una base vacía como si fuera la misma.
            faltaNegocio = true
            mostrarEleccion = true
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
        if faltaNegocio { Respaldo.apartarAnteriores() }
        faltaNegocio = false
        perdioAcceso = false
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
        let hay = empresa(en: container.viewContext, crear: false) != nil
        if hay { faltaNegocio = false; perdioAcceso = false }
        mostrarEleccion = !hay && (Self.decision != .crear || faltaNegocio)
        if hay, Self.decision != .crear { Self.decision = esInvitado ? .unirme : .crear }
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
        do { try Guardado.guardar(ctx) } catch { return nil }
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
        // Crear la Empresa guarda el contexto; un objeto ya guardado no se puede reasignar (cierra la app).
        if object.objectID.isTemporaryID, let store = empresa.objectID.persistentStore,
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
        var cambios = Self.unificarEmpresas(ctx: ctx, en: privateStore)
        for nombre in ["Contacto", "Venta", "Compra", "Abono", "Gasto", "Bitacora", "Usuario", "FondoCaja", "Equipo"] {
            let r = NSFetchRequest<NSManagedObject>(entityName: nombre)
            r.predicate = NSPredicate(format: "empresa == nil")
            if let privado = privateStore { r.affectedStores = [privado] }
            for obj in (try? ctx.fetch(r)) ?? [] {
                obj.setValue(empresa, forKey: "empresa")
                cambios = true
            }
        }
        if cambios { Guardado.intentar(ctx) }
    }

    private static let conDatos = ["contactos", "ventas", "compras", "abonos", "gastos"]

    private static func tieneDatos(_ e: Empresa) -> Bool {
        conDatos.contains { ((e.value(forKey: $0) as? NSSet)?.count ?? 0) > 0 }
    }

    private static func empresas(_ ctx: NSManagedObjectContext, en store: NSPersistentStore?) -> [Empresa] {
        let pedido = Empresa.fetchRequest()
        pedido.sortDescriptors = [NSSortDescriptor(key: "creadoEn", ascending: true)]
        if let store { pedido.affectedStores = [store] }
        return (try? ctx.fetch(pedido)) ?? []
    }

    /// Dos equipos con la misma cuenta pudieron crear el negocio antes de sincronizar.
    /// Se une solo si a lo más uno tiene datos. Con dos negocios de verdad decide la persona.
    static func unificarEmpresas(ctx: NSManagedObjectContext, en store: NSPersistentStore?) -> Bool {
        let todas = empresas(ctx, en: store)
        let llenas = todas.filter { tieneDatos($0) }
        guard todas.count > 1, llenas.count <= 1, let principal = llenas.first ?? todas.first else { return false }
        for repetida in todas where repetida != principal { pasar(repetida, a: principal, ctx: ctx) }
        return true
    }

    private static func pasar(_ repetida: Empresa, a principal: Empresa, ctx: NSManagedObjectContext) {
        for (nombre, relacion) in repetida.entity.relationshipsByName where relacion.isToMany {
            for objeto in (repetida.value(forKey: nombre) as? Set<NSManagedObject>) ?? [] {
                objeto.setValue(principal, forKey: "empresa")
            }
        }
        for campo in repetida.entity.attributesByName.keys where principal.value(forKey: campo) == nil {
            principal.setValue(repetida.value(forKey: campo), forKey: campo)
        }
        ctx.delete(repetida)
    }

    /// Los negocios con datos, si hay más de uno. Vacío: todo normal.
    static func detectarNegocios(ctx: NSManagedObjectContext, en store: NSPersistentStore?) -> [NegocioDetectado] {
        let llenas = empresas(ctx, en: store).filter { tieneDatos($0) }
        guard llenas.count > 1 else { return [] }
        return llenas.map { e in
            let ventas = (e.ventas as? Set<Venta>) ?? [], compras = (e.compras as? Set<Compra>) ?? []
            return NegocioDetectado(id: e.objectID, nombre: e.nombre ?? nombreNegocio, creado: e.creadoEn,
                                    contactos: e.contactos?.count ?? 0, ventas: ventas.count, compras: compras.count,
                                    ultimo: (ventas.compactMap(\.fecha) + compras.compactMap(\.fecha)).max(),
                                    equipos: ((e.equipos as? Set<Equipo>) ?? []).compactMap(\.nombre).sorted().joined(separator: ", "))
        }
    }

    /// Aparta los demás negocios en un respaldo cada uno y los quita de la base. Si una copia falla, no quita nada.
    static func dejarSolo(_ elegida: Empresa, ctx: NSManagedObjectContext, en store: NSPersistentStore?,
                          copiar: (Empresa) throws -> Void) throws {
        let otras = empresas(ctx, en: store).filter { $0 != elegida }
        for e in otras { try copiar(e) }
        for e in otras {
            for (nombre, relacion) in e.entity.relationshipsByName where relacion.isToMany {
                for objeto in (e.value(forKey: nombre) as? Set<NSManagedObject>) ?? [] { ctx.delete(objeto) }
            }
            ctx.delete(e)
        }
        try Guardado.guardar(ctx)
    }

    func quedarse(con id: NSManagedObjectID) throws {
        let ctx = container.viewContext
        guard let e = try ctx.existingObject(with: id) as? Empresa else { return }
        try Self.dejarSolo(e, ctx: ctx, en: privateStore) { otra in
            try Respaldo.copiaPrevia("Negocio apartado", ctx: ctx, soloDe: otra)
        }
        negociosSeparados = []
    }

    func unirNegocios() throws {
        let ctx = container.viewContext
        for n in negociosSeparados { try Respaldo.copiaPrevia("Antes de unir", ctx: ctx, soloDe: ctx.existingObject(with: n.id) as? Empresa) }
        let todas = Self.empresas(ctx, en: privateStore)
        guard let principal = todas.first else { return }
        for e in todas.dropFirst() { Self.pasar(e, a: principal, ctx: ctx) }
        try Guardado.guardar(ctx)
        negociosSeparados = []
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
        if modoLocal, listo {
            // Se conserva: al reconectar iCloud se acepta sola.
            invitacionPendiente = metadata
            errorCarga = "Para aceptar la invitación activa iCloud en Ajustes del sistema"
            AvisoError.shared.texto = "Recibimos la invitación. Activa iCloud en los Ajustes del equipo y vuelve a abrir la app para entrar al negocio."
            return
        }
        guard listo, sharedStore != nil else {
            invitacionPendiente = metadata
            return
        }
        Task {
            do { try await self.aceptar(metadata) }
            catch {
                self.errorCarga = Sincronizacion.mensaje(error)
                AvisoError.shared.texto = Sincronizacion.mensaje(error)
            }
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
            MainActor.assumeIsolated { PersistenceController.shared.programarRevisionRemota() }
        }
    }

    @ObservationIgnored private var revisionRemota: Task<Void, Never>?

    /// Llegaron cambios de iCloud. Se espera un momento para revisar el lote completo una sola vez.
    private func programarRevisionRemota() {
        // El negocio llegó de otro equipo: entra solo, sin crear otro.
        if mostrarEleccion { revisarTrasCompartir() }
        revisionRemota?.cancel()
        revisionRemota = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, listo, !enDemo else { return }
            let ctx = container.viewContext
            if empresa(en: ctx, crear: false) == nil {
                // El dueño retiró el acceso, o se cerró la sesión: no se enseña una app vacía.
                perdioAcceso = Self.decision == .unirme
                faltaNegocio = Self.decision == .crear
                mostrarEleccion = true
                return
            }
            if Self.unificarEmpresas(ctx: ctx, en: privateStore) { Guardado.intentar(ctx) }
            negociosSeparados = Self.detectarNegocios(ctx: ctx, en: privateStore)
            if negociosSeparados.isEmpty { Integridad.shared.programar() }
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

    // MARK: - Reabrir

    /// Cierra la base y la vuelve a abrir, por ejemplo tras un error o cuando regresa iCloud.
    func reabrir() async {
        guard !cambiandoBase else { return }
        cambiandoBase = true
        // Las pantallas sueltan sus datos antes de cerrar la base.
        try? await Task.sleep(for: .milliseconds(400))
        if let observadorRemoto { NotificationCenter.default.removeObserver(observadorRemoto) }
        observadorRemoto = nil
        let coordinador = container.persistentStoreCoordinator
        for store in coordinador.persistentStores { try? coordinador.remove(store) }
        soltarStoresCargados()
        listo = false
        reintentoEnCurso = false
        modoLocal = false
        puedeReconectar = false
        errorCarga = nil
        fallaApertura = nil
        let nuevo = NSPersistentCloudKitContainer(name: "Negocio", managedObjectModel: Self.modelo)
        container = nuevo
        contextoActivo = nuevo.viewContext
        cambiandoBase = false
        vigilarArranque()
        await preparar()
    }

    /// Mira si ya hay iCloud. Si la app abrió sin él, ofrece reconectar.
    func revisarICloud() async {
        guard Self.usarICloud, !enMemoria else { return }
        estadoCuenta = await Self.consultarCuenta()
        puedeReconectar = listo && modoLocal && estadoCuenta == .available
    }

    /// Alguien cerró sesión o cambió de cuenta en el equipo: primero una copia, luego se revisa.
    private func observarCuenta() {
        guard Self.usarICloud else { return }
        observadorCuenta = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in
                RespaldoAutomatico.shared.hacer()
                await PersistenceController.shared.revisarICloud()
            }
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
        // Primero se quitan las pantallas y después se cambia la base. Hacerlo junto cerraba la app en Mac.
        cambiandoBase = true
        try? await Task.sleep(for: .milliseconds(400))
        contenedorDemo = demo
        contextoActivo = demo.viewContext
        enDemo = true
        mostrarEleccion = false
        _ = empresa(en: demo.viewContext, crear: true)
        DatosEjemplo.cargar(ctx: demo.viewContext)
        Navegacion.shared.seccion = .inicio
        cambiandoBase = false
        return true
    }

    /// Vuelve a los datos reales y pide el PIN. La demo no deja el negocio abierto.
    func salirDeDemostracion() async {
        guard enDemo, !cambiandoBase else { return }
        cambiandoBase = true
        try? await Task.sleep(for: .milliseconds(400))
        defer { cambiandoBase = false }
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
