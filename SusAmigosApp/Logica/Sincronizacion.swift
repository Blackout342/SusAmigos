//
//  Sincronizacion.swift
//  Trabajo SIN internet.
//
//  Cómo funciona: todo se guarda primero en la base del propio teléfono/Mac (Core Data).
//  Con internet, iCloud sube los cambios solo; sin internet se quedan guardados en el equipo
//  y se suben automáticamente en cuanto vuelve la conexión. Nunca se pierde una venta por
//  falta de señal.
//
//  Además, mientras haya cambios sin subir, se guarda un respaldo extra en un archivo
//  ("pendientes-sin-subir.json") que se puede compartir o restaurar desde Ajustes → Respaldo.
//

import Foundation
import CloudKit
import CoreData
import Network
import Observation

@Observable
final class Sincronizacion {
    static let shared = Sincronizacion()

    enum Estado: Equatable {
        case soloEsteEquipo          // iCloud apagado
        case sinInternet(Int)        // registros guardados en el equipo esperando subir
        case subiendo
        case alDia
        case error(String)
    }

    private(set) var enLinea = true
    private(set) var subiendo = false
    private(set) var pendientes = 0
    private(set) var ultimaSubida: Date?
    private(set) var ultimoError: String?
    private(set) var ultimoRespaldoPendientes: Date?

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var observadores: [NSObjectProtocol] = []
    @ObservationIgnored private var respaldoProgramado: Task<Void, Never>?
    private static let claveSubida = "ultimaSubidaICloud"

    var estado: Estado {
        guard PersistenceController.usarICloud, !PersistenceController.shared.modoLocal, !PersistenceController.shared.enDemo else { return .soloEsteEquipo }
        if !enLinea { return .sinInternet(pendientes) }
        if let ultimoError { return .error(ultimoError) }
        if subiendo || pendientes > 0 { return .subiendo }
        return .alDia
    }

    private init() {
        let t = UserDefaults.standard.double(forKey: Self.claveSubida)
        ultimaSubida = t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Errores de iCloud en palabras de todos los días.
    static func mensaje(_ error: Error) -> String {
        switch (error as? CKError)?.code {
        case .quotaExceeded: "El iCloud del dueño está lleno. Libera espacio o compra más; mientras, todo queda en este equipo."
        case .notAuthenticated: "Inicia sesión en iCloud en los Ajustes del equipo."
        case .networkUnavailable, .networkFailure: "Sin internet. Se sube solo cuando vuelva."
        case .serviceUnavailable, .requestRateLimited, .zoneBusy: "iCloud está ocupado. Se vuelve a intentar solo."
        case .permissionFailure, .participantMayNeedVerification: "Este Apple ID no tiene permiso. Pide al dueño que te invite otra vez."
        case .partialFailure: "Algunos cambios siguen pendientes de subir. Se vuelve a intentar solo."
        default: error.localizedDescription
        }
    }

    /// Se llama una vez al abrir la app.
    func iniciar() {
        guard observadores.isEmpty else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.enLinea != ok else { return }
                self.enLinea = ok
                if ok { self.ultimoError = nil }
                self.recalcular()
            }
        }
        monitor.start(queue: DispatchQueue(label: "conexion"))

        let nc = NotificationCenter.default
        // Eventos de iCloud: cuándo empieza / termina de subir.
        observadores.append(nc.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                           object: nil, queue: .main) { [weak self] n in
            guard let ev = n.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event, ev.type == .export else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                if ev.endDate == nil {
                    self.subiendo = true
                } else {
                    self.subiendo = false
                    if ev.succeeded {
                        self.ultimaSubida = ev.endDate
                        UserDefaults.standard.set(ev.endDate?.timeIntervalSince1970, forKey: Self.claveSubida)
                        self.ultimoError = nil
                    } else if let e = ev.error {
                        self.ultimoError = Self.mensaje(e)
                    }
                    self.recalcular()
                }
            }
        })
        // Cada vez que se guarda algo: recalcula pendientes y programa el respaldo extra.
        observadores.append(nc.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.recalcular() }
        })
        recalcular()
    }

    /// Registros creados o modificados después de la última subida a iCloud.
    func recalcular() {
        guard PersistenceController.usarICloud, !PersistenceController.shared.modoLocal, !PersistenceController.shared.enDemo else { pendientes = 0; return }
        let ctx = PersistenceController.shared.container.viewContext
        let desde = (ultimaSubida ?? .distantPast) as NSDate
        let equipo = Dispositivo.etiqueta
        var n = 0
        for entidad in ["Venta", "Compra", "Abono", "Gasto", "Contacto"] {
            let r = NSFetchRequest<NSManagedObject>(entityName: entidad)
            // Solo lo de este equipo: lo que llegó de otros ya está en iCloud.
            r.predicate = NSPredicate(
                format: "(creadoEn > %@ AND creadoEnDispositivo == %@) OR (modificadoEn > %@ AND modificadoEnDispositivo == %@)",
                desde, equipo, desde, equipo)
            if entidad == "Contacto" {
                r.predicate = NSPredicate(format: "creadoEn > %@ AND creadoPor == %@", desde, UsuarioActual.nombre)
            }
            n += (try? ctx.count(for: r)) ?? 0
        }
        pendientes = n
        if n > 0 {
            programarRespaldoPendientes()
        } else if ultimaSubida != nil, let url = Self.archivoPendientes {
            try? FileManager.default.removeItem(at: url)   // ya se subió todo
        }
    }

    // MARK: - Respaldo extra de lo que falta por subir

    static var archivoPendientes: URL? {
        Respaldo.carpeta?.appendingPathComponent("pendientes-sin-subir.json")
    }

    /// Espera unos segundos (por si se guardan varias cosas seguidas) y escribe el archivo.
    private func programarRespaldoPendientes() {
        respaldoProgramado?.cancel()
        respaldoProgramado = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, let url = Self.archivoPendientes else { return }
            let ctx = PersistenceController.shared.container.viewContext
            if let data = try? Respaldo.exportar(ctx: ctx, desde: self.ultimaSubida) {
                try? data.write(to: url, options: .atomic)
                self.ultimoRespaldoPendientes = .now
            }
        }
    }
}
