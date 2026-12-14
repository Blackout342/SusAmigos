//
//  Utilidad.swift
//  Utilidad del mes con costo promedio por kilo (no se rastrea cada cuarto).
//  costo de lo vendido = kilos vendidos × costo promedio por kilo de lo comprado
//

import Foundation
import CoreData

enum GrupoCarne: String, CaseIterable {
    case res, puerco, otro
    var titulo: String {
        switch self { case .res: "Res"; case .puerco: "Puerco"; case .otro: "Otros" }
    }
    func incluye(_ p: Producto) -> Bool {
        switch self {
        case .res: p == .cuartoRes || p == .kilosRes
        case .puerco: p == .puerco
        case .otro: p == .otro
        }
    }
    static func de(_ p: Producto) -> GrupoCarne { p == .puerco ? .puerco : p == .otro ? .otro : .res }
}

struct ResumenUtilidad {
    struct PorGrupo {
        var kilosVendidos: Decimal = 0
        var ventas: Decimal = 0
        var costoKg: Decimal = 0
        var costo: Decimal { (kilosVendidos * costoKg).redondeado }
        var margen: Decimal { ventas - costo }
        var precioPromedio: Decimal { kilosVendidos > 0 ? (ventas / kilosVendidos).redondeado : 0 }
    }
    var grupos: [GrupoCarne: PorGrupo] = [:]
    var gastos: [CategoriaGasto: Decimal] = [:]
    var cuartosVendidos = 0
    var notas = 0
    var sinCosto: [GrupoCarne] = []

    var ventas: Decimal { grupos.values.reduce(Decimal(0)) { $0 + $1.ventas } }
    var costo: Decimal { grupos.values.reduce(Decimal(0)) { $0 + $1.costo } }
    var margenBruto: Decimal { ventas - costo }
    var totalGastos: Decimal { gastos.values.reduce(Decimal(0)) { $0 + $1 } }
    var utilidad: Decimal { margenBruto - totalGastos }
}

enum Calculos {
    /// Costo promedio por kilo de todo lo comprado hasta `hasta` (no canceladas).
    static func costoPromedioKg(_ grupo: GrupoCarne, hasta: Date, ctx: NSManagedObjectContext) -> Decimal {
        let r = Linea.fetchRequest()
        r.predicate = NSPredicate(format: "compra != nil AND compra.estado != 'cancelada' AND compra.fecha < %@", hasta as NSDate)
        var kilos: Decimal = 0
        var importe: Decimal = 0
        for l in (try? ctx.fetch(r)) ?? [] where grupo.incluye(l.productoTipo) {
            kilos += l.kilos.valor
            importe += l.importe.valor
        }
        return kilos > 0 ? (importe / kilos).redondeado : 0
    }

    static func utilidad(mes: Date, ctx: NSManagedObjectContext) -> ResumenUtilidad {
        let cal = Calendar.current
        let inicio = cal.inicioDeMes(mes)
        let fin = cal.finDeMes(mes)
        var res = ResumenUtilidad()

        let rv = Venta.fetchRequest()
        rv.predicate = NSPredicate(format: "estado != 'cancelada' AND fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        let ventas = (try? ctx.fetch(rv)) ?? []
        res.notas = ventas.count

        for g in GrupoCarne.allCases {
            var pg = ResumenUtilidad.PorGrupo()
            pg.costoKg = costoPromedioKg(g, hasta: fin, ctx: ctx)
            res.grupos[g] = pg
        }
        for v in ventas {
            for l in v.lineasArray {
                let g = GrupoCarne.de(l.productoTipo)
                res.grupos[g]?.kilosVendidos += l.kilos.valor
                res.grupos[g]?.ventas += l.importe.valor
                if l.productoTipo == .cuartoRes { res.cuartosVendidos += Int(l.cuartos) }
            }
        }
        for g in GrupoCarne.allCases where (res.grupos[g]?.kilosVendidos ?? 0) > 0 && (res.grupos[g]?.costoKg ?? 0) == 0 {
            res.sinCosto.append(g)
        }

        let rg = Gasto.fetchRequest()
        rg.predicate = NSPredicate(format: "estado != 'cancelada' AND fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        for gasto in (try? ctx.fetch(rg)) ?? [] {
            let c = CategoriaGasto(rawValue: gasto.categoria ?? "") ?? .otro
            res.gastos[c, default: 0] += gasto.monto.valor
        }
        return res
    }
}

extension Calculos {
    /// Cuartos en existencia = comprados − vendidos (sin canceladas).
    static func existenciaCuartos(ctx: NSManagedObjectContext) -> Int {
        let r = Linea.fetchRequest()
        r.predicate = NSPredicate(format: "producto == 'cuartoRes'")
        var total = 0
        for l in (try? ctx.fetch(r)) ?? [] {
            if let c = l.compra, c.estado != Estado.cancelada { total += Int(l.cuartos) }
            if let v = l.venta, v.estado != Estado.cancelada { total -= Int(l.cuartos) }
        }
        return total
    }
}

/// Código fijo para el modo demostración de AccesoView.
enum AccesoDemo {
    static let codigo = "SUSAMIGOS"
}
