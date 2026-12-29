//
//  Avisos.swift
//  4) Mensaje de cobro listo para WhatsApp.
//  5) Avisos inteligentes del negocio (se calculan con reglas; con Apple Intelligence
//     el mensaje de cobro se redacta más natural).
//

import Foundation
import CoreData
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Mensaje de cobro

enum MensajeCobro {
    /// Texto base, siempre correcto (las cifras salen de la base, no de la IA).
    static func plantilla(_ c: Contacto) -> String {
        let nombre = (c.nombre ?? "").split(separator: " ").first.map(String.init) ?? ""
        let negocio = PersistenceController.shared.nombreVisible
        guard c.saldo > 0 else {
            return "Hola \(nombre), buen día. Le escribimos de \(negocio). "
        }
        var t = "Hola \(nombre), buen día. Le escribimos de \(negocio) para recordarle que su saldo pendiente es de \(c.saldo.dinero)."
        if let u = c.ultimoAbono {
            t += " Su último abono fue el \(u.formatted(.dateTime.day().month(.wide)))."
        }
        t += " Cuando pueda abonar se lo agradecemos mucho. ¡Saludos!"
        return t
    }

    /// Con Apple Intelligence: misma información, redactada más natural. Si falla, la plantilla.
    static func generar(_ c: Contacto) async -> String {
        let base = plantilla(c)
        guard c.saldo > 0 else { return base }   // mensaje libre: lo escribe la persona
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let s = LanguageModelSession(instructions: """
                Reescribe mensajes de WhatsApp para cobrar a clientes de una carnicería en México. \
                Tono amable, respetuoso y breve (máximo 3 frases). Usa EXACTAMENTE las mismas cantidades, \
                fechas y nombres; no agregues datos nuevos. Responde solo con el mensaje.
                """)
            if let r = try? await s.respond(to: base) {
                let texto = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                // Seguridad: el saldo tiene que seguir apareciendo tal cual.
                if texto.contains(c.saldo.dinero) { return texto }
            }
        }
        #endif
        return base
    }

    /// Enlace para abrir WhatsApp con el mensaje (número de México a 10 dígitos → 52).
    static func whatsapp(_ telefono: String?, _ texto: String) -> URL? {
        var n = (telefono ?? "").filter(\.isNumber)
        guard !n.isEmpty else { return nil }
        if n.count == 10 { n = "52" + n }
        var permitidos = CharacterSet.urlQueryAllowed
        permitidos.remove(charactersIn: "&+=#?")   // si no, WhatsApp corta el mensaje
        let q = texto.addingPercentEncoding(withAllowedCharacters: permitidos) ?? ""
        return URL(string: "https://wa.me/\(n)?text=\(q)")
    }
}

// MARK: - Avisos

struct Aviso: Identifiable {
    enum Tipo { case respaldo, datos, cobro, precio, inventario, folio }
    let id = UUID()
    let tipo: Tipo
    let titulo: String
    let detalle: String
    var contacto: Contacto? = nil

    var icono: String {
        switch tipo {
        case .respaldo: "externaldrive.badge.exclamationmark"
        case .datos: "exclamationmark.triangle"
        case .cobro: "person.crop.circle.badge.exclamationmark"
        case .precio: "chart.line.uptrend.xyaxis"
        case .inventario: "square.grid.2x2"
        case .folio: "number"
        }
    }
}

enum Avisos {
    static let diasSinAbonar = 15

