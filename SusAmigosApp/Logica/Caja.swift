//
//  Caja.swift
//  Con cuánto se abrió la caja cada día. Vive en la base del negocio, no en el aparato:
//  todos los equipos ven el mismo "Debería haber".
//

import CoreData
import Foundation

extension Date {
    /// "2026-12-29" en la hora de aquí. `.iso8601` usa la hora de Londres y en la tarde ya daba el día siguiente.
    var claveDia: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

enum Caja {
    static func predicado(_ dia: Date) -> NSPredicate { NSPredicate(format: "dia == %@", dia.claveDia) }

    /// El registro vigente del día. Si dos equipos lo anotaron sin internet, vale el último.
    static func registro(_ dia: Date, ctx: NSManagedObjectContext) -> FondoCaja? {
        let pedido = FondoCaja.fetchRequest()
        pedido.predicate = predicado(dia)
        return ((try? ctx.fetch(pedido)) ?? []).max {
            ($0.modificadoEn ?? .distantPast) < ($1.modificadoEn ?? .distantPast)
        }
    }

    static func fondo(_ dia: Date, ctx: NSManagedObjectContext) -> Decimal {
        registro(dia, ctx: ctx)?.monto.valor ?? 0
    }

    /// Guarda solo si cambió, y deja en la bitácora quién lo cambió.
    static func guardarFondo(_ monto: Decimal, dia: Date, repo: any RepositorioNegocio) throws {
        let ctx = repo.contexto
        let actual = registro(dia, ctx: ctx)
        let antes = actual?.monto.valor ?? 0
        guard antes != monto else { return }
        let f: FondoCaja
        if let actual {
            f = actual
        } else {
            f = FondoCaja(context: ctx)
            repo.asignar(f)
            f.id = UUID()
            f.dia = dia.claveDia
        }
        f.monto = NSDecimalNumber(decimal: monto)
        f.modificadoPor = UsuarioActual.nombre
        f.modificadoEn = .now
        Registro.anotar(ctx, accion: actual == nil ? "creó" : "editó", entidad: "Caja", referencia: f.id,
                        detalle: "Caja del \(dia.claveDia) abrió con \(antes.dinero) → \(monto.dinero)")
        try repo.guardar()
    }
}

/// Lo que entró y salió en un día con una forma de pago.
struct DineroForma: Identifiable {
    let forma: FormaPago
    var entro: Decimal = 0
    /// Pagos a proveedores y gastos.
    var salio: Decimal = 0
    var id: String { forma.rawValue }
    var neto: Decimal { entro - salio }
    var sinMovimiento: Bool { entro == 0 && salio == 0 }
}

extension Caja {
    /// Una fila por forma de pago, sin lo cancelado. "Otro" solo aparece si se usó.
    /// El fondo no entra aquí: es dinero que ya estaba, no de este día.
    static func porForma(abonos: [Abono], gastos: [Gasto]) -> [DineroForma] {
        var filas: [FormaPago: DineroForma] = [:]
        for f in FormaPago.allCases { filas[f] = DineroForma(forma: f) }
        for a in abonos where a.estado != Estado.cancelada {
            let f = FormaPago.leer(a.formaPago)
            if a.direccion == "pago" { filas[f]?.salio += a.monto.valor } else { filas[f]?.entro += a.monto.valor }
        }
        for g in gastos where g.estado != Estado.cancelada {
            filas[FormaPago.leer(g.formaPago)]?.salio += g.monto.valor
        }
        return FormaPago.allCases.compactMap { filas[$0] }.filter { $0.forma != .otro || !$0.sinMovimiento }
    }
}

/// Lo que sale impreso en el ticket. Vive en la Empresa para que todos los equipos impriman lo mismo.
enum DatosTicket {
    static let mensajeInicial = "¡Gracias por su compra!"

    static func encabezado(_ e: Empresa?) -> String {
        let telefono = e?.telefonoTicket ?? ""
        return [e?.direccionTicket ?? "", telefono.isEmpty ? "" : "Tel. \(telefono)"]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// nil: nunca se ha escrito. Vacío: la persona lo borró y no debe imprimirse.
    static func mensaje(_ e: Empresa?) -> String { e?.mensajeTicket ?? mensajeInicial }

    /// Una vez: pasa a la base lo que este equipo tenía guardado por su cuenta.
    static func migrar(ctx: NSManagedObjectContext, empresa: Empresa?) {
        guard let e = empresa else { return }
        let d = UserDefaults.standard
        if e.direccionTicket == nil, let v = d.string(forKey: "negocioDireccion"), !v.isEmpty { e.direccionTicket = v }
        if e.telefonoTicket == nil, let v = d.string(forKey: "negocioTelefono"), !v.isEmpty { e.telefonoTicket = v }
        if e.mensajeTicket == nil, let v = d.string(forKey: "mensajeTicket") { e.mensajeTicket = v }
        do {
            try Guardado.guardar(ctx)
            for clave in ["negocioDireccion", "negocioTelefono", "mensajeTicket"] { d.removeObject(forKey: clave) }
        } catch {}
    }
}
