//
//  DatosEjemplo.swift
//  Solo para desarrollo: llena la app con datos de ejemplo para probar pantallas y reportes,
//  y los quita sin tocar los datos reales (todo lo de ejemplo lleva la marca [ejemplo]).
//

import Foundation
import CoreData

#if DEBUG
enum DatosEjemplo {
    static let marca = "[ejemplo]"

    static func cargar(ctx: NSManagedObjectContext) {
        let pc = PersistenceController.shared
        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()
        func dec(_ x: Double) -> Decimal { Decimal(string: String(format: "%.2f", x)) ?? 0 }
        func contacto(_ nombre: String, _ tipo: TipoContacto, _ negocio: String, _ tel: String) -> Contacto {
            let c = Contacto(context: ctx)
            pc.asignar(c)
            c.id = UUID(); c.nombre = nombre; c.tipo = tipo.rawValue; c.negocio = negocio; c.telefono = tel
            c.ciudad = "Monterrey"; c.activo = true; c.notas = marca
            c.creadoPor = "Ejemplo"; c.creadoEn = cal.date(byAdding: .day, value: -30, to: .now)
            if tipo == .cliente { c.limiteCredito = NSDecimalNumber(value: 60000) }
            return c
        }
        let proveedores = [contacto("Rancho El Fresno", .proveedor, "Engorda", "81 1111 2222"),
                           contacto("Ganadera Los Pinos", .proveedor, "Rastro TIF", "81 3333 4444")]
        let clientes = [("Carnicería La Güera", "Mercado Juárez"), ("Don Beto", "Carnes Beto"),
                        ("Carnicería El Toro", "Guadalupe"), ("Lupita Treviño", "Taquería Lupe"),
                        ("Abarrotes San José", "San Nicolás"), ("Carnes Selectas Mty", "Contry")]
            .map { contacto($0.0, .cliente, $0.1, "81 \(Int.random(in: 1000...9999, using: &rng)) \(Int.random(in: 1000...9999, using: &rng))") }

        var folioVenta = Folios.siguiente("Venta", ctx: ctx)
        var folioCompra = Folios.siguiente("Compra", ctx: ctx)

        for diasAtras in stride(from: 20, through: 0, by: -1) {
            guard let dia = cal.date(byAdding: .day, value: -diasAtras, to: .now) else { continue }
            // Compra cada 2 días: 24 a 32 cuartos (~65 kg c/u) y algo de puerco
            if diasAtras % 2 == 0 {
                let c = Compra(context: ctx)
                pc.asignar(c)
                c.id = UUID(); c.folio = folioCompra; folioCompra += 1
                c.fecha = cal.date(bySettingHour: 7, minute: 30, second: 0, of: dia)
                c.estado = Estado.activa; c.creadoPor = "Ejemplo"; c.creadoEn = c.fecha
                c.proveedor = proveedores[diasAtras % 2]
                let cuartos = Int.random(in: 24...32, using: &rng)
                let kilos = dec(Double(cuartos) * Double.random(in: 60...72, using: &rng))
                let precio = dec(Double.random(in: 82...88, using: &rng))
                var total: Decimal = 0
                total += linea(ctx, compra: c, venta: nil, .cuartoRes, cuartos, kilos, precio, orden: 0)
                total += linea(ctx, compra: c, venta: nil, .puerco, 0, dec(Double.random(in: 40...80, using: &rng)), 52, orden: 1)
                c.total = NSDecimalNumber(decimal: total)
                if diasAtras > 3 { abono(ctx, c.proveedor!, total, "pago", dia) }
            }
            // 3 a 6 ventas por día
            for n in 0..<Int.random(in: 3...6, using: &rng) {
                let v = Venta(context: ctx)
                pc.asignar(v)
                v.id = UUID(); v.folio = folioVenta; folioVenta += 1
                v.fecha = cal.date(bySettingHour: 8 + n * 2, minute: Int.random(in: 0...59, using: &rng), second: 0, of: dia)
                v.estado = Estado.activa; v.creadoPor = ["Papá", "Toño", "Mary"].randomElement(using: &rng); v.creadoEn = v.fecha
                v.cliente = clientes.randomElement(using: &rng)
                let cuartos = Int.random(in: 1...4, using: &rng)
                let kilos = dec(Double(cuartos) * Double.random(in: 58...70, using: &rng))
                var total = linea(ctx, compra: nil, venta: v, .cuartoRes, cuartos, kilos, dec(Double.random(in: 98...108, using: &rng)), orden: 0)
                if Bool.random(using: &rng) {
                    total += linea(ctx, compra: nil, venta: v, .puerco, 0, dec(Double.random(in: 5...20, using: &rng)), 68, orden: 1)
                }
                v.total = NSDecimalNumber(decimal: total)
                if n == 0 && diasAtras == 5 { v.estado = Estado.cancelada }
                // Pagan parte de vez en cuando
                if v.estado != Estado.cancelada && Int.random(in: 0...2, using: &rng) == 0 {
                    abono(ctx, v.cliente!, (total * Decimal(Double.random(in: 0.5...1, using: &rng))).redondeado, "cobro", v.fecha ?? dia)
                }
            }
            // Gastos
            if diasAtras % 2 == 1 {
                let g = Gasto(context: ctx)
                pc.asignar(g)
                g.id = UUID(); g.fecha = dia; g.estado = Estado.activa; g.creadoPor = "Ejemplo"; g.creadoEn = dia
                let cat = CategoriaGasto.allCases.randomElement(using: &rng) ?? .otro
                g.categoria = cat.rawValue; g.concepto = marca
                g.monto = NSDecimalNumber(decimal: dec(Double.random(in: 150...2500, using: &rng)))
                g.formaPago = FormaPago.efectivo.rawValue
            }
        }
        try? ctx.save()
    }

