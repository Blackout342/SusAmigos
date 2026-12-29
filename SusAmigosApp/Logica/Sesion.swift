//
//  Sesion.swift
//  Si la app está bloqueada (pide PIN) y cuándo se dejó de usar.
//

import Foundation
import Observation

@Observable
final class Sesion {
    static let shared = Sesion()

    /// Al abrir la app siempre empieza bloqueada.
    var bloqueado = true
    private var salioEn: Date?
    /// La persona tocó Bloquear: no se le pide la cara en ese mismo instante.
    var bloqueoAMano = false

    static func bloquear(cambiarUsuario: Bool = false) {
        if cambiarUsuario { Perfiles.cerrarSesion() }
        shared.bloqueoAMano = true
        shared.bloqueado = true
    }

    static func desbloquear() { shared.bloqueado = false }

    /// La app dejó de estar al frente.
    static func salio() { shared.salioEn = Date() }

    /// La app volvió: si pasó más tiempo del permitido, se bloquea. En demo no pide PIN.
    static func volvio() {
        defer { shared.salioEn = nil }
        if PersistenceController.shared.enDemo { return }
        let minutos = UserDefaults.standard.object(forKey: "minutosBloqueo") as? Int ?? 5
        guard minutos > 0, let salio = shared.salioEn else { return }
        if Date().timeIntervalSince(salio) > Double(minutos * 60) { shared.bloqueado = true }
    }
}

/// Sección abierta (sidebar en Mac/iPad, rueda en iPhone). Permite saltar de una pantalla a otra,
/// por ejemplo de la tarjeta "Por cobrar" a Clientes.
@Observable
final class Navegacion {
    static let shared = Navegacion()
    var seccion: Seccion = .inicio
    /// Abrir el cierre del día (al tocar la notificación).
    var mostrarCierre = false
    /// Atajos de teclado: la pantalla correspondiente abre la hoja al ver la bandera.
    var abrirNuevaVenta = false
    var abrirNuevaCompra = false
    var buscarPendiente = false
    /// El atajo de Siri abre el manual aunque la app esté en el PIN.
    var abrirManual = false
    var temaManual: String? = nil

    static func ir(_ s: Seccion) { shared.seccion = s }
}