    static func calcular(ctx: NSManagedObjectContext) -> [Aviso] {
        var lista: [Aviso] = []
        let cal = Calendar.current
        let hoy = cal.startOfDay(for: .now)

        // 0) La copia fuera del equipo. La cuida el dueño, no los invitados.
        let p = PersistenceController.shared
        if !p.enDemo, !p.esInvitado, let r = RespaldoAutomatico.shared.aviso {
            lista.append(Aviso(tipo: .respaldo, titulo: r.titulo, detalle: r.detalle))
        }

        for texto in Integridad.shared.pendientes.prefix(3) where !p.enDemo {
            lista.append(Aviso(tipo: .datos, titulo: "Revisa una nota", detalle: texto))
        }

        // 1) Clientes que deben y llevan mucho sin abonar (o cuya deuda creció en 30 días).
        let rc = Contacto.fetchRequest()
        rc.predicate = Contacto.predicado(.cliente)
        var cobros: [(Aviso, Decimal)] = []
        for c in (try? ctx.fetch(rc)) ?? [] {
            let s = c.saldo
            guard s > 0 else { continue }
            let ultimo = c.ultimoAbono
            let dias = ultimo.map { cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: hoy).day ?? 0 }
            let hace30 = cal.date(byAdding: .day, value: -30, to: hoy) ?? hoy
            let antes = c.saldo(antesDe: hace30)
            let crecio = antes > 0 && s > antes * Decimal(1.25)
            guard (dias ?? 999) >= diasSinAbonar || crecio else { continue }
            let nombre = c.nombre ?? "Cliente"
            var detalle = "Debe \(s.dinero)"
            if let dias { detalle += dias >= diasSinAbonar ? " · \(dias) días sin abonar" : "" }
            else { detalle += " · nunca ha abonado" }
            if crecio { detalle += " · su deuda creció desde \(antes.dinero)" }
            cobros.append((Aviso(tipo: .cobro, titulo: nombre, detalle: detalle, contacto: c), s))
        }
        lista += cobros.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)

        // 2) Precio promedio por kilo de esta semana contra la anterior.
        func precioKg(desde: Date, hasta: Date) -> Decimal? {
            let r = Venta.fetchRequest()
            r.predicate = NSPredicate(format: "fecha >= %@ AND fecha < %@ AND estado != 'cancelada'", desde as NSDate, hasta as NSDate)
            var kilos: Decimal = 0, total: Decimal = 0
            for v in (try? ctx.fetch(r)) ?? [] {
                for l in v.lineasArray where GrupoCarne.de(l.productoTipo) == .res { kilos += l.kilos.valor; total += l.importe.valor }
            }
            return kilos > 0 ? total / kilos : nil
        }
        let manana = cal.date(byAdding: .day, value: 1, to: hoy) ?? hoy
        let hace7 = cal.date(byAdding: .day, value: -6, to: hoy) ?? hoy
        let hace14 = cal.date(byAdding: .day, value: -13, to: hoy) ?? hoy
        if let ahora = precioKg(desde: hace7, hasta: manana), let antes = precioKg(desde: hace14, hasta: hace7), antes > 0 {
            let cambio = ((ahora - antes) / antes * 100).double
            if abs(cambio) >= 5 {
                lista.append(Aviso(tipo: .precio,
                                   titulo: cambio > 0 ? "El precio de la res subió \(Int(cambio.rounded()))%" : "El precio de la res bajó \(Int((-cambio).rounded()))%",
                                   detalle: "Promedio esta semana \(ahora.redondeado.dinero)/kg contra \(antes.redondeado.dinero)/kg la anterior"))
            }
        }

        // 3) Inventario: ¿para cuántos días alcanza?
        let existencia = Calculos.existenciaCuartos(ctx: ctx)
        let rl = Linea.fetchRequest()
        rl.predicate = NSPredicate(format: "producto == 'cuartoRes' AND venta != nil AND venta.estado != 'cancelada' AND venta.fecha >= %@", hace7 as NSDate)
        var vendidos = 0
        for l in (try? ctx.fetch(rl)) ?? [] where l.vigente { vendidos += Int(l.cuartos) }
        let porDia = Double(vendidos) / 7
        if existencia < 0 {
            lista.append(Aviso(tipo: .inventario, titulo: "Inventario en negativo",
                               detalle: "Faltan \(cuartosTexto(-existencia)). Puede faltar registrar una compra."))
        } else if porDia > 0 {
            let dias = Double(existencia) / porDia
            if dias < 2 {
                lista.append(Aviso(tipo: .inventario,
                                   titulo: existencia == 0 ? "Sin cuartos en existencia" : String(format: "El inventario alcanza para %.1f días", dias),
                                   detalle: "Hay \(cuartosTexto(existencia)) y se venden \(String(format: "%.1f", porDia)) al día"))
            }
        }

        // 4) Folios repetidos (pasa si dos teléfonos registran sin internet a la vez).
        let rv = Venta.fetchRequest()
        rv.predicate = NSPredicate(format: "fecha >= %@", (cal.date(byAdding: .day, value: -60, to: hoy) ?? hoy) as NSDate)
        var vistos: [Int64: Int] = [:]
        for v in (try? ctx.fetch(rv)) ?? [] { vistos[v.folio, default: 0] += 1 }
        let repetidos = vistos.filter { $0.value > 1 }.keys.sorted()
        if !repetidos.isEmpty {
            lista.append(Aviso(tipo: .folio, titulo: "Folios de venta repetidos",
                               detalle: "Folio " + repetidos.prefix(5).map { Folios.texto($0) }.joined(separator: ", ")
                                    + ". Revisa en Ventas; pasa al capturar en dos teléfonos sin internet."))
        }
        return lista
    }
}
