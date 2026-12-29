//
//  PuertaIntent.swift
//  Siri solo lee el store real. Si la app está en demo o sin negocio, no contesta cifras.
//

import CoreData
import Foundation

nonisolated enum PuertaIntent {
    static let configurar = "Abre Sus Amigos para configurarla"
    static let espera = "Sus Amigos todavía se está abriendo."

    enum Resultado {
        case listo(NSManagedObjectContext)
        case configurar
        case espera
        case apagado
    }
    static let apagado = "Siri está apagado para este negocio. Se enciende en Ajustes, Seguridad."

    /// Espera a que el store real abra, con el mismo tope de 12 s del arranque.
    @MainActor
    static func contexto() async -> Resultado {
        let p = PersistenceController.shared
        guard Preferencia.bool(Pref.siri) else { return .apagado }
        if p.enDemo || PersistenceController.decision == .pendiente { return .configurar }
        if !p.listo {
            let abrio = await conTope(12, valorSiVence: false) {
                while true {
                    let listo = await MainActor.run { PersistenceController.shared.listo }
                    if listo { return true }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            if p.enDemo || PersistenceController.decision == .pendiente { return .configurar }
            if !abrio || !p.listo { return .espera }
        }
        return .listo(p.container.viewContext)
    }
}
