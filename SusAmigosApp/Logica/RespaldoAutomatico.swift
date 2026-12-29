//
//  RespaldoAutomatico.swift
//  Dos copias solas: una en el equipo y otra en la carpeta que elija la persona (iCloud Drive o USB).
//  Se hace al abrir, al salir, al cambiar de día y cada 4 horas si hubo cambios.
//

import CoreData
import Foundation
import Observation

@Observable
final class RespaldoAutomatico {
    static let shared = RespaldoAutomatico()

    private static let claveCarpeta = "carpetaRespaldoExterna"
    private static let claveFecha = "ultimoRespaldoExterno"
    static let claveConteo = "conteoUltimoRespaldo"
    static let cadaCuanto: TimeInterval = 4 * 3600

    /// Nombre de la carpeta elegida, para mostrarla. nil: todavía no se elige.
    private(set) var carpeta: String?
    private(set) var ultimoExterno: Date?
    /// Lo que hay que resolver, en palabras simples.
    private(set) var problema: String?

    @ObservationIgnored private var hayCambios = false
    @ObservationIgnored private var observadores: [NSObjectProtocol] = []
    @ObservationIgnored private var programado: Task<Void, Never>?

    private init() {
        let t = UserDefaults.standard.double(forKey: Self.claveFecha)
        ultimoExterno = t > 0 ? Date(timeIntervalSince1970: t) : nil
        carpeta = UserDefaults.standard.string(forKey: Self.claveCarpeta + "Nombre")
    }