    @discardableResult
    private static func linea(_ ctx: NSManagedObjectContext, compra: Compra?, venta: Venta?, _ p: Producto,
                              _ cuartos: Int, _ kilos: Decimal, _ precio: Decimal, orden: Int) -> Decimal {
        let l = Linea(context: ctx)
        PersistenceController.shared.asignar(l)
        l.id = UUID(); l.producto = p.rawValue; l.cuartos = Int16(cuartos); l.orden = Int16(orden)
        let importe = (kilos * precio).redondeado
        l.kilos = NSDecimalNumber(decimal: kilos)
        l.precioKilo = NSDecimalNumber(decimal: precio)
        l.importe = NSDecimalNumber(decimal: importe)
        l.compra = compra; l.venta = venta
        return importe
    }

    private static func abono(_ ctx: NSManagedObjectContext, _ c: Contacto, _ monto: Decimal, _ dir: String, _ fecha: Date) {
        let a = Abono(context: ctx)
        PersistenceController.shared.asignar(a)
        a.id = UUID(); a.contacto = c; a.monto = NSDecimalNumber(decimal: monto); a.direccion = dir
        a.formaPago = FormaPago.efectivo.rawValue; a.fecha = fecha; a.estado = Estado.activa
        a.creadoPor = "Ejemplo"; a.creadoEn = fecha
    }

    static func borrar(ctx: NSManagedObjectContext) {
        let rc = Contacto.fetchRequest()
        rc.predicate = NSPredicate(format: "notas == %@", marca)
        for c in (try? ctx.fetch(rc)) ?? [] {
            for v in (c.ventas as? Set<Venta>) ?? [] {
                for l in v.lineasArray { ctx.delete(l) }
                ctx.delete(v)
            }
            for co in (c.compras as? Set<Compra>) ?? [] {
                for l in co.lineasArray { ctx.delete(l) }
                ctx.delete(co)
            }
            for a in (c.abonos as? Set<Abono>) ?? [] { ctx.delete(a) }
            ctx.delete(c)
        }
        let rg = Gasto.fetchRequest()
        rg.predicate = NSPredicate(format: "concepto == %@", marca)
        for g in (try? ctx.fetch(rg)) ?? [] { ctx.delete(g) }
        try? ctx.save()
    }
}
#endif
