//
//  CorteCaja.swift
//  Corte de caja: fondo + cobros en efectivo − pagos − gastos − retiros = lo que DEBE haber.
//  Se compara contra lo que se contó y queda guardado (quién y a qué hora) e imprimible.
//

import Foundation
import CoreData

enum CorteCaja {
    static let denominaciones: [Decimal] = [1000, 500, 200, 100, 50, 20]

    struct Calculo {
        var cobros: Decimal = 0
        var pagos: Decimal = 0
        var gastos: Decimal = 0
        var noEfectivo: Decimal = 0   // cobros por transferencia/cheque (no están en la caja)
        var vendido: Decimal = 0
        func esperado(fondo: Decimal, retiros: Decimal) -> Decimal { fondo + cobros - pagos - gastos - retiros }
    }

    /// Movimientos en efectivo del día.
    static func calcular(_ dia: Date, ctx: NSManagedObjectContext) -> Calculo {
        var c = Calculo()
        let rango = Rango.dia(dia)
        let ra = Abono.fetchRequest()
        ra.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, NSPredicate(format: "estado != 'cancelada'")])
        for a in (try? ctx.fetch(ra)) ?? [] {
            let efectivo = (a.formaPago ?? "efectivo") == "efectivo"
            if a.direccion == "pago" {
                if efectivo { c.pagos += a.monto.valor }
            } else if efectivo {
                c.cobros += a.monto.valor
            } else {
                c.noEfectivo += a.monto.valor
            }
        }
        let rg = Gasto.fetchRequest()
        rg.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, NSPredicate(format: "estado != 'cancelada'")])
        for g in (try? ctx.fetch(rg)) ?? [] where (g.formaPago ?? "efectivo") == "efectivo" { c.gastos += g.monto.valor }
        let rv = Venta.fetchRequest()
        rv.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, NSPredicate(format: "estado != 'cancelada'")])
        for v in (try? ctx.fetch(rv)) ?? [] { c.vendido += v.total.valor }
        return c
    }

    /// El fondo con el que se empieza: lo que se contó en el último corte anterior (menos nada: se sugiere, se puede cambiar).
    static func fondoSugerido(antesDe dia: Date, ctx: NSManagedObjectContext) -> Decimal {
        let r = Corte.fetchRequest()
        r.predicate = NSPredicate(format: "fecha < %@ AND estado != 'cancelada'", Calendar.current.startOfDay(for: dia) as NSDate)
        r.sortDescriptors = [NSSortDescriptor(key: "creadoEn", ascending: false)]
        r.fetchLimit = 1
        return (try? ctx.fetch(r).first)?.contado?.decimalValue ?? 0
    }

    static func reporte(_ c: Corte) -> Reporte {
        let f = c.fecha ?? .now
        var r = Reporte(titulo: "Corte de caja")
        r.subtitulo = f.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).primeraMayuscula
        r.archivo = "Corte \(f.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits)))"
        r.datos = [("Hizo el corte", c.creadoPor ?? "—"),
                   ("Hora", (c.creadoEn ?? .now).formatted(date: .omitted, time: .shortened))]
        r.columnas = [ColumnaReporte(titulo: "Concepto", peso: 2.4),
                      ColumnaReporte(titulo: "Importe", peso: 1.4, derecha: true)]
        r.filas = [
            FilaReporte(celdas: ["Fondo inicial", c.fondo.valor.dinero]),
            FilaReporte(celdas: ["+ Cobros en efectivo", c.cobros.valor.dinero]),
            FilaReporte(celdas: ["− Pagos a proveedores", c.pagos.valor.dinero]),
            FilaReporte(celdas: ["− Gastos", c.gastos.valor.dinero]),
            FilaReporte(celdas: ["− Retiros", c.retiros.valor.dinero]),
            FilaReporte(celdas: ["Debe haber", c.esperado.valor.dinero], estilo: .negrita),
            FilaReporte(celdas: ["Se contó", c.contado.valor.dinero], estilo: .negrita),
        ]
        if let d = c.desglose, !d.isEmpty {
            r.filas.append(FilaReporte(celdas: ["Conteo", ""], estilo: .seccion))
            for linea in d.split(separator: "\n") {
                let p = linea.split(separator: "=", maxSplits: 1).map(String.init)
                if p.count == 2 { r.filas.append(FilaReporte(celdas: [p[0], p[1]])) }
            }
        }
        let dif = c.diferencia.valor
        r.totales = [(dif == 0 ? "Cuadra" : dif > 0 ? "Sobrante" : "Faltante", (dif < 0 ? -dif : dif).dinero)]
        r.nota = c.notas?.isEmpty == false ? c.notas : nil
        return r
    }
}
