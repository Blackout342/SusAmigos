//
//  PagosNota.swift
//  El pago escrito en una venta o compra es un Abono ligado a esa nota.
//  Caja y saldos siguen sumando Abonos: editarlo o cancelarlo no se cuenta dos veces.
//

import Foundation
import CoreData

/// Cómo quedó pagada la nota. En la lista, pendiente se muestra como "A crédito".
enum CobroNota {
    case pagada, parcial, pendiente

    var titulo: String {
        switch self {
        case .pagada: "Pagada"
        case .parcial: "Parcial"
        case .pendiente: "Pendiente"
        }
    }

    /// Texto del indicador en la lista de ventas.
    var enLista: String { self == .pendiente ? "A crédito" : titulo }

    static func de(pagado: Decimal, total: Decimal) -> CobroNota {
        if pagado <= 0 { return .pendiente }
        if pagado >= total { return .pagada }
        return .parcial
    }
}

enum PagosNota {
    /// Abonos activos de la nota: los ligados y, si la migración aún no corrió, los que dicen "Pago en nota folio X".
    static func activos(_ venta: Venta) -> [Abono] {
        unir((venta.pagos as? Set<Abono>) ?? [],
             Acciones.pagosDeNota(venta.cliente, texto: "Pago en nota folio \(venta.folioTexto)"))
    }

    static func activos(_ compra: Compra) -> [Abono] {
        unir((compra.pagos as? Set<Abono>) ?? [],
             Acciones.pagosDeNota(compra.proveedor, texto: "Pago en compra folio \(compra.folioTexto)"))
    }

    static func suma(_ abonos: [Abono]) -> Decimal {
        abonos.reduce(0) { $0 + $1.monto.valor }
    }

    static func forma(_ abonos: [Abono], respaldo: String?) -> FormaPago {
        FormaPago.leer(abonos.last?.formaPago ?? respaldo)
    }

    /// Deja la suma de los abonos activos igual a `monto`. No borra: si queda en cero, los cancela.
    /// `ligados`: los pagos que tenía la nota antes de editarla (vacío si es nueva).
    /// Devuelve la frase de bitácora cuando el pago cambió en una edición.
    @discardableResult
    static func aplicar(venta: Venta, ligados: [Abono], contacto: Contacto, monto: Decimal, forma: FormaPago,
                        fecha: Date, fechaAnterior: Date?, edicion: Bool, ctx: NSManagedObjectContext) -> String? {
        sincronizar(ligados, monto: monto, forma: forma, fecha: fecha, fechaAnterior: fechaAnterior,
                    contacto: contacto, folio: venta.folioTexto, direccion: "cobro",
                    edicion: edicion, ctx: ctx) { $0.venta = venta }
    }

    @discardableResult
    static func aplicar(compra: Compra, ligados: [Abono], contacto: Contacto, monto: Decimal, forma: FormaPago,
                        fecha: Date, fechaAnterior: Date?, edicion: Bool, ctx: NSManagedObjectContext) -> String? {
        sincronizar(ligados, monto: monto, forma: forma, fecha: fecha, fechaAnterior: fechaAnterior,
                    contacto: contacto, folio: compra.folioTexto, direccion: "pago",
                    edicion: edicion, ctx: ctx) { $0.compra = compra }
    }

    /// Cancela los abonos o los suelta para que sigan como abono a la cuenta.
    static func alCancelar(_ abonos: [Abono], folio: String, tambienPago: Bool, ctx: NSManagedObjectContext) {
        for a in abonos where a.estado != Estado.cancelada {
            if tambienPago {
                a.estado = Estado.cancelada
                a.modificadoPor = UsuarioActual.nombre
                a.modificadoEn = .now
                a.marcarEditadoAqui()
                Registro.anotar(ctx, accion: "canceló", entidad: "Abono", referencia: a.id,
                                detalle: "Pago de \(a.monto.valor.dinero) junto con la nota \(folio)")
            } else {
                a.venta = nil
                a.compra = nil
                a.notas = "Abono (antes nota \(folio))"
                a.modificadoPor = UsuarioActual.nombre
                a.modificadoEn = .now
                a.marcarEditadoAqui()
                Registro.anotar(ctx, accion: "editó", entidad: "Abono", referencia: a.id,
                                detalle: "El pago de \(a.monto.valor.dinero) de la nota \(folio) quedó como abono a la cuenta")
            }
        }
    }

