//
//  OperacionesNota.swift
//  Guardar y cancelar ventas y compras, junto con su pago, en una sola operación.
//  Los formularios solo capturan; aquí está la regla del negocio y es lo que cubren las pruebas.
//

import CoreData
import Foundation

/// Lo que trae el formulario de una venta o una compra.
struct DatosNota {
    var contacto: Contacto
    var fecha: Date
    var renglones: [RenglonBorrador]
    var notas: String
    var pago: Decimal
    var forma: FormaPago
    /// Versión de la nota cuando se abrió el formulario. nil: no se comprueba.
    var versionLeida: Int64? = nil

    var total: Decimal { renglones.reduce(0) { $0 + $1.importe } }
}

/// Una nota va de activa a editada las veces que haga falta, y de cualquiera de las dos a cancelada.
/// De cancelada no se regresa: si fue un error, se captura una nota nueva.
enum ErrorNota: LocalizedError {
    case cancelada, cambio
    var errorDescription: String? {
        switch self {
        case .cancelada: "Esta nota ya se canceló. No se puede cambiar; si hace falta, captura una nueva."
        case .cambio: "Alguien más cambió esta nota mientras la tenías abierta. Ciérrala y ábrela de nuevo para ver lo último."
        }
    }
}

enum OperacionesNota {
    private static func comprobar(estado: String?, version: Int64, leida: Int64?) throws {
        if estado == Estado.cancelada { throw ErrorNota.cancelada }
        if let leida, leida != version { throw ErrorNota.cambio }
    }

    // MARK: - Venta

    @discardableResult
    static func guardar(venta existente: Venta?, _ d: DatosNota, repo: any RepositorioNegocio) throws -> Venta {
        let ctx = repo.contexto
        let nota: Venta
        var antes = ""
        let fechaAnterior = existente?.fecha
        // Se leen antes de tocar la nota, para saber qué cambió.
        let ligados = existente.map { PagosNota.activos($0) } ?? []
        if let existente {
            try comprobar(estado: existente.estado, version: existente.versionRegistro, leida: d.versionLeida)
            nota = existente
            antes = descripcion(existente.lineasArray, total: existente.total.valor)
            for l in (existente.lineas as? Set<Linea>) ?? [] { repo.eliminar(l) }
            nota.estado = Estado.editada
            nota.modificadoPor = UsuarioActual.nombre
            nota.modificadoEn = .now
            nota.marcarEditadoAqui()
        } else {
            nota = repo.nuevaVenta()
            nota.id = UUID()
            nota.folio = Folios.siguiente("Venta", ctx: ctx)
            nota.estado = Estado.activa
            nota.creadoPor = UsuarioActual.nombre
            nota.creadoEn = .now
            nota.marcarCreadoAqui()
        }
        nota.cliente = d.contacto
        nota.fecha = d.fecha
        nota.notas = d.notas
        nota.formaPago = d.forma.rawValue
        nota.total = NSDecimalNumber(decimal: d.total)
        nota.revision = UUID()
        agregar(d.renglones, revision: nota.revision, repo: repo) { $0.venta = nota }

        let despues = "\(d.total.dinero) [\(resumenRenglones(d.renglones))]"
        let detalle = existente == nil
            ? "Venta a \(d.contacto.nombre ?? ""): \(despues)"
            : "Antes: \(antes) → Después: \(despues)"
        Registro.anotar(ctx, accion: existente == nil ? "creó" : "editó", entidad: "Venta",
                        referencia: nota.id, folio: nota.folio, detalle: detalle)
        if let cambio = PagosNota.aplicar(venta: nota, ligados: ligados, contacto: d.contacto, monto: d.pago, forma: d.forma,
                                          fecha: d.fecha, fechaAnterior: fechaAnterior, edicion: existente != nil, ctx: ctx) {
            Registro.anotar(ctx, accion: "editó", entidad: "Venta", referencia: nota.id, folio: nota.folio, detalle: cambio)
        }
        try repo.guardar()
        return nota
    }

    /// Cancela la nota y los pagos ligados a ella.
    static func cancelar(venta nota: Venta, repo: any RepositorioNegocio) throws {
        guard nota.estado != Estado.cancelada else { return }
        let ctx = repo.contexto
        let pagos = PagosNota.activos(nota)
        nota.estado = Estado.cancelada
        nota.modificadoPor = UsuarioActual.nombre
        nota.modificadoEn = .now
        nota.marcarEditadoAqui()
        Registro.anotar(ctx, accion: "canceló", entidad: "Venta", referencia: nota.id, folio: nota.folio,
                        detalle: "Venta de \(nota.total.valor.dinero) a \(nota.cliente?.nombre ?? "")")
        PagosNota.alCancelar(pagos, folio: nota.folioTexto, tambienPago: true, ctx: ctx)
        try repo.guardar()
    }

