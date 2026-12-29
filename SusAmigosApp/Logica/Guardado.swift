//
//  Guardado.swift
//  Un solo camino para escribir: si falla, se deshace la operación completa y se avisa.
//  Nunca se dice "guardado" si no se guardó.
//

import CoreData
import Observation
import SwiftUI
import os

enum Guardado {
    private static let log = Logger(subsystem: "com.Jose.SusAmigosApp", category: "guardado")

    /// Guarda o deshace. Al fallar, el contexto queda como estaba antes de la operación.
    static func guardar(_ ctx: NSManagedObjectContext) throws {
        guard ctx.hasChanges else { return }
        // Sin una base abierta, save() lanza una excepción que cerraría la app.
        guard let coordinador = ctx.persistentStoreCoordinator, !coordinador.persistentStores.isEmpty else {
            ctx.rollback()
            throw NSError(domain: "Guardado", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "La base de datos no está abierta. Cierra la app y vuelve a abrirla."
            ])
        }
        Versionado.sellar(ctx)
        do {
            try ctx.save()
        } catch {
            log.error("No se guardó: \(error.localizedDescription, privacy: .public)")
            ctx.rollback()
            throw error
        }
    }

    /// Para acciones sin formulario (cancelar, desactivar…). Si falla, sale un aviso en pantalla.
    @discardableResult
    static func intentar(_ ctx: NSManagedObjectContext) -> Bool {
        do {
            try guardar(ctx)
            return true
        } catch {
            AvisoError.shared.texto = error.localizedDescription
            return false
        }
    }
}

/// Error de guardado para toda la app. ContentView lo muestra.
@Observable
final class AvisoError {
    static let shared = AvisoError()
    var texto: String?
}

extension View {
    /// Alerta de "No se pudo guardar". El formulario sigue abierto con lo capturado.
    func alertaGuardado(_ error: Binding<String?>) -> some View {
        alert("No se pudo guardar", isPresented: Binding(
            get: { error.wrappedValue != nil },
            set: { if !$0 { error.wrappedValue = nil } }
        )) {
            Button("Aceptar") { error.wrappedValue = nil }
        } message: {
            Text("Lo que escribiste sigue aquí. Inténtalo otra vez.\n\n\(error.wrappedValue ?? "")")
        }
    }
}