    /// Se llama cada vez que abre la base. La copia del día se hace antes de tocar datos viejos.
    func iniciar() {
        hacer()
        guard observadores.isEmpty else { return }
        let nc = NotificationCenter.default
        observadores.append(nc.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: .main) { [weak self] n in
            let quien = (n.object as? NSManagedObjectContext).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                // Las pruebas y la demostración guardan en otros contextos: no cuentan.
                guard let self, quien == ObjectIdentifier(PersistenceController.shared.container.viewContext) else { return }
                self.hayCambios = true
                let ultimo = UserDefaults.standard.double(forKey: "ultimoRespaldo")
                guard Date().timeIntervalSince1970 - ultimo > Self.cadaCuanto else { return }
                self.programar()
            }
        })
        observadores.append(nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.programar() }
        })
    }

    /// La app pasó a segundo plano.
    func alSalir() { if hayCambios { hacer() } }

    private func programar() {
        programado?.cancel()
        programado = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.hacer()
        }
    }

    /// Hace las dos copias ahora. Regresa true si no hubo ningún problema.
    @discardableResult
    func hacer() -> Bool {
        let p = PersistenceController.shared
        guard p.listo, !p.enDemo, let local = Respaldo.carpeta else { return false }
        do {
            let data = try Respaldo.exportar(ctx: p.container.viewContext)
            let registros = try Respaldo.validar(data)
            let antes = Self.registrosAntes()
            guard registros > 0 else {   // base nueva: no hay nada que copiar
                guard antes > 0 else { return true }
                problema = "La base abrió vacía, pero este equipo tiene un respaldo con \(antes) registros. Recupéralo en Ajustes → Respaldo."
                return false
            }
            // La app no borra: si de pronto hay muchos menos, algo pasó. No se pisa la copia buena.
            if Self.sospechoso(antes: antes, ahora: registros) {
                try data.write(to: local.appendingPathComponent("Incompleto \(Date.now.claveDia).json"), options: .atomic)
                problema = "La base tiene menos registros que el último respaldo (\(registros) de \(antes)). La copia anterior se conservó."
                return false
            }
            try Respaldo.escribir(data, en: local.appendingPathComponent(Respaldo.nombreArchivo()))
            Respaldo.limpiar(local, prefijo: "Respaldo ", conservar: 15)
            Respaldo.limpiar(local, prefijo: "Incompleto ", conservar: 5)
            UserDefaults.standard.set(registros, forKey: Self.claveConteo)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "ultimoRespaldo")
            hayCambios = false
            guard UserDefaults.standard.data(forKey: Self.claveCarpeta) != nil else { problema = nil; return true }
            try copiarAfuera(data)
            problema = nil
            return true
        } catch {
            problema = error.localizedDescription
            return false
        }
    }

    /// La versión anterior no guardaba el conteo: entonces se cuenta su última copia, para no pisarla con una base vacía.
    static func registrosAntes(en ultimo: URL? = Respaldo.ultimo) -> Int {
        let guardado = UserDefaults.standard.integer(forKey: claveConteo)
        if guardado > 0 { return guardado }
        guard let ultimo, let data = try? Data(contentsOf: ultimo) else { return 0 }
        return (try? Respaldo.validar(data)) ?? 0
    }

    static func sospechoso(antes: Int, ahora: Int) -> Bool { antes >= 5 && ahora < antes * 8 / 10 }

    /// Guarda el permiso de la carpeta y hace la primera copia completa.
    func elegir(_ url: URL) {
        let acceso = url.startAccessingSecurityScopedResource()
        defer { if acceso { url.stopAccessingSecurityScopedResource() } }
        do {
            try guardarPermiso(url)
            hacer()
        } catch {
            problema = "No se pudo usar esa carpeta: \(error.localizedDescription)"
        }
    }

    private func guardarPermiso(_ url: URL) throws {
        #if os(macOS)
        let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
        UserDefaults.standard.set(data, forKey: Self.claveCarpeta)
        UserDefaults.standard.set(url.lastPathComponent, forKey: Self.claveCarpeta + "Nombre")
        carpeta = url.lastPathComponent
    }

    private func copiarAfuera(_ data: Data) throws {
        guard let permiso = UserDefaults.standard.data(forKey: Self.claveCarpeta) else { return }
        let perdida = NSError(domain: "Respaldo", code: 5, userInfo: [
            NSLocalizedDescriptionKey: "No encuentro la carpeta de respaldo “\(carpeta ?? "")”. Elige otra en Ajustes → Respaldo."
        ])
        var vencido = false
        #if os(macOS)
        let resuelta = try? URL(resolvingBookmarkData: permiso, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &vencido)
        #else
        let resuelta = try? URL(resolvingBookmarkData: permiso, options: [], relativeTo: nil, bookmarkDataIsStale: &vencido)
        #endif
        guard let url = resuelta else { throw perdida }
        let acceso = url.startAccessingSecurityScopedResource()
        defer { if acceso { url.stopAccessingSecurityScopedResource() } }
        // El permiso sigue a la carpeta aunque la manden a la papelera: eso cuenta como borrada.
        guard (try? url.checkResourceIsReachable()) == true, !url.path.contains("/.Trash") else { throw perdida }
        if vencido { try? guardarPermiso(url) }
        try Self.copiar(data, a: url, equipo: Dispositivo.nombre)
        ultimoExterno = .now
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.claveFecha)
    }

    /// Un archivo por equipo y por día, para que dos equipos no se pisen en la misma carpeta.
    static func copiar(_ data: Data, a carpeta: URL, equipo: String, dia: Date = .now) throws {
        let limpio = String(equipo.map { $0.isLetter || $0.isNumber || $0 == " " ? $0 : Character("-") })
        let prefijo = "Sus Amigos \(limpio) "
        try Respaldo.escribir(data, en: carpeta.appendingPathComponent("\(prefijo)\(dia.claveDia).json"))
        Respaldo.limpiar(carpeta, prefijo: prefijo, conservar: 30)
    }

    /// Aviso para Inicio, o nil si todo está bien.
    var aviso: (titulo: String, detalle: String)? {
        if let problema { return ("Revisa el respaldo", problema) }
        if carpeta == nil { return ("Falta la copia fuera del equipo", "Elige una carpeta de iCloud Drive o una USB en Ajustes → Respaldo.") }
        if let u = ultimoExterno, Date().timeIntervalSince(u) > 2 * 86_400 {
            return ("Respaldo atrasado", "La última copia fuera del equipo es del \(u.corta).")
        }
        return nil
    }
}