    // MARK: - Compra

    @discardableResult
    static func guardar(compra existente: Compra?, _ d: DatosNota, repo: any RepositorioNegocio) throws -> Compra {
        let ctx = repo.contexto
        let nota: Compra
        var antes = ""
        let fechaAnterior = existente?.fecha
        // Se leen antes de tocar la nota, para saber qué cambió.
        let ligados = existente.map { PagosNota.activos($0) } ?? []
        if let existente {
            try comprobar(estado: existente.estado, version: existente.versionRegistro, leida: d.versionLeida)
            nota = existente
            antes = descripcion(existente.lineasArray, total: existente.total.valor)
            for l in (existente.lineas as? Set<Linea>) ?? [] { repo.eliminar(l) }
            nota.estado = Estado.editada
            nota.modificadoPor = UsuarioActual.nombre
            nota.modificadoEn = .now
            nota.marcarEditadoAqui()
        } else {
            nota = repo.nuevaCompra()
            nota.id = UUID()
            nota.folio = Folios.siguiente("Compra", ctx: ctx)
            nota.estado = Estado.activa
            nota.creadoPor = UsuarioActual.nombre
            nota.creadoEn = .now
            nota.marcarCreadoAqui()
        }
        nota.proveedor = d.contacto
        nota.fecha = d.fecha
        nota.notas = d.notas
        nota.formaPago = d.forma.rawValue
        nota.total = NSDecimalNumber(decimal: d.total)
        nota.revision = UUID()
        agregar(d.renglones, revision: nota.revision, repo: repo) { $0.compra = nota }

        let despues = "\(d.total.dinero) [\(resumenRenglones(d.renglones))]"
        let detalle = existente == nil
            ? "Compra a \(d.contacto.nombre ?? ""): \(despues)"
            : "Antes: \(antes) → Después: \(despues)"
        Registro.anotar(ctx, accion: existente == nil ? "creó" : "editó", entidad: "Compra",
                        referencia: nota.id, folio: nota.folio, detalle: detalle)
        if let cambio = PagosNota.aplicar(compra: nota, ligados: ligados, contacto: d.contacto, monto: d.pago, forma: d.forma,
                                          fecha: d.fecha, fechaAnterior: fechaAnterior, edicion: existente != nil, ctx: ctx) {
            Registro.anotar(ctx, accion: "editó", entidad: "Compra", referencia: nota.id, folio: nota.folio, detalle: cambio)
        }
        try repo.guardar()
        return nota
    }

    /// Cancela la nota y los pagos ligados a ella.
    static func cancelar(compra nota: Compra, repo: any RepositorioNegocio) throws {
        guard nota.estado != Estado.cancelada else { return }
        let ctx = repo.contexto
        let pagos = PagosNota.activos(nota)
        nota.estado = Estado.cancelada
        nota.modificadoPor = UsuarioActual.nombre
        nota.modificadoEn = .now
        nota.marcarEditadoAqui()
        Registro.anotar(ctx, accion: "canceló", entidad: "Compra", referencia: nota.id, folio: nota.folio,
                        detalle: "Compra de \(nota.total.valor.dinero) a \(nota.proveedor?.nombre ?? "")")
        PagosNota.alCancelar(pagos, folio: nota.folioTexto, tambienPago: true, ctx: ctx)
        try repo.guardar()
    }

    // MARK: - Compartido

    private static func agregar(_ renglones: [RenglonBorrador], revision: UUID?, repo: any RepositorioNegocio, ligar: (Linea) -> Void) {
        for (i, r) in renglones.enumerated() {
            let l = repo.nuevaLinea()
            l.id = UUID()
            l.revision = revision
            l.orden = Int16(clamping: i)
            l.producto = r.productoGuardado
            l.cuartos = r.producto.usaCuartos ? Int16(clamping: r.cuartos) : 0
            l.kilos = NSDecimalNumber(decimal: r.kilos)
            l.precioKilo = NSDecimalNumber(decimal: r.precioKilo)
            l.importe = NSDecimalNumber(decimal: r.importe)
            ligar(l)
        }
    }

    private static func descripcion(_ lineas: [Linea], total: Decimal) -> String {
        let viejos = lineas.sorted { $0.orden < $1.orden }.map(\.borrador)
        return "\(total.dinero) [\(resumenRenglones(viejos))]"
    }
}