    /// Una sola vez: liga los pagos viejos que solo se reconocían por el texto de la nota.
    static func migrarSiHaceFalta(ctx: NSManagedObjectContext) {
        let clave = "migracionPagosNota"
        guard !UserDefaults.standard.bool(forKey: clave) else { return }
        let pedido = Abono.fetchRequest()
        pedido.predicate = NSPredicate(format: "estado != %@", Estado.cancelada)
        for a in (try? ctx.fetch(pedido)) ?? [] {
            guard let notas = a.notas, let contacto = a.contacto else { continue }
            let folioTexto = folio(en: notas)
            guard let folioTexto else { continue }
            if a.direccion == "pago" {
                guard a.compra == nil, let c = buscarCompra(folioTexto, contacto: contacto, ctx: ctx) else { continue }
                a.compra = c
            } else {
                guard a.venta == nil, let v = buscarVenta(folioTexto, contacto: contacto, ctx: ctx) else { continue }
                a.venta = v
            }
        }
        // Solo se marca como hecha si de verdad se escribió; si no, se intenta al volver a abrir.
        do {
            try Guardado.guardar(ctx)
            UserDefaults.standard.set(true, forKey: clave)
        } catch {}
    }

    // MARK: - Privado

    private static func unir(_ ligados: Set<Abono>, _ porTexto: [Abono]) -> [Abono] {
        var vistos = Set<NSManagedObjectID>()
        var lista: [Abono] = []
        for a in ligados where a.estado != Estado.cancelada {
            if vistos.insert(a.objectID).inserted { lista.append(a) }
        }
        // El texto solo sirve para pagos viejos sin liga. Uno ligado a otra nota no se toca.
        for a in porTexto where a.estado != Estado.cancelada && a.venta == nil && a.compra == nil {
            if vistos.insert(a.objectID).inserted { lista.append(a) }
        }
        return lista.sorted { ($0.fecha ?? .distantPast) < ($1.fecha ?? .distantPast) }
    }

