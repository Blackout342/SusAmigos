//
//  Saldos.swift
//  Cálculo de deudas. El saldo NUNCA se guarda: siempre se calcula
//  a partir de ventas/compras y abonos que no estén cancelados.
//

import Foundation
import CoreData

enum TipoMovimiento { case venta, compra, abono }

struct Movimiento: Identifiable {
    let id: NSManagedObjectID
    let tipo: TipoMovimiento
    let objeto: NSManagedObject
    let fecha: Date
    let concepto: String
    let cargo: Decimal
    let abono: Decimal
    let cancelado: Bool
    /// Saldo después de este movimiento (se llena al armar el estado de cuenta).
    var saldoDespues: Decimal = 0
}

extension Contacto {
    var tipoContacto: TipoContacto { TipoContacto(rawValue: tipo ?? "") ?? .cliente }

    /// Es cliente Y proveedor a la vez (le vendemos y nos vende).
    var esAmbos: Bool { tipo == Contacto.ambos }
    static let ambos = "ambos"
    /// ¿Aparece en la lista de ese tipo?
    func es(_ t: TipoContacto) -> Bool { esAmbos || tipoContacto == t }
    var tipoTexto: String { esAmbos ? "Cliente y proveedor" : tipoContacto.titulo }

    /// Predicado para listas: los de ese tipo y los que son ambos.
    nonisolated static func predicado(_ t: TipoContacto, soloActivos: Bool = true) -> NSPredicate {
        NSPredicate(format: soloActivos ? "(tipo == %@ OR tipo == 'ambos') AND activo == YES" : "(tipo == %@ OR tipo == 'ambos')", t.rawValue)
    }

    /// Saldo visto desde una lista: en Clientes positivo = nos debe; en Proveedores positivo = le debemos.
    /// Para "ambos" es el neto con el signo de esa lista (así nunca se cuenta dos veces).
    func saldoEn(_ t: TipoContacto) -> Decimal {
        guard esAmbos else { return saldo }
        return t == .cliente ? saldo : -saldo
    }

    /// Saldo de un solo lado: como cliente (ventas − cobros) o como proveedor (compras − pagos).
    func saldoComo(_ t: TipoContacto) -> Decimal {
        var s: Decimal = 0
        if t == .cliente {
            for v in (ventas as? Set<Venta>) ?? [] where v.estado != Estado.cancelada { s += v.total.valor }
        } else {
            for c in (compras as? Set<Compra>) ?? [] where c.estado != Estado.cancelada { s += c.total.valor }
        }
        let dir = t == .cliente ? "cobro" : "pago"
        for a in (abonos as? Set<Abono>) ?? [] where a.estado != Estado.cancelada && (a.direccion ?? "cobro") == dir {
            s -= a.monto.valor
        }
        return s
    }

    /// Movimientos en orden cronológico (más viejo primero) con saldo corrido.
    var movimientosCronologicos: [Movimiento] {
        var lista: [Movimiento] = []
        for v in (ventas as? Set<Venta>) ?? [] {
            lista.append(Movimiento(id: v.objectID, tipo: .venta, objeto: v, fecha: v.fecha ?? .distantPast,
                                    concepto: "Venta folio \(v.folioTexto)", cargo: v.total.valor, abono: 0,
                                    cancelado: v.estado == Estado.cancelada))
        }
        // Si es cliente y proveedor, el saldo es NETO (positivo = nos debe):
        // lo que le compramos le baja su deuda y lo que le pagamos se la sube.
        let neto = esAmbos
        for c in (compras as? Set<Compra>) ?? [] {
            lista.append(Movimiento(id: c.objectID, tipo: .compra, objeto: c, fecha: c.fecha ?? .distantPast,
                                    concepto: "Compra folio \(c.folioTexto)",
                                    cargo: neto ? 0 : c.total.valor, abono: neto ? c.total.valor : 0,
                                    cancelado: c.estado == Estado.cancelada))
        }
        for a in (abonos as? Set<Abono>) ?? [] {
            let forma = FormaPago(rawValue: a.formaPago ?? "")?.titulo ?? "Efectivo"
            let esPago = neto && a.direccion == "pago"
            lista.append(Movimiento(id: a.objectID, tipo: .abono, objeto: a, fecha: a.fecha ?? .distantPast,
                                    concepto: esPago ? "Le pagamos · \(forma)" : "Abono · \(forma)",
                                    cargo: esPago ? a.monto.valor : 0, abono: esPago ? 0 : a.monto.valor,
                                    cancelado: a.estado == Estado.cancelada))
        }
        lista.sort { $0.fecha < $1.fecha }
        var saldo: Decimal = 0
        for i in lista.indices {
            if !lista[i].cancelado { saldo += lista[i].cargo - lista[i].abono }
            lista[i].saldoDespues = saldo
        }
        return lista
    }

    /// Más reciente primero (para pantallas).
    var movimientos: [Movimiento] { movimientosCronologicos.reversed() }

    /// Suma directa (sin armar la lista) porque se usa mucho en listas.
    var totalCargos: Decimal {
        var t: Decimal = 0
        for v in (ventas as? Set<Venta>) ?? [] where v.estado != Estado.cancelada { t += v.total.valor }
        for c in (compras as? Set<Compra>) ?? [] where c.estado != Estado.cancelada { t += c.total.valor }
        return t
    }

    var totalAbonos: Decimal {
        var t: Decimal = 0
        for a in (abonos as? Set<Abono>) ?? [] where a.estado != Estado.cancelada { t += a.monto.valor }
        return t
    }

    /// Cliente: cuánto nos debe. Proveedor: cuánto le debemos.
    /// Cliente y proveedor: el NETO (positivo = nos debe, negativo = le debemos).
    var saldo: Decimal {
        esAmbos ? saldoComo(.cliente) - saldoComo(.proveedor) : totalCargos - totalAbonos
    }

    /// Saldo que tenía antes de cierta fecha (para estado de cuenta por periodo).
    func saldo(antesDe fecha: Date) -> Decimal {
        var t: Decimal = 0
        for m in movimientosCronologicos where !m.cancelado && m.fecha < fecha { t += m.cargo - m.abono }
        return t
    }

    /// Fecha del último abono no cancelado.
    var ultimoAbono: Date? {
        movimientosCronologicos.last { $0.tipo == .abono && !$0.cancelado }?.fecha
    }
}
