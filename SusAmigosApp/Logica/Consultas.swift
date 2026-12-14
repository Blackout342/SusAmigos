//
//  Consultas.swift
//  Respuestas a preguntas del negocio ("¿cuánto me debe Pablo?", "ventas de hoy"...).
//  Las usa el asistente de Apple Intelligence como herramientas, y también funcionan solas
//  (modo básico) en equipos sin Apple Intelligence.
//

import Foundation
import CoreData

enum Consultas {
    private static var ctx: NSManagedObjectContext { PersistenceController.shared.container.viewContext }
    private static let cal = Calendar.current

    static func normalizar(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fechaCorta(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: - Fechas ("hoy", "ayer", "2026-10-19", "19/10")

    static func fecha(_ texto: String) -> Date {
        let t = normalizar(texto)
        let hoy = cal.startOfDay(for: .now)
        if t.contains("antier") || t.contains("antes de ayer") { return cal.date(byAdding: .day, value: -2, to: hoy) ?? hoy }
        if t.contains("ayer") { return cal.date(byAdding: .day, value: -1, to: hoy) ?? hoy }
        if let r = t.range(of: #"hace (\d+) dias?"#, options: .regularExpression) {
            let n = Int(t[r].filter(\.isNumber)) ?? 0
            return cal.date(byAdding: .day, value: -n, to: hoy) ?? hoy
        }
        if let r = t.range(of: #"\d{4}-\d{1,2}-\d{1,2}"#, options: .regularExpression) {
            let p = t[r].split(separator: "-").compactMap { Int($0) }
            if p.count == 3, let d = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) { return d }
        }
        if let r = t.range(of: #"\d{1,2}/\d{1,2}(/\d{2,4})?"#, options: .regularExpression) {
            let p = t[r].split(separator: "/").compactMap { Int($0) }
            var c = cal.dateComponents([.year], from: hoy)
            c.day = p[0]; c.month = p[1]
            if p.count == 3 { c.year = p[2] < 100 ? 2000 + p[2] : p[2] }
            if let d = cal.date(from: c) { return d }
        }
        // Día de la semana más reciente ("el lunes")
        let dias = ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"]
        for (i, d) in dias.enumerated() where t.contains(d) {
            for atras in 0..<7 {
                let f = cal.date(byAdding: .day, value: -atras, to: hoy) ?? hoy
                if cal.component(.weekday, from: f) == i + 1 { return f }
            }
        }
        return hoy
    }

    static func nombreDia(_ d: Date) -> String {
        if cal.isDateInToday(d) { return "hoy" }
        if cal.isDateInYesterday(d) { return "ayer" }
        return "el " + fechaCorta(d)
    }

    // MARK: - Contactos

    /// Busca DENTRO DE UNA PREGUNTA ("cuánto me debe juan pablo"): encuentra a quien aparezca mencionado.
    /// Si se mencionan "Pablo" y "Juan Pablo", gana el nombre más largo (el más específico).
    static func buscarContactos(_ texto: String, tipo: TipoContacto? = nil) -> [Contacto] {
        let q = " " + normalizar(texto).replacingOccurrences(of: #"[^a-z0-9ñ ]"#, with: " ", options: .regularExpression) + " "
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        let palabrasQ = Set(q.split(separator: " ").map(String.init))
        var puntuados: [(Contacto, Double)] = []
        for c in todos(tipo) {
            var mejor = 0.0
            for campo in [c.nombre, c.negocio].compactMap({ $0 }) {
                let n = normalizar(campo)
                guard n.count >= 2 else { continue }
                if q.contains(" " + n + " ") {
                    mejor = max(mejor, 3 + Double(n.count) / 1000)       // nombre completo mencionado
                } else {
                    let palabrasN = n.split(separator: " ").map(String.init).filter { $0.count >= 3 }
                    let comunes = palabrasN.filter { palabrasQ.contains($0) }.count
                    if comunes > 0 { mejor = max(mejor, 1 + Double(comunes) / 10) }   // parte del nombre
                }
            }
            if mejor > 0 { puntuados.append((c, mejor)) }
        }
        return mejores(puntuados)
    }

    /// Busca por un NOMBRE ya dicho ("Juan Pablo"): exacto, o el nombre empieza/contiene lo escrito.
    /// No confunde "Juan Pablo" con "Pablo".
    static func buscarPorNombre(_ nombre: String, tipo: TipoContacto? = nil) -> [Contacto] {
        let q = normalizar(nombre)
        guard q.count >= 2 else { return [] }
        let palabrasQ = q.split(separator: " ").map(String.init)
        var puntuados: [(Contacto, Double)] = []
        for c in todos(tipo) {
            var mejor = 0.0
            for campo in [c.nombre, c.negocio].compactMap({ $0 }) {
                let n = normalizar(campo)
                let palabrasN = n.split(separator: " ").map(String.init)
                if n == q { mejor = max(mejor, 4) }
                else if n.hasPrefix(q + " ") || n.hasPrefix(q) && q.count >= 3 { mejor = max(mejor, 3) }
                else if palabrasQ.allSatisfy({ p in palabrasN.contains { $0.hasPrefix(p) } }) { mejor = max(mejor, 2) }
            }
            if mejor > 0 { puntuados.append((c, mejor)) }
        }
        return mejores(puntuados)
    }

    /// Un solo contacto por nombre, o el mensaje para pedir aclaración.
    static func unico(_ nombre: String, tipo: TipoContacto? = nil) -> (Contacto?, String?) {
        let n = nombre.trimmingCharacters(in: .whitespaces)
        let quien = tipo == .proveedor ? "proveedor" : tipo == .cliente ? "cliente" : "nadie"
        guard !n.isEmpty else { return (nil, "¿De quién? Escribe el nombre.") }
        let lista = buscarPorNombre(n, tipo: tipo)
        if lista.count == 1 { return (lista[0], nil) }
        if lista.isEmpty { return (nil, "No encontré \(quien == "nadie" ? "a nadie" : "ningún \(quien)") llamado “\(n)”.") }
        let nombres = lista.prefix(4).compactMap(\.nombre).joined(separator: ", ")
        return (nil, "Hay \(lista.count) que coinciden con “\(n)”: \(nombres). ¿Cuál? Escribe el nombre completo.")
    }

    private static func todos(_ tipo: TipoContacto?) -> [Contacto] {
        let r = Contacto.fetchRequest()
        r.predicate = NSPredicate(format: "activo == YES")
        return ((try? ctx.fetch(r)) ?? []).filter { c in
            guard let tipo else { return true }
            return c.es(tipo)
        }
    }

    private static func mejores(_ p: [(Contacto, Double)]) -> [Contacto] {
        guard let tope = p.map(\.1).max() else { return [] }
        return p.filter { abs($0.1 - tope) < 0.0001 }.map(\.0).sorted { ($0.nombre ?? "") < ($1.nombre ?? "") }
    }

    static func saldo(nombre: String) -> String {
        let encontrados = buscarPorNombre(nombre)
        if encontrados.isEmpty { return "No encontré a nadie llamado “\(nombre)” en clientes ni proveedores." }
        return encontrados.prefix(5).map { saldoDe($0) }.joined(separator: "\n")
    }

    static func saldoDe(_ c: Contacto) -> String {
        let nombre = c.nombre ?? "Sin nombre"
        let s = c.saldo
        let cliente = c.esAmbos ? s >= 0 : c.tipoContacto == .cliente
        var t: String
        if c.esAmbos {
            let a = c.saldoComo(.cliente), b = c.saldoComo(.proveedor)
            let neto = s > 0 ? "En neto \(nombre) te debe \(s.dinero)." : s < 0 ? "En neto le debemos \((-s).dinero) a \(nombre)." : "En neto \(nombre) está a mano."
            return "\(nombre) es cliente y proveedor. Como cliente debe \(a.dinero); como proveedor le debemos \(b.dinero). " + neto
        }
        if s > 0 {
            t = cliente ? "\(nombre) te debe \(s.dinero)." : "Le debemos \(s.dinero) a \(nombre) (proveedor)."
        } else if s < 0 {
            t = cliente ? "\(nombre) tiene \((-s).dinero) a favor." : "\(nombre) (proveedor) nos debe \((-s).dinero)."
        } else {
            t = "\(nombre) está al corriente, no hay deuda."
        }
        if let u = c.ultimoAbono {
            t += cliente ? " Último abono: \(fechaCorta(u))." : " Último pago: \(fechaCorta(u))."
        } else if s > 0 {
            t += cliente ? " No ha hecho abonos." : " No le hemos pagado nada."
        }
        return t
    }

    static func deudores(proveedores: Bool = false, limite: Int = 5) -> String {
        let tipo: TipoContacto = proveedores ? .proveedor : .cliente
        let r = Contacto.fetchRequest()
        r.predicate = Contacto.predicado(tipo)
        var lista: [(String, Decimal)] = []
        var total: Decimal = 0
        for c in (try? ctx.fetch(r)) ?? [] {
            let s = c.saldoEn(tipo)
            guard s > 0 else { continue }
            lista.append((c.nombre ?? "—", s)); total += s
        }
        if lista.isEmpty { return proveedores ? "No le debemos nada a ningún proveedor." : "Ningún cliente debe nada." }
        lista.sort { $0.1 > $1.1 }
        let primero = lista[0]
        var t = proveedores
            ? "A quien más le debemos es a \(primero.0): \(primero.1.dinero).\nEn total le debemos \(total.dinero) a \(lista.count) proveedores:"
            : "El cliente con más deuda es \(primero.0): \(primero.1.dinero).\nEn total los clientes deben \(total.dinero) (\(lista.count)):"
        for (n, s) in lista.prefix(limite) { t += "\n• \(n): \(s.dinero)" }
        if lista.count > limite { t += "\n…y \(lista.count - limite) más." }
        return t
    }

    /// Deuda global: lo que nos deben todos y lo que debemos a todos, con el mayor de cada lado.
    static func deudaGlobal() -> String {
        let r = Contacto.fetchRequest()
        r.predicate = NSPredicate(format: "activo == YES")
        var nos: Decimal = 0, deb: Decimal = 0
        var topC: (String, Decimal)?, topP: (String, Decimal)?
        for c in (try? ctx.fetch(r)) ?? [] {
            // "ambos" cae del lado de su neto.
            let esCli = c.esAmbos ? c.saldo > 0 : c.tipoContacto == .cliente
            let s = c.esAmbos ? abs(c.saldo) : c.saldo
            guard s > 0 else { continue }
            if esCli {
                nos += s; if s > (topC?.1 ?? 0) { topC = (c.nombre ?? "", s) }
            } else {
                deb += s; if s > (topP?.1 ?? 0) { topP = (c.nombre ?? "", s) }
            }
        }
        var t = "Nos deben \(nos.dinero) en total y nosotros debemos \(deb.dinero). Balance: \((nos - deb).dinero)."
        if let topC { t += "\nEl que más nos debe: \(topC.0) (\(topC.1.dinero))." }
        if let topP { t += "\nA quien más le debemos: \(topP.0) (\(topP.1.dinero))." }
        return t
    }

    // MARK: - Día

    static func resumenDia(_ dia: Date) -> String {
        let inicio = cal.startOfDay(for: dia)
        let fin = cal.date(byAdding: .day, value: 1, to: inicio) ?? dia
        let rango = NSPredicate(format: "fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)

        let rv = Venta.fetchRequest(); rv.predicate = rango
        var total: Decimal = 0, kilos: Decimal = 0, cuartos = 0, notas = 0, canceladas = 0
        var porCliente: [String: Decimal] = [:]
        for v in (try? ctx.fetch(rv)) ?? [] {
            if v.estado == Estado.cancelada { canceladas += 1; continue }
            notas += 1
            total += v.total.valor
            let ls = v.lineasArray
            kilos += ls.kilosTotal; cuartos += ls.cuartosRes
            porCliente[v.cliente?.nombre ?? "Sin cliente", default: 0] += v.total.valor
        }
        let cuando = nombreDia(inicio)
        var t: String
        if notas == 0 {
            t = "No hubo ventas \(cuando)."
        } else {
            t = "Ventas \(cuando): \(total.dinero) en \(notas) \(notas == 1 ? "nota" : "notas")"
            var detalle: [String] = []
            if cuartos > 0 { detalle.append(cuartosTexto(cuartos)) }
            detalle.append(kilos.kg)
            t += " (\(detalle.joined(separator: ", ")))."
            if canceladas > 0 { t += " \(canceladas) cancelada\(canceladas == 1 ? "" : "s")." }
            let top = porCliente.sorted { $0.value > $1.value }.prefix(3)
            t += "\nMás compraron: " + top.map { "\($0.key) \($0.value.dinero)" }.joined(separator: ", ") + "."
        }
        let cobrado = Reportes.sumaAbonos(direccion: "cobro", desde: inicio, hasta: fin, ctx: ctx)
        if cobrado > 0 { t += "\nCobrado: \(cobrado.dinero)." }

        let rc = Compra.fetchRequest()
        rc.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, NSPredicate(format: "estado != 'cancelada'")])
        var compras: Decimal = 0
        for c in (try? ctx.fetch(rc)) ?? [] { compras += c.total.valor }
        if compras > 0 { t += "\nCompras: \(compras.dinero)." }

        let rg = Gasto.fetchRequest()
        rg.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, NSPredicate(format: "estado != 'cancelada'")])
        var gastos: Decimal = 0
        for g in (try? ctx.fetch(rg)) ?? [] { gastos += g.monto.valor }
        if gastos > 0 { t += "\nGastos: \(gastos.dinero)." }
        return t
    }

    /// Lo que se le ha vendido a un cliente en los últimos días.
    static func ventasDeCliente(nombre: String, dias: Int) -> String {
        let (encontrado, error) = unico(nombre, tipo: .cliente)
        guard let c = encontrado else { return error ?? "No encontré ese cliente." }
        let desde = cal.date(byAdding: .day, value: -max(dias, 1) + 1, to: cal.startOfDay(for: .now)) ?? .now
        var total: Decimal = 0, notas = 0, kilos: Decimal = 0, cuartos = 0
        for v in (c.ventas as? Set<Venta>) ?? [] where v.estado != Estado.cancelada && (v.fecha ?? .distantPast) >= desde {
            notas += 1; total += v.total.valor
            kilos += v.lineasArray.kilosTotal; cuartos += v.lineasArray.cuartosRes
        }
        let periodo = dias <= 1 ? "hoy" : "en los últimos \(dias) días"
        if notas == 0 { return "A \(c.nombre ?? "") no se le ha vendido nada \(periodo)." }
        var t = "A \(c.nombre ?? "") se le vendió \(total.dinero) \(periodo) en \(notas) notas"
        t += cuartos > 0 ? " (\(cuartosTexto(cuartos)), \(kilos.kg))." : " (\(kilos.kg))."
        return t + " " + saldoDe(c)
    }

    /// Los clientes que más nos compran en los últimos `dias` (por dinero), con kilos y notas.
    static func mejoresClientes(dias: Int, limite: Int = 5) -> String {
        let desde = cal.date(byAdding: .day, value: -max(dias, 1) + 1, to: cal.startOfDay(for: .now)) ?? .now
        let r = Venta.fetchRequest()
        r.predicate = NSPredicate(format: "fecha >= %@ AND estado != 'cancelada' AND cliente != nil", desde as NSDate)
        struct Acum { var total: Decimal = 0; var kilos: Decimal = 0; var notas = 0; var contacto: Contacto? }
        var porCliente: [NSManagedObjectID: Acum] = [:]
        var granTotal: Decimal = 0
        for v in (try? ctx.fetch(r)) ?? [] {
            guard let c = v.cliente else { continue }
            var a = porCliente[c.objectID] ?? Acum(contacto: c)
            a.total += v.total.valor; a.kilos += v.lineasArray.kilosTotal; a.notas += 1
            porCliente[c.objectID] = a
            granTotal += v.total.valor
        }
        let periodo = dias <= 1 ? "hoy" : dias == 7 ? "esta semana" : dias <= 31 ? "en los últimos \(dias) días" : "en los últimos \(dias / 30) meses"
        let lista = porCliente.values.sorted { $0.total > $1.total }
        guard let top = lista.first, let nombre = top.contacto?.nombre else { return "No hubo ventas \(periodo)." }
        let pct = granTotal > 0 ? Int(((top.total / granTotal) * 100).double.rounded()) : 0
        var t = "El cliente que más nos compra \(periodo) es \(nombre): \(top.total.dinero) en \(top.notas) notas (\(top.kilos.kg)), el \(pct)% de lo vendido."
        if let c = top.contacto, c.saldo > 0 { t += " Ojo: debe \(c.saldo.dinero)." }
        if lista.count > 1 {
            t += "\nLe siguen:"
            for (i, a) in lista.dropFirst().prefix(limite - 1).enumerated() {
                t += "\n\(i + 2). \(a.contacto?.nombre ?? "—"): \(a.total.dinero) (\(a.kilos.kg))"
            }
        }
        return t
    }

    // MARK: - Comparar, precios, productos, inactivos

    private static func ventas(desde: Date, hasta: Date) -> [Venta] {
        let r = Venta.fetchRequest()
        r.predicate = NSPredicate(format: "fecha >= %@ AND fecha < %@ AND estado != 'cancelada'", desde as NSDate, hasta as NSDate)
        return (try? ctx.fetch(r)) ?? []
    }

    /// "¿Vendimos más que ayer / la semana pasada / el mes pasado?"
    static func comparar(periodo: String) -> String {
        let hoy = cal.startOfDay(for: .now)
        let manana = cal.date(byAdding: .day, value: 1, to: hoy) ?? hoy
        let (n, nombreA, nombreB): (Int, String, String) = switch periodo {
        case "semana": (7, "Estos 7 días", "los 7 anteriores")
        case "mes": (30, "Estos 30 días", "los 30 anteriores")
        default: (1, "Hoy", "ayer")
        }
        let iniA = cal.date(byAdding: .day, value: -(n - 1), to: hoy) ?? hoy
        let iniB = cal.date(byAdding: .day, value: -n, to: iniA) ?? hoy
        func suma(_ vs: [Venta]) -> (Decimal, Decimal, Int) {
            var t: Decimal = 0, k: Decimal = 0
            for v in vs { t += v.total.valor; k += v.lineasArray.kilosTotal }
            return (t, k, vs.count)
        }
        let a = suma(ventas(desde: iniA, hasta: manana)), b = suma(ventas(desde: iniB, hasta: iniA))
        var t = "\(nombreA): \(a.0.dinero) (\(a.2) notas, \(a.1.kg)). \(nombreB.primeraMayuscula): \(b.0.dinero) (\(b.2) notas, \(b.1.kg))."
        if b.0 > 0 {
            let pct = Int((((a.0 - b.0) / b.0) * 100).double.rounded())
            t += pct == 0 ? "\nVamos igual." : pct > 0 ? "\nVamos \(pct)% arriba." : "\nVamos \(-pct)% abajo."
        }
        if n == 1 && cal.component(.hour, from: .now) < 20 { t += " (El día todavía no termina.)" }
        return t
    }

    /// Último precio que se le dio a un cliente por producto, y el promedio general de 30 días.
    static func precios(nombre: String) -> String {
        let hace30 = cal.date(byAdding: .day, value: -30, to: .now) ?? .now
        var prom: [Producto: (Decimal, Decimal)] = [:]
        for v in ventas(desde: hace30, hasta: .distantFuture) {
            for l in v.lineasArray { let p = l.productoTipo; let x = prom[p] ?? (0, 0); prom[p] = (x.0 + l.importe.valor, x.1 + l.kilos.valor) }
        }
        func promedio(_ p: Producto) -> String {
            guard let x = prom[p], x.1 > 0 else { return "" }
            return " (promedio general \((x.0 / x.1).redondeado.dinero)/kg)"
        }
        guard !nombre.trimmingCharacters(in: .whitespaces).isEmpty, let c = buscarPorNombre(nombre, tipo: .cliente).first else {
            let lineas = [Producto.cuartoRes, .kilosRes, .puerco, .otro].compactMap { p -> String? in
                guard let x = prom[p], x.1 > 0 else { return nil }
                return "• \(p.titulo): \((x.0 / x.1).redondeado.dinero)/kg"
            }
            return lineas.isEmpty ? "No hay ventas en los últimos 30 días." : "Precio promedio por kilo (30 días):\n" + lineas.joined(separator: "\n")
        }
        var t = "Últimos precios a \(c.nombre ?? ""):"
        var alguno = false
        for p in [Producto.cuartoRes, .kilosRes, .puerco, .otro] {
            if let u = c.ultimoPrecio(p) { t += "\n• \(p.titulo): \(u.dinero)/kg\(promedio(p))"; alguno = true }
        }
        return alguno ? t : "A \(c.nombre ?? "") todavía no se le ha vendido nada."
    }

    /// Cuánto se vendió de cada producto.
    static func porProducto(dias: Int) -> String {
        let desde = cal.date(byAdding: .day, value: -max(dias, 1) + 1, to: cal.startOfDay(for: .now)) ?? .now
        var porNombre: [String: (Decimal, Decimal, Int)] = [:]
        var total: Decimal = 0
        for v in ventas(desde: desde, hasta: .distantFuture) {
            for l in v.lineasArray {
                let n = l.productoTipo == .cuartoRes ? "Cuartos de res" : l.nombreProducto
                let x = porNombre[n] ?? (0, 0, 0)
                porNombre[n] = (x.0 + l.importe.valor, x.1 + l.kilos.valor, x.2 + Int(l.cuartos))
                total += l.importe.valor
            }
        }
        let periodo = dias <= 1 ? "hoy" : "en los últimos \(dias) días"
        guard !porNombre.isEmpty else { return "No hubo ventas \(periodo)." }
        var t = "Ventas por producto \(periodo) (\(total.dinero)):"
        for (n, x) in porNombre.sorted(by: { $0.value.0 > $1.value.0 }) {
            let pct = total > 0 ? Int(((x.0 / total) * 100).double.rounded()) : 0
            t += "\n• \(n): \(x.0.dinero) · \(x.1.kg)\(n == "Cuartos de res" ? " · \(cuartosTexto(x.2))" : "") · \(pct)%"
        }
        return t
    }

    /// Clientes que antes compraban y ya no han venido.
    static func inactivos(dias: Int) -> String {
        let limite = cal.date(byAdding: .day, value: -dias, to: .now) ?? .now
        let r = Contacto.fetchRequest()
        r.predicate = Contacto.predicado(.cliente)
        var lista: [(String, Date, Decimal)] = []
        for c in (try? ctx.fetch(r)) ?? [] {
            let fechas = ((c.ventas as? Set<Venta>) ?? []).filter { $0.estado != Estado.cancelada }.compactMap(\.fecha)
            guard let ultima = fechas.max(), ultima < limite else { continue }
            lista.append((c.nombre ?? "—", ultima, c.saldo))
        }
        guard !lista.isEmpty else { return "Todos los clientes han comprado en los últimos \(dias) días." }
        lista.sort { $0.1 < $1.1 }
        var t = "\(lista.count) clientes no han comprado en \(dias) días o más:"
        for (n, f, s) in lista.prefix(8) {
            let d = cal.dateComponents([.day], from: f, to: .now).day ?? 0
            t += "\n• \(n): hace \(d) días\(s > 0 ? " · debe \(s.dinero)" : "")"
        }
        return t
    }

    // MARK: - Inventario y mes

    static func inventario() -> String {
        let n = Calculos.existenciaCuartos(ctx: ctx)
        if n < 0 { return "El inventario está en negativo: faltan \(cuartosTexto(-n)) (\(Canales.texto(n))). Revisa si falta registrar compras." }
        if n == 0 { return "No hay cuartos de res en existencia." }
        return "Hay \(cuartosTexto(n)) de res en existencia (\(Canales.texto(n)))."
    }

    static func resumenMes(_ mes: Date = .now) -> String {
        let u = Calculos.utilidad(mes: mes, ctx: ctx)
        let nombre = mes.formatted(.dateTime.month(.wide)).primeraMayuscula
        var t = "\(nombre): ventas \(u.ventas.dinero) en \(u.notas) notas, costo de la carne \(u.costo.dinero), gastos \(u.totalGastos.dinero)."
        t += "\nUtilidad estimada: \(u.utilidad.dinero)."
        let gastos = u.gastos.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        if !gastos.isEmpty {
            t += "\nGastos: " + gastos.map { "\($0.key.titulo) \($0.value.dinero)" }.joined(separator: ", ") + "."
        }
        if !u.sinCosto.isEmpty { t += "\n(Sin compras registradas para calcular el costo de: \(u.sinCosto.map(\.titulo).joined(separator: ", ")).)" }
        return t
    }

    // MARK: - Modo básico (sin Apple Intelligence): entiende preguntas sencillas por palabras clave

    static func responder(_ pregunta: String) -> String {
        let q = normalizar(pregunta)
        let tiene: ([String]) -> Bool = { claves in claves.contains { q.contains($0) } }

        if tiene(["mas compra", "mas nos compra", "mejor cliente", "mejores clientes", "compra mas", "mas vendemos", "mas le vendemos", "top"]) {
            let dias = tiene(["hoy"]) ? 1 : tiene(["semana"]) ? 7 : tiene(["ano", "año"]) ? 365 : 30
            return mejoresClientes(dias: dias)
        }
        if tiene(["deuda general", "deuda global", "deuda total", "deudas", "balance", "cuanto nos deben en total", "cuanto debemos"]) {
            return deudaGlobal()
        }
        if tiene(["mas deuda", "mas debe", "mayor deuda", "debe mas"]) && buscarContactos(pregunta).isEmpty {
            return deudores(proveedores: tiene(["debemos", "proveedor"]))
        }
        if tiene(["debe", "deuda", "saldo", "debemos", "adeud"]) {
            let contactos = buscarContactos(pregunta)
            if !contactos.isEmpty { return contactos.prefix(5).map { saldoDe($0) }.joined(separator: "\n") }
            return deudores(proveedores: tiene(["debemos", "proveedor"]))
        }
        if tiene(["mas que ayer", "comparado", "comparar", "contra ayer", "semana pasada", "mes pasado", "como vamos"]) {
            return comparar(periodo: tiene(["semana"]) ? "semana" : tiene(["mes"]) ? "mes" : "dia")
        }
        if tiene(["precio", "a como", "cuanto le cobro", "cuanto le doy"]) {
            return precios(nombre: buscarContactos(pregunta, tipo: .cliente).first?.nombre ?? "")
        }
        if tiene(["por producto", "puerco", "cabrito", "que se vende mas", "que vendemos mas", "que producto"]) {
            return porProducto(dias: tiene(["hoy"]) ? 1 : tiene(["semana"]) ? 7 : 30)
        }
        if tiene(["no han venido", "no ha venido", "no han comprado", "dejaron de", "perdidos", "inactivos", "no vienen"]) {
            return inactivos(dias: 15)
        }
        if tiene(["utilidad", "ganancia", "ganamos", "gane", "del mes", "este mes"]) { return resumenMes() }
        if tiene(["inventario", "existencia", "quedan", "hay cuartos", "cuantos cuartos", "canales"]) { return inventario() }
        if tiene(["venta", "vendi", "vendimos", "vendio", "cobr", "compra", "gasto", "dia", "hoy", "ayer"]) {
            let contactos = buscarContactos(pregunta, tipo: .cliente)
            if let c = contactos.first, tiene(["vendi", "venta", "compro"]) {
                return ventasDeCliente(nombre: c.nombre ?? "", dias: tiene(["semana"]) ? 7 : tiene(["mes"]) ? 30 : 1)
            }
            return resumenDia(fecha(pregunta))
        }
        let contactos = buscarContactos(pregunta)
        if !contactos.isEmpty { return contactos.prefix(5).map { saldoDe($0) }.joined(separator: "\n") }
        return """
        No entendí la pregunta. Puedes preguntar cosas como:
        • ¿Cuánto me debe Pablo?
        • ¿Quién me debe más?
        • Ventas de hoy / de ayer / del lunes
        • ¿Cuántos cuartos hay?
        • Utilidad del mes
        """
    }
}
