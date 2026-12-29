//
//  Reportes.swift
//  Arma los datos de cada reporte (luego se imprimen en hoja o ticket).
//

import Foundation
import CoreData

enum Reportes {
    private static let cal = Calendar.current

    private static func fechaCorta(_ d: Date?) -> String {
        (d ?? .now).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits))
    }
    private static func hora(_ d: Date?) -> String {
        (d ?? .now).formatted(date: .omitted, time: .shortened)
    }
    private static func kg(_ d: Decimal) -> String {
        d.formatted(.number.precision(.fractionLength(0...2)))
    }

    // MARK: Ticket de una venta (para el cliente)

    static func ticket(_ v: Venta) -> Reporte {
        var r = Reporte(titulo: "Nota de venta folio \(v.folioTexto)")
        r.archivo = "Venta \(v.folioTexto)"
        r.datos = [("Fecha", (v.fecha ?? .now).formatted(date: .abbreviated, time: .shortened)),
                   ("Cliente", v.cliente?.nombre ?? "—")]
        if v.estado == Estado.cancelada { r.subtitulo = "*** NOTA CANCELADA ***" }
        r.columnas = [ColumnaReporte(titulo: "Producto", peso: 2.4),
                      ColumnaReporte(titulo: "Kg", peso: 1, derecha: true),
                      ColumnaReporte(titulo: "$/kg", peso: 1.1, derecha: true),
                      ColumnaReporte(titulo: "Importe", peso: 1.5, derecha: true)]
        let lineas = v.lineasArray.sorted { $0.orden < $1.orden }
        for l in lineas {
            let prod = l.productoTipo == .cuartoRes ? "\(l.cuartos) cuartos res" : l.nombreProducto
            r.filas.append(FilaReporte(celdas: [prod, kg(l.kilos.valor), l.precioKilo.valor.dinero, l.importe.valor.dinero]))
        }
        r.totales = [("Total kilos", kg(lineas.kilosTotal))]
        if lineas.cuartosRes > 0 { r.totales.append(("Cuartos", "\(lineas.cuartosRes) (\(Canales.texto(lineas.cuartosRes)))")) }
        if let c = v.cliente {
            let anterior = c.saldo(antesDe: v.fecha ?? .now)
            let cancelada = v.estado == Estado.cancelada
            let pagado = cancelada ? 0 : PagosNota.suma(PagosNota.activos(v))
            r.totales.append(("Saldo anterior", anterior.dinero))
            r.totales.append(("Esta nota", v.total.valor.dinero))
            if pagado > 0 { r.totales.append(("Pagó", (-pagado).dinero)) }
            // Al reimprimir puede haber ventas o abonos posteriores: se dicen para que la suma cuadre.
            let otros = c.saldo - (anterior + (cancelada ? 0 : v.total.valor) - pagado)
            if otros != 0 && !cancelada { r.totales.append(("Otros movimientos", otros.dinero)) }
            r.totales.append(("Saldo actual", c.saldo.dinero))
        } else {
            r.totales.append(("Total", v.total.valor.dinero))
        }
        r.nota = v.notas?.isEmpty == false ? v.notas : nil
        return r
    }

    // MARK: Ventas del día

    static func ventasDelDia(_ dia: Date, dispositivo: String = "Todos", ctx: NSManagedObjectContext) -> Reporte {
        let inicio = cal.startOfDay(for: dia)
        let fin = cal.date(byAdding: .day, value: 1, to: inicio) ?? dia
        let rv = Venta.fetchRequest()
        rv.predicate = NSPredicate(format: "fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        rv.sortDescriptors = [NSSortDescriptor(key: "folio", ascending: true)]
        let todas = (try? ctx.fetch(rv)) ?? []
        let ventas = todas.filter { Dispositivo.coincide($0.creadoEnDispositivo, filtro: dispositivo) }

        var r = Reporte(titulo: "Ventas del día")
        r.subtitulo = dia.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).primeraMayuscula
        if dispositivo != "Todos" { r.subtitulo += " · \(dispositivo)" }
        r.archivo = "Ventas \(fechaCorta(dia).replacingOccurrences(of: "/", with: "-"))"
        r.columnas = [ColumnaReporte(titulo: "Folio", peso: 0.7),
                      ColumnaReporte(titulo: "Hora", peso: 0.9, enTicket: false),
                      ColumnaReporte(titulo: "Cliente", peso: 2.6),
                      ColumnaReporte(titulo: "Cuartos", peso: 0.8, derecha: true, tituloTicket: "¼"),
                      ColumnaReporte(titulo: "Kg", peso: 0.9, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: "Total", peso: 1.4, derecha: true)]
        var total: Decimal = 0
        var kilos: Decimal = 0
        var cuartos = 0
        var canceladas = 0
        for v in ventas {
            let ls = v.lineasArray
            let cancelada = v.estado == Estado.cancelada
            r.filas.append(FilaReporte(celdas: ["\(v.folioTexto)", hora(v.fecha), v.cliente?.nombre ?? "—",
                                                "\(ls.cuartosRes)", kg(ls.kilosTotal), v.total.valor.dinero],
                                       estilo: cancelada ? .tachado : .normal))
            if cancelada { canceladas += 1; continue }
            total += v.total.valor
            kilos += ls.kilosTotal
            cuartos += ls.cuartosRes
        }
        let cobrado = sumaAbonos(direccion: "cobro", desde: inicio, hasta: fin, ctx: ctx)
        r.datos = [("Notas", "\(ventas.count - canceladas)"), ("Canceladas", "\(canceladas)"),
                   ("Cuartos", "\(cuartos) · \(Canales.texto(cuartos))"), ("Kilos", kg(kilos))]
        r.totales = [("Cobrado en el día", cobrado.dinero), ("Total vendido", total.dinero)]
        // El resumen usa el día completo, aunque la tabla esté filtrada a un mostrador.
        anexarVentasPorDispositivo(&r, todas)
        return r
    }

    // MARK: Compras y ventas del día

    /// Todo lo que entró (compras) y salió (ventas) en el día, con totales y diferencia.
    static func comprasYVentas(_ dia: Date, dispositivo: String = "Todos", ctx: NSManagedObjectContext) -> Reporte {
        let inicio = cal.startOfDay(for: dia)
        let fin = cal.date(byAdding: .day, value: 1, to: inicio) ?? dia
        let rango = NSPredicate(format: "fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        let rv = Venta.fetchRequest(); rv.predicate = rango
        rv.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: true)]
        let rc = Compra.fetchRequest(); rc.predicate = rango
        rc.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: true)]
        let ventas = (try? ctx.fetch(rv)) ?? []
        let compras = (try? ctx.fetch(rc)) ?? []

        var r = Reporte(titulo: "Compras y ventas del día")
        r.subtitulo = dia.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).primeraMayuscula
        r.archivo = "Compras y ventas \(fechaCorta(dia).replacingOccurrences(of: "/", with: "-"))"
        if dispositivo != "Todos" { r.subtitulo += " · ventas de \(dispositivo)" }
        r.columnas = [ColumnaReporte(titulo: "Folio", peso: 0.8),
                      ColumnaReporte(titulo: "Hora", peso: 0.9, enTicket: false),
                      ColumnaReporte(titulo: "Cliente / proveedor", peso: 2.4, tituloTicket: "Nombre"),
                      ColumnaReporte(titulo: "Cuartos", peso: 0.8, derecha: true, tituloTicket: "¼"),
                      ColumnaReporte(titulo: "Kg", peso: 0.9, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: "Total", peso: 1.4, derecha: true)]

        struct Suma { var total: Decimal = 0; var kilos: Decimal = 0; var cuartos = 0; var notas = 0 }
        func agregar(_ folio: String, _ fecha: Date?, _ nombre: String, _ ls: [Linea], _ total: Decimal,
                     cancelada: Bool, en s: inout Suma) {
            r.filas.append(FilaReporte(celdas: [folio, hora(fecha), nombre, "\(ls.cuartosRes)", kg(ls.kilosTotal), total.dinero],
                                       estilo: cancelada ? .tachado : .normal))
            guard !cancelada else { return }
            s.total += total; s.kilos += ls.kilosTotal; s.cuartos += ls.cuartosRes; s.notas += 1
        }

        var sv = Suma(), sc = Suma()
        r.filas.append(FilaReporte(celdas: ["VENTAS", "", "", "", "", ""], estilo: .seccion))
        let ventasVisibles = ventas.filter { Dispositivo.coincide($0.creadoEnDispositivo, filtro: dispositivo) }
        if ventasVisibles.isEmpty { r.filas.append(FilaReporte(celdas: ["", "", "Sin ventas", "", "", ""])) }
        for v in ventasVisibles {
            agregar(v.folioTexto, v.fecha, v.cliente?.nombre ?? "—", v.lineasArray, v.total.valor,
                    cancelada: v.estado == Estado.cancelada, en: &sv)
        }
        r.filas.append(FilaReporte(celdas: ["", "", "Total ventas", "\(sv.cuartos)", kg(sv.kilos), sv.total.dinero], estilo: .negrita))
        anexarVentasPorDispositivo(&r, ventas)

        r.filas.append(FilaReporte(celdas: ["COMPRAS", "", "", "", "", ""], estilo: .seccion))
        if compras.isEmpty { r.filas.append(FilaReporte(celdas: ["", "", "Sin compras", "", "", ""])) }
        for c in compras {
            agregar(c.folioTexto, c.fecha, c.proveedor?.nombre ?? "—", c.lineasArray, c.total.valor,
                    cancelada: c.estado == Estado.cancelada, en: &sc)
        }
        r.filas.append(FilaReporte(celdas: ["", "", "Total compras", "\(sc.cuartos)", kg(sc.kilos), sc.total.dinero], estilo: .negrita))

        let cobrado = sumaAbonos(direccion: "cobro", desde: inicio, hasta: fin, ctx: ctx)
        let pagado = sumaAbonos(direccion: "pago", desde: inicio, hasta: fin, ctx: ctx)
        r.datos = [("Ventas", "\(sv.notas) notas · \(kg(sv.kilos)) kg"),
                   ("Compras", "\(sc.notas) notas · \(kg(sc.kilos)) kg"),
                   ("Cuartos", "salieron \(sv.cuartos) · entraron \(sc.cuartos)"),
                   ("Cobrado / pagado", "\(cobrado.dinero) / \(pagado.dinero)")]
        let dif = sv.total - sc.total
        r.totales = [("Vendido", sv.total.dinero), ("Comprado", sc.total.dinero),
                     (dif >= 0 ? "Vendido de más" : "Comprado de más", (dif < 0 ? -dif : dif).dinero)]
        return r
    }

    // MARK: Estado de cuenta

    static func estadoDeCuenta(_ c: Contacto, desde: Date, hasta: Date) -> Reporte {
        let inicio = cal.startOfDay(for: desde)
        let fin = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: hasta)) ?? hasta
        var r = Reporte(titulo: "Estado de cuenta")
        r.subtitulo = "\(c.nombre ?? "")\(c.negocio?.isEmpty == false ? " · \(c.negocio!)" : "")"
        r.archivo = "Estado de cuenta \(c.nombre ?? "")"
        r.datos = [("Periodo", "\(fechaCorta(inicio)) al \(fechaCorta(hasta))"),
                   ("Tipo", c.tipoTexto)]
        if let t = c.telefono, !t.isEmpty { r.datos.append(("Teléfono", t)) }
        if let d = c.direccion, !d.isEmpty { r.datos.append(("Dirección", d)) }

        r.columnas = [ColumnaReporte(titulo: "Fecha", peso: 0.9),
                      ColumnaReporte(titulo: "Concepto", peso: 2.2),
                      ColumnaReporte(titulo: "Cargo", peso: 1.2, derecha: true),
                      ColumnaReporte(titulo: "Abono", peso: 1.2, derecha: true),
                      ColumnaReporte(titulo: "Saldo", peso: 1.3, derecha: true)]
        let anterior = c.saldo(antesDe: inicio)
        r.filas.append(FilaReporte(celdas: [fechaCorta(inicio), "Saldo anterior", "", "", anterior.dinero], estilo: .seccion))
        var cargos: Decimal = 0
        var abonos: Decimal = 0
        for m in c.movimientosCronologicos where m.fecha >= inicio && m.fecha < fin {
            r.filas.append(FilaReporte(celdas: [fechaCorta(m.fecha), m.concepto + (m.cancelado ? " (cancelado)" : ""),
                                                m.cargo > 0 ? m.cargo.dinero : "", m.abono > 0 ? m.abono.dinero : "",
                                                m.saldoDespues.dinero],
                                       estilo: m.cancelado ? .tachado : .normal))
            if !m.cancelado { cargos += m.cargo; abonos += m.abono }
        }
        let final = anterior + cargos - abonos
        r.totales = [("Saldo anterior", anterior.dinero), ("Cargos del periodo", cargos.dinero),
                     ("Abonos del periodo", abonos.dinero),
                     (c.tipoContacto == .cliente ? "Saldo a pagar" : "Le debemos", final.dinero)]
        return r
    }

    // MARK: Utilidad del mes

    static func utilidadDelMes(_ mes: Date, ctx: NSManagedObjectContext) -> Reporte {
        let u = Calculos.utilidad(mes: mes, ctx: ctx)
        var r = Reporte(titulo: "Utilidad del mes")
        r.subtitulo = mes.formatted(.dateTime.month(.wide).year()).primeraMayuscula
        r.archivo = "Utilidad \(r.subtitulo)"
        r.datos = [("Notas de venta", "\(u.notas)"), ("Cuartos vendidos", "\(u.cuartosVendidos) · \(Canales.texto(u.cuartosVendidos))")]
        r.columnas = [ColumnaReporte(titulo: "Concepto", peso: 2.2),
                      ColumnaReporte(titulo: "Detalle", peso: 2.2, enTicket: false),
                      ColumnaReporte(titulo: "Importe", peso: 1.4, derecha: true)]
        r.filas.append(FilaReporte(celdas: ["Ventas", "", u.ventas.dinero], estilo: .seccion))
        for g in GrupoCarne.allCases {
            let p = u.grupos[g] ?? .init()
            r.filas.append(FilaReporte(celdas: ["  \(g.titulo)", "\(kg(p.kilosVendidos)) kg · prom. \(p.precioPromedio.dinero)/kg", p.ventas.dinero]))
        }
        r.filas.append(FilaReporte(celdas: ["Costo de lo vendido", "", "−" + u.costo.dinero], estilo: .seccion))
        for g in GrupoCarne.allCases {
            let p = u.grupos[g] ?? .init()
            r.filas.append(FilaReporte(celdas: ["  \(g.titulo)", "\(kg(p.kilosVendidos)) kg × \(p.costoKg.dinero)/kg", p.costo.dinero]))
        }
        r.filas.append(FilaReporte(celdas: ["Margen bruto", "", u.margenBruto.dinero], estilo: .negrita))
        r.filas.append(FilaReporte(celdas: ["Gastos", "", "−" + u.totalGastos.dinero], estilo: .seccion))
        for c in CategoriaGasto.allCases {
            if let m = u.gastos[c], m > 0 {
                r.filas.append(FilaReporte(celdas: ["  \(c.titulo)", "", m.dinero]))
            }
        }
        r.totales = [("Ventas", u.ventas.dinero), ("Costo", "−" + u.costo.dinero),
                     ("Gastos", "−" + u.totalGastos.dinero), ("Utilidad", u.utilidad.dinero)]
        var nota = "El costo usa el precio promedio por kilo de todas las compras registradas hasta fin de mes."
        if !u.sinCosto.isEmpty {
            nota += " Atención: no hay compras de \(u.sinCosto.map(\.titulo).joined(separator: " y ")) registradas, su costo sale en $0."
        }
        r.nota = nota
        return r
    }

    // MARK: Cuentas por cobrar / pagar

    static func saldos(_ tipo: TipoContacto, ctx: NSManagedObjectContext) -> Reporte {
        let rc = Contacto.fetchRequest()
        rc.predicate = Contacto.predicado(tipo)
        let lista = ((try? ctx.fetch(rc)) ?? []).filter { $0.saldoEn(tipo) != 0 }.sorted { $0.saldoEn(tipo) > $1.saldoEn(tipo) }
        var r = Reporte(titulo: tipo == .cliente ? "Cuentas por cobrar" : "Cuentas por pagar")
        r.subtitulo = "Al \(Date().formatted(date: .long, time: .omitted))"
        r.archivo = r.titulo
        r.columnas = [ColumnaReporte(titulo: tipo.titulo, peso: 2.4),
                      ColumnaReporte(titulo: "Teléfono", peso: 1.3, enTicket: false),
                      ColumnaReporte(titulo: "Último abono", peso: 1.1, enTicket: false),
                      ColumnaReporte(titulo: "Saldo", peso: 1.3, derecha: true)]
        var total: Decimal = 0
        for c in lista {
            r.filas.append(FilaReporte(celdas: [c.nombre ?? "", c.telefono ?? "",
                                                c.ultimoAbono.map { fechaCorta($0) } ?? "Nunca", c.saldoEn(tipo).dinero]))
            total += c.saldoEn(tipo)
        }
        r.datos = [("Con saldo", "\(lista.count)")]
        r.totales = [("Total", total.dinero)]
        return r
    }

    // MARK: Gastos del mes

    static func gastosDelMes(_ mes: Date, ctx: NSManagedObjectContext) -> Reporte {
        let inicio = cal.inicioDeMes(mes)
        let fin = cal.finDeMes(mes)
        let rg = Gasto.fetchRequest()
        rg.predicate = NSPredicate(format: "estado != 'cancelada' AND fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        rg.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: true)]
        let gastos = (try? ctx.fetch(rg)) ?? []
        var r = Reporte(titulo: "Gastos del mes")
        r.subtitulo = mes.formatted(.dateTime.month(.wide).year()).primeraMayuscula
        r.archivo = "Gastos \(r.subtitulo)"
        r.columnas = [ColumnaReporte(titulo: "Fecha", peso: 0.9),
                      ColumnaReporte(titulo: "Categoría", peso: 1.1),
                      ColumnaReporte(titulo: "Detalle", peso: 2.2, enTicket: false),
                      ColumnaReporte(titulo: "Pago", peso: 1.1, enTicket: false),
                      ColumnaReporte(titulo: "Monto", peso: 1.2, derecha: true)]
        var porCat: [CategoriaGasto: Decimal] = [:]
        var total: Decimal = 0
        for g in gastos {
            let c = CategoriaGasto(rawValue: g.categoria ?? "") ?? .otro
            r.filas.append(FilaReporte(celdas: [fechaCorta(g.fecha), c.titulo, g.concepto ?? "",
                                                FormaPago(rawValue: g.formaPago ?? "")?.titulo ?? "Efectivo",
                                                g.monto.valor.dinero]))
            porCat[c, default: 0] += g.monto.valor
            total += g.monto.valor
        }
        for c in CategoriaGasto.allCases { if let m = porCat[c] { r.totales.append((c.titulo, m.dinero)) } }
        r.totales.append(("Total", total.dinero))
        return r
    }

    // MARK: Ventas por cliente / compras por proveedor (periodo)

    static func porContacto(_ tipo: TipoContacto, desde: Date, hasta: Date, ctx: NSManagedObjectContext) -> Reporte {
        let inicio = cal.startOfDay(for: desde)
        let fin = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: hasta)) ?? hasta
        let rc = Contacto.fetchRequest()
        rc.predicate = Contacto.predicado(tipo, soloActivos: false)
        let contactos = (try? ctx.fetch(rc)) ?? []

        struct Fila { var nombre: String; var notas = 0; var cuartos = 0; var kilos: Decimal = 0; var total: Decimal = 0; var abonado: Decimal = 0; var saldo: Decimal = 0 }
        var filas: [Fila] = []
        for c in contactos {
            var f = Fila(nombre: c.nombre ?? "")
            let notas: [(Date?, String?, Decimal, [Linea])] = tipo == .cliente
                ? ((c.ventas as? Set<Venta>) ?? []).map { ($0.fecha, $0.estado, $0.total.valor, $0.lineasArray) }
                : ((c.compras as? Set<Compra>) ?? []).map { ($0.fecha, $0.estado, $0.total.valor, $0.lineasArray) }
            for n in notas where n.1 != Estado.cancelada {
                guard let fe = n.0, fe >= inicio, fe < fin else { continue }
                f.notas += 1; f.total += n.2; f.cuartos += n.3.cuartosRes; f.kilos += n.3.kilosTotal
            }
            for a in (c.abonos as? Set<Abono>) ?? [] where a.estado != Estado.cancelada
                && (a.direccion ?? "cobro") == (tipo == .cliente ? "cobro" : "pago") {
                guard let fe = a.fecha, fe >= inicio, fe < fin else { continue }
                f.abonado += a.monto.valor
            }
            f.saldo = c.saldoEn(tipo)
            if f.notas > 0 || f.abonado > 0 { filas.append(f) }
        }
        filas.sort { $0.total > $1.total }

        var r = Reporte(titulo: tipo == .cliente ? "Ventas por cliente" : "Compras por proveedor")
        r.subtitulo = "\(fechaCorta(inicio)) al \(fechaCorta(hasta))"
        r.archivo = r.titulo
        r.columnas = [ColumnaReporte(titulo: tipo.titulo, peso: 2.4),
                      ColumnaReporte(titulo: "Notas", peso: 0.7, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: "Cuartos", peso: 0.8, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: "Kg", peso: 1, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: tipo == .cliente ? "Vendido" : "Comprado", peso: 1.3, derecha: true),
                      ColumnaReporte(titulo: "Abonado", peso: 1.3, derecha: true, enTicket: false),
                      ColumnaReporte(titulo: "Saldo hoy", peso: 1.3, derecha: true)]
        var t = Fila(nombre: "")
        for f in filas {
            r.filas.append(FilaReporte(celdas: [f.nombre, "\(f.notas)", "\(f.cuartos)", kg(f.kilos),
                                                f.total.dinero, f.abonado.dinero, f.saldo.dinero]))
            t.notas += f.notas; t.cuartos += f.cuartos; t.kilos += f.kilos; t.total += f.total; t.abonado += f.abonado; t.saldo += f.saldo
        }
        r.datos = [(tipo.plural, "\(filas.count)"), ("Notas", "\(t.notas)"),
                   ("Cuartos", "\(t.cuartos) · \(Canales.texto(t.cuartos))"), ("Kilos", kg(t.kilos))]
        r.totales = [(tipo == .cliente ? "Abonado en el periodo" : "Pagado en el periodo", t.abonado.dinero),
                     (tipo == .cliente ? "Total vendido" : "Total comprado", t.total.dinero)]
        return r
    }

    // MARK: Ayudas

    static func sumaAbonos(direccion: String, desde: Date, hasta: Date, ctx: NSManagedObjectContext) -> Decimal {
        let ra = Abono.fetchRequest()
        ra.predicate = NSPredicate(format: "direccion == %@ AND estado != 'cancelada' AND fecha >= %@ AND fecha < %@",
                                   direccion, desde as NSDate, hasta as NSDate)
        var t: Decimal = 0
        for a in (try? ctx.fetch(ra)) ?? [] { t += a.monto.valor }
        return t
    }

    /// Agrupa las ventas activas del día por el equipo que las registró.
    private static func anexarVentasPorDispositivo(_ r: inout Reporte, _ ventas: [Venta]) {
        var grupos: [String: (Decimal, Int)] = [:]
        for v in ventas where v.estado != Estado.cancelada {
            let clave = Dispositivo.visible(v.creadoEnDispositivo)
            var actual = grupos[clave] ?? (Decimal(0), 0)
            actual.0 += v.total.valor
            actual.1 += 1
            grupos[clave] = actual
        }
        let huecos = Array(repeating: "", count: max(0, r.columnas.count - 1))
        r.filas.append(FilaReporte(celdas: ["VENTAS POR DISPOSITIVO"] + huecos, estilo: .seccion))
        if grupos.isEmpty {
            r.filas.append(FilaReporte(celdas: ["—"] + huecos))
            return
        }
        for (nombre, suma) in grupos.sorted(by: { $0.value.0 > $1.value.0 }) {
            var celdas = [nombre, "", "\(suma.1) notas"] + Array(repeating: "", count: max(0, r.columnas.count - 4))
            celdas.append(suma.0.dinero)
            r.filas.append(FilaReporte(celdas: celdas, estilo: .negrita))
        }
    }

    /// Historial del periodo, con el dispositivo en su propia columna (también sale en el CSV).
    static func bitacora(desde: Date, hasta: Date, dispositivo: String = "Todos", ctx: NSManagedObjectContext) -> Reporte {
        let inicio = cal.startOfDay(for: desde)
        let fin = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: hasta)) ?? hasta
        let solicitud = Bitacora.fetchRequest()
        solicitud.predicate = NSPredicate(format: "fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        solicitud.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: false)]
        let lista = ((try? ctx.fetch(solicitud)) ?? []).filter { Dispositivo.coincide($0.dispositivo, filtro: dispositivo) }

        var r = Reporte(titulo: "Bitácora")
        r.subtitulo = "\(fechaCorta(inicio)) al \(fechaCorta(hasta))"
        if dispositivo != "Todos" { r.subtitulo += " · \(dispositivo)" }
        r.archivo = "Bitacora"
        r.columnas = [ColumnaReporte(titulo: "Fecha", peso: 1.4),
                      ColumnaReporte(titulo: "Usuario", peso: 1),
                      ColumnaReporte(titulo: "Acción", peso: 0.8, enTicket: false),
                      ColumnaReporte(titulo: "Qué", peso: 0.9),
                      ColumnaReporte(titulo: "Folio", peso: 0.7, enTicket: false),
                      ColumnaReporte(titulo: "Dispositivo", peso: 1.6),
                      ColumnaReporte(titulo: "Detalle", peso: 2.6)]
        for b in lista {
            r.filas.append(FilaReporte(celdas: [
                (b.fecha ?? .now).formatted(date: .abbreviated, time: .shortened),
                b.usuario ?? "—",
                b.accion ?? "",
                b.entidad ?? "",
                b.folio > 0 ? b.folioTexto : "—",
                Dispositivo.visible(b.dispositivo),
                b.detalle ?? "",
            ]))
        }
        r.datos = [("Movimientos", "\(lista.count)")]
        return r
    }
}