    private static func sincronizar(_ viejos: [Abono], monto: Decimal, forma: FormaPago, fecha: Date, fechaAnterior: Date?,
                                    contacto: Contacto, folio: String, direccion: String,
                                    edicion: Bool, ctx: NSManagedObjectContext,
                                    ligar: (Abono) -> Void) -> String? {
        let antesMonto = suma(viejos)
        let antesForma = FormaPago.leer(viejos.last?.formaPago)
        // Si la nota cambió de día, su pago se mueve con ella. Un pago con otra fecha se respeta.
        func moverFecha(_ a: Abono) {
            if a.fecha == nil || a.fecha == fechaAnterior { a.fecha = fecha }
        }
        // La bitácora guarda cada cancelación: así no revive al sincronizar.
        func anotarQuitado(_ a: Abono) {
            Registro.anotar(ctx, accion: "canceló", entidad: "Abono", referencia: a.id,
                            detalle: "Pago de \(a.monto.valor.dinero) quitado al editar la nota \(folio)")
        }
        // No se tocó el pago: se conservan todos los abonos (por ejemplo, mitad efectivo y mitad cheque).
        if edicion, !viejos.isEmpty, monto == antesMonto, forma == antesForma {
            for a in viejos {
                if a.contacto != contacto {
                    a.contacto = contacto
                    a.modificadoPor = UsuarioActual.nombre
                    a.modificadoEn = .now
                    a.marcarEditadoAqui()
                }
                moverFecha(a)
                ligar(a)
            }
            return nil
        }
        if monto <= 0 {
            for a in viejos {
                a.estado = Estado.cancelada
                a.modificadoPor = UsuarioActual.nombre
                a.modificadoEn = .now
                a.marcarEditadoAqui()
                anotarQuitado(a)
            }
        } else if viejos.isEmpty {
            let a = Abono(context: ctx)
            PersistenceController.shared.asignar(a)
            a.id = UUID()
            a.contacto = contacto
            a.monto = NSDecimalNumber(decimal: monto)
            a.direccion = direccion
            a.formaPago = forma.rawValue
            a.fecha = fecha
            a.notas = direccion == "pago" ? "Pago en compra folio \(folio)" : "Pago en nota folio \(folio)"
            a.estado = Estado.activa
            a.creadoPor = UsuarioActual.nombre
            a.creadoEn = .now
            a.marcarCreadoAqui()
            ligar(a)
            Registro.anotar(ctx, accion: "creó", entidad: "Abono", referencia: a.id,
                            detalle: "Pago al momento de \(contacto.nombre ?? ""): \(monto.dinero) \(forma.titulo.lowercased())")
        } else {
            let principal = viejos[0]
            let cambio = principal.monto.valor != monto
                || FormaPago.leer(principal.formaPago) != forma
                || principal.contacto != contacto
            principal.monto = NSDecimalNumber(decimal: monto)
            principal.formaPago = forma.rawValue
            principal.contacto = contacto
            moverFecha(principal)
            principal.direccion = direccion
            ligar(principal)
            if cambio {
                principal.estado = Estado.editada
                principal.modificadoPor = UsuarioActual.nombre
                principal.modificadoEn = .now
                principal.marcarEditadoAqui()
            }
            // El campo es un solo monto: los demás ligados se cancelan para no sumarlos otra vez.
            for extra in viejos.dropFirst() {
                extra.estado = Estado.cancelada
                extra.modificadoPor = UsuarioActual.nombre
                extra.modificadoEn = .now
                extra.marcarEditadoAqui()
                anotarQuitado(extra)
            }
        }
        guard edicion, antesMonto != monto || (monto > 0 && antesForma != forma) else { return nil }
        return "Cambió el pago de la nota \(folio): \(antesMonto.dinero) \(antesForma.titulo.lowercased()) → \(monto.dinero) \(forma.titulo.lowercased())"
    }

    /// "Pago en nota folio A-15" o el texto viejo de compras "Pago en compra folio A-15".
    private static func folio(en notas: String) -> String? {
        for prefijo in ["Pago en nota folio ", "Pago en compra folio "] where notas.hasPrefix(prefijo) {
            let resto = notas.dropFirst(prefijo.count).trimmingCharacters(in: .whitespaces)
            if !resto.isEmpty { return String(resto) }
        }
        return nil
    }

    private static func buscarVenta(_ folioTexto: String, contacto: Contacto, ctx: NSManagedObjectContext) -> Venta? {
        buscar(folioTexto, contacto: contacto, entidad: "Venta", ctx: ctx) as? Venta
    }

    private static func buscarCompra(_ folioTexto: String, contacto: Contacto, ctx: NSManagedObjectContext) -> Compra? {
        buscar(folioTexto, contacto: contacto, entidad: "Compra", ctx: ctx) as? Compra
    }

    private static func buscar(_ folioTexto: String, contacto: Contacto, entidad: String,
                               ctx: NSManagedObjectContext) -> NSManagedObject? {
        let ids = Folios.candidatos(folioTexto)
        guard !ids.isEmpty else { return nil }
        let pedido = NSFetchRequest<NSManagedObject>(entityName: entidad)
        let lado = entidad == "Venta" ? "cliente" : "proveedor"
        pedido.predicate = NSPredicate(format: "folio IN %@ AND \(lado) == %@",
                                       ids.map { NSNumber(value: $0) }, contacto)
        let lista = (try? ctx.fetch(pedido)) ?? []
        if entidad == "Venta" {
            return lista.compactMap { $0 as? Venta }.first { $0.folioTexto == folioTexto }
        }
        return lista.compactMap { $0 as? Compra }.first { $0.folioTexto == folioTexto }
    }
}
