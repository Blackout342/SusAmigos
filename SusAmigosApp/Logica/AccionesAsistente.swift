//
//  AccionesAsistente.swift
//  Lo que el asistente puede HACER (no solo contestar): imprimir un ticket u hoja,
//  y preparar una venta. La venta NUNCA se guarda sola: se abre el formulario ya llenado
//  para que alguien la revise y toque Guardar.
//

import Foundation
import CoreData

/// La tarjeta del chat recuerda si el borrador sigue abierto, ya se guardó o se descartó.
/// El valor que se ve está en ChatAsistente: la copia dentro del mensaje no cambia al hacer scroll.
enum EstadoBorrador: Equatable {
    case pendiente
    case guardado(folio: String?, resumen: String, objectID: NSManagedObjectID)
    case descartado

    /// "✓ Venta guardada · folio 128", o el aviso si después la cancelaron en otra pantalla.
    func linea(etiqueta: String, femenino: Bool, cancelada: Bool) -> String {
        if cancelada { return femenino ? "Guardada · después cancelada" : "Guardado · después cancelado" }
        switch self {
        case .guardado(let folio, _, _):
            let verbo = femenino ? "guardada" : "guardado"
            if let folio, !folio.isEmpty { return "✓ \(etiqueta) \(verbo) · folio \(folio)" }
            return "✓ \(etiqueta) \(verbo)"
        case .descartado:
            return "Descartado"
        case .pendiente:
            return ""
        }
    }

    /// La nota, el gasto o el abono se canceló después, o el contacto se desactivó.
    static func estaCancelado(_ id: NSManagedObjectID, ctx: NSManagedObjectContext) -> Bool {
        guard let obj = try? ctx.existingObject(with: id), !obj.isDeleted else { return false }
        if let c = obj as? Contacto { return !c.activo }
        if let estado = obj.value(forKey: "estado") as? String { return estado == Estado.cancelada }
        return false
    }
}

enum AccionChat {
    case imprimir(titulo: String, reporte: Reporte, formato: FormatoPDF)
    case venta(BorradorVenta)
    case mensaje(Contacto)
    case abono(BorradorAbono)
    case gasto(BorradorGasto)
    case compra(BorradorCompra)
    case contacto(BorradorContacto)
    case ir(Seccion)
}

struct BorradorGasto: Identifiable {
    let id = UUID()
    var estado: EstadoBorrador = .pendiente
    var categoria: CategoriaGasto
    var concepto: String
    var monto: Decimal
    var forma: FormaPago
}

struct BorradorCompra: Identifiable {
    let id = UUID()
    var estado: EstadoBorrador = .pendiente
    var proveedor: Contacto?
    var nombreBuscado: String
    var renglones: [RenglonBorrador]
    var total: Decimal { renglones.reduce(0) { $0 + $1.importe } }
}

struct BorradorContacto: Identifiable {
    let id = UUID()
    var estado: EstadoBorrador = .pendiente
    var tipo: TipoContacto
    var nombre: String
    var telefono: String
}

/// Abono preparado por el asistente (no se guarda solo).
struct BorradorAbono: Identifiable {
    let id = UUID()
    var estado: EstadoBorrador = .pendiente
    let contacto: Contacto
    let tipo: TipoContacto          // .cliente = nos paga · .proveedor = le pagamos
    let monto: Decimal
    let forma: FormaPago
}

struct BorradorVenta: Identifiable {
    let id = UUID()
    var estado: EstadoBorrador = .pendiente
    var cliente: Contacto?
    var nombreBuscado: String
    var renglones: [RenglonBorrador]
    var total: Decimal { renglones.reduce(0) { $0 + $1.importe } }
}

/// Donde las herramientas del modelo dejan la acción para que la pantalla la muestre.
final class BuzonAcciones {
    static let shared = BuzonAcciones()
    var ultima: AccionChat?
    /// Lo que devolvieron las herramientas en esta pregunta (datos exactos).
    var datos: [String] = []
    /// Si el asistente hizo una pregunta ("¿cómo se llama?"), qué estaba haciendo,
    /// para que la siguiente respuesta ("Juan Pablo") complete esa acción.
    var pendiente: PendienteChat?
}

enum PendienteChat {
    case nombreContacto(TipoContacto)
    case nombreAbono(monto: Decimal, forma: FormaPago, aProveedor: Bool?)
    case montoAbono(nombre: String, forma: FormaPago, aProveedor: Bool)
    case montoGasto(CategoriaGasto, concepto: String, forma: FormaPago)
    case ladoAbono(nombre: String, monto: Decimal, forma: FormaPago)
    case nombreMensaje
    case nombreEstadoCuenta(hoja: Bool)
    case nombreVenta(renglones: [RenglonBorrador])
}

enum AccionesChat {
    private static var ctx: NSManagedObjectContext { PersistenceController.shared.contextoActivo }
    private static let cal = Calendar.current

    // MARK: - Imprimir

    /// Ticket (u hoja) de una venta. Sin folio: la última venta.
    /// `folio`: como lo escribe la persona ("15", "A-15").
    static func imprimirVenta(folio: String?, hoja: Bool) -> (String, AccionChat?) {
        let r = Venta.fetchRequest()
        if let folio {
            let c = Folios.candidatos(folio)
            if c.isEmpty { return ("No entendí el folio “\(folio)”.", nil) }
            r.predicate = NSPredicate(format: "folio IN %@", c.map { NSNumber(value: $0) })
        }
        r.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: false)]
        r.fetchLimit = 1
        guard let v = try? ctx.fetch(r).first else {
            return (folio.map { "No encontré la venta con folio \($0)." } ?? "Todavía no hay ventas.", nil)
        }
        let formato: FormatoPDF = hoja ? .carta : .ticket
        let texto = "Listo el \(hoja ? "PDF en hoja" : "ticket") de la venta folio \(v.folioTexto) (\(v.cliente?.nombre ?? "sin cliente"), \(v.total.valor.dinero))."
        return (texto, .imprimir(titulo: "Folio \(v.folioTexto)", reporte: Reportes.ticket(v), formato: formato))
    }

    static func imprimirEstadoDeCuenta(nombre: String, dias: Int, hoja: Bool) -> (String, AccionChat?) {
        let (encontrado, error) = Consultas.unico(nombre)
        guard let c = encontrado else {
            BuzonAcciones.shared.pendiente = .nombreEstadoCuenta(hoja: hoja)
            return (error ?? "¿De quién?", nil)
        }
        let desde = cal.date(byAdding: .day, value: -max(dias, 1), to: .now) ?? .now
        let r = Reportes.estadoDeCuenta(c, desde: desde, hasta: .now)
        let texto = "Listo el estado de cuenta de \(c.nombre ?? "") (últimos \(dias) días). " + Consultas.saldoDe(c)
        return (texto, .imprimir(titulo: "Estado de cuenta", reporte: r, formato: hoja ? .carta : .ticket))
    }

    static func imprimirVentasDelDia(_ dia: Date, hoja: Bool) -> (String, AccionChat?) {
        let r = Reportes.ventasDelDia(dia, ctx: ctx)
        return ("Listo el reporte de ventas de \(Consultas.nombreDia(dia)).",
                .imprimir(titulo: "Ventas del día", reporte: r, formato: hoja ? .carta : .ticket))
    }

    // MARK: - Abonos

    static func forma(_ texto: String) -> FormaPago { formaMencionada(texto) ?? .efectivo }

    /// nil si no se dijo cómo se pagó.
    static func formaMencionada(_ texto: String) -> FormaPago? {
        let t = Consultas.normalizar(texto)
        if t.contains("transfer") || t.contains("deposit") || t.contains("spei") { return .transferencia }
        if t.contains("cheque") { return .cheque }
        if t.contains("tarjeta") || t.contains("terminal") { return .tarjeta }
        if t.contains("efectivo") { return .efectivo }
        return nil
    }

    /// De qué lado va el abono. Con alguien que es cliente y proveedor manda lo que dijo la persona.
    static func lado(_ c: Contacto, aProveedor: Bool?) -> TipoContacto {
        c.esAmbos ? (aProveedor == true ? .proveedor : .cliente) : c.tipoContacto
    }

    /// Prepara (no guarda) un cobro a cliente o un pago a proveedor.
    static func prepararAbono(nombre: String, monto: Decimal, forma: FormaPago, aProveedor: Bool?) -> (String, AccionChat?) {
        let tipoBuscado: TipoContacto? = aProveedor.map { $0 ? .proveedor : .cliente }
        var (encontrado, error) = Consultas.unico(nombre, tipo: tipoBuscado)
        if encontrado == nil && tipoBuscado != nil { (encontrado, error) = Consultas.unico(nombre) }   // por si se equivocó de lado
        guard let c = encontrado else {
            BuzonAcciones.shared.pendiente = .nombreAbono(monto: monto, forma: forma, aProveedor: aProveedor)
            return (error ?? "¿De quién es el abono?", nil)
        }
        // Es cliente y proveedor y no se dijo quién pagó: se pregunta, porque de un lado sube y del otro baja.
        if c.esAmbos, aProveedor == nil {
            BuzonAcciones.shared.pendiente = .ladoAbono(nombre: c.nombre ?? "", monto: monto, forma: forma)
            return ("\(c.nombre ?? "") es cliente y proveedor. ¿Nos pagó o le pagamos?", nil)
        }
        let tipo = lado(c, aProveedor: aProveedor)
        let saldo = c.esAmbos ? c.saldoComo(tipo) : c.saldo
        guard monto > 0 else {
            BuzonAcciones.shared.pendiente = .montoAbono(nombre: c.nombre ?? "", forma: forma, aProveedor: tipo == .proveedor)
            return ("¿De cuánto es el \(tipo == .cliente ? "abono" : "pago")? \(c.nombre ?? "") \(tipo == .cliente ? "debe" : "tiene un saldo de") \(saldo.dinero).", nil)
        }
        let queda = saldo - monto
        var t = tipo == .cliente
            ? "Preparé el abono de \(c.nombre ?? ""): \(monto.dinero) en \(forma.titulo.lowercased()). Debía \(saldo.dinero) y le quedaría \(queda.dinero)."
            : "Preparé el pago a \(c.nombre ?? "") (proveedor): \(monto.dinero) en \(forma.titulo.lowercased()). Le debíamos \(saldo.dinero) y quedaría \(queda.dinero)."
        if queda < 0 { t += " Ojo: es más de lo que \(tipo == .cliente ? "debe" : "le debemos")." }
        t += " Revísalo y toca Guardar."
        return (t, .abono(BorradorAbono(contacto: c, tipo: tipo, monto: monto, forma: forma)))
    }

    // MARK: - Gastos

    static func categoria(_ texto: String) -> CategoriaGasto {
        let t = Consultas.normalizar(texto)
        if t.contains("diesel") || t.contains("gasolina") || t.contains("combustible") { return .diesel }
        if t.contains("luz") || t.contains("cfe") || t.contains("electric") { return .luz }
        if t.contains("comida") || t.contains("lonche") || t.contains("taco") || t.contains("almuerzo") { return .comida }
        if t.contains("arreglo") || t.contains("reparacion") || t.contains("taller") || t.contains("compostura") || t.contains("refaccion") { return .arreglos }
        if t.range(of: #"\bgas\b|tanque|cilindro"#, options: .regularExpression) != nil { return .gas }
        return .otro
    }

    static func prepararGasto(categoria c: CategoriaGasto, concepto: String, monto: Decimal, forma f: FormaPago) -> (String, AccionChat?) {
        guard monto > 0 else {
            BuzonAcciones.shared.pendiente = .montoGasto(c, concepto: concepto, forma: f)
            return ("¿De cuánto fue el gasto de \(c.titulo.lowercased())?", nil)
        }
        let b = BorradorGasto(categoria: c, concepto: concepto, monto: monto, forma: f)
        return ("Preparé el gasto de \(c.titulo.lowercased())\(concepto.isEmpty ? "" : " (\(concepto))"): \(monto.dinero) en \(f.titulo.lowercased()). Revísalo y toca Guardar.", .gasto(b))
    }

    // MARK: - Compras

    static func prepararCompra(proveedor nombre: String, renglones: [RenglonBorrador]) -> (String, AccionChat?) {
        let p = Consultas.unico(nombre, tipo: .proveedor).0
        var rs = renglones.filter { $0.kilos > 0 || ($0.producto.usaCuartos && $0.cuartos > 0) }
        if rs.isEmpty { rs = [RenglonBorrador()] }
        let b = BorradorCompra(proveedor: p, nombreBuscado: nombre, renglones: rs)
        var t = p == nil ? "No encontré al proveedor “\(nombre)”; elígelo en el formulario. "
                         : "Preparé la compra a \(p?.nombre ?? ""). "
        t += rs.map(\.descripcion).joined(separator: "; ")
        if b.total > 0 { t += ". Total \(b.total.dinero)." }
        t += rs.contains { $0.kilos <= 0 || $0.precioKilo <= 0 } ? " Faltan kilos o precio: complétalos y guarda." : " Revísala y toca Guardar."
        return (t, .compra(b))
    }

    // MARK: - Nuevo cliente / proveedor

    static func prepararContacto(tipo: TipoContacto, nombre: String, telefono: String) -> (String, AccionChat?) {
        let n = nombre.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else {
            BuzonAcciones.shared.pendiente = .nombreContacto(tipo)
            return ("¿Cómo se llama el \(tipo.titulo.lowercased()) nuevo? (puedes poner también su teléfono)", nil)
        }
        if let ya = Consultas.buscarPorNombre(n, tipo: tipo).first, Consultas.normalizar(ya.nombre ?? "") == Consultas.normalizar(n) {
            return ("\(ya.nombre ?? "") ya existe como \(tipo.titulo.lowercased()).", nil)
        }
        return ("Preparé el \(tipo.titulo.lowercased()) nuevo: \(n)\(telefono.isEmpty ? "" : ", tel. \(telefono)"). Revisa los datos y toca Guardar.",
                .contacto(BorradorContacto(tipo: tipo, nombre: n, telefono: telefono)))
    }

    // MARK: - Mensaje

    static func mensaje(para nombre: String) -> (String, AccionChat?) {
        let (encontrado, error) = Consultas.unico(nombre)
        guard let c = encontrado else {
            BuzonAcciones.shared.pendiente = .nombreMensaje
            return ((error ?? "¿A quién?") + " ¿A quién le mando el mensaje?", nil)
        }
        let t = c.saldo > 0 && c.tipoContacto == .cliente
            ? "Preparé un mensaje de cobro para \(c.nombre ?? "") (debe \(c.saldo.dinero)). Revísalo y mándalo por WhatsApp."
            : "Preparé un mensaje para \(c.nombre ?? ""). Revísalo y mándalo por WhatsApp."
        return (t, .mensaje(c))
    }

    /// Después de una respuesta sobre deudas, ofrece mandarle mensaje al cliente del que se habló
    /// (o al que más debe).
    static func sugerirMensaje(_ pregunta: String) -> AccionChat? {
        let q = Consultas.normalizar(pregunta)
        guard ["debe", "deuda", "saldo", "adeud", "cobr"].contains(where: { q.contains($0) }),
              !q.contains("debemos"), !q.contains("proveedor") else { return nil }
        if let c = Consultas.buscarContactos(pregunta, tipo: .cliente).first {
            return c.saldo > 0 ? .mensaje(c) : nil
        }
        return mayorDeudor().map { .mensaje($0) }
    }

    static func mayorDeudor() -> Contacto? {
        let r = Contacto.fetchRequest()
        r.predicate = Contacto.predicado(.cliente)
        return ((try? ctx.fetch(r)) ?? []).filter { $0.saldo > 0 }.max { $0.saldo < $1.saldo }
    }

    // MARK: - Venta

    static func producto(_ texto: String) -> Producto {
        let t = Consultas.normalizar(texto)
        if t.contains("puerco") || t.contains("cerdo") { return .puerco }
        if t.contains("suelt") || t.contains("kilo") && !t.contains("cuarto") { return .kilosRes }
        return .cuartoRes
    }

    /// Prepara (no guarda) una venta. Si falta el precio, usa el último que se le dio a ese cliente.
    static func prepararVenta(cliente nombre: String, renglones: [RenglonBorrador]) -> (String, AccionChat?) {
        let (c, error) = Consultas.unico(nombre, tipo: .cliente)
        if c == nil, !nombre.trimmingCharacters(in: .whitespaces).isEmpty, let error, error.hasPrefix("Hay") {
            BuzonAcciones.shared.pendiente = .nombreVenta(renglones: renglones)
            return (error, nil)
        }
        var rs = renglones.filter { $0.kilos > 0 || ($0.producto.usaCuartos && $0.cuartos > 0) }
        if rs.isEmpty { rs = [RenglonBorrador()] }
        for i in rs.indices where rs[i].precioKilo <= 0 {
            if let c, let p = c.ultimoPrecio(rs[i].producto) { rs[i].precioKilo = p }
        }
        let b = BorradorVenta(cliente: c, nombreBuscado: nombre, renglones: rs)
        var texto = c == nil
            ? "No encontré al cliente “\(nombre)”; elígelo en el formulario. "
            : "Preparé la venta para \(c?.nombre ?? ""). "
        texto += rs.map(\.descripcion).joined(separator: "; ")
        if b.total > 0 { texto += ". Total \(b.total.dinero)." }
        let faltan = rs.contains { $0.kilos <= 0 || $0.precioKilo <= 0 }
        texto += faltan ? " Faltan kilos o precio: complétalos y guarda." : " Revísala y toca Guardar."
        return (texto, .venta(b))
    }

    // MARK: - Respuestas a una pregunta del asistente

    /// "5 mil" → 5000, "1,200.50" → 1200.5
    static func monto(en texto: String) -> Decimal {
        let t = Consultas.normalizar(texto).replacingOccurrences(of: ",", with: "")
        guard let r = t.range(of: #"\d+(\.\d+)?"#, options: .regularExpression),
              var n = Decimal(string: String(t[r]), locale: Locale(identifier: "en_US_POSIX")) else { return 0 }
        if t.range(of: #"\d\s*mil\b"#, options: .regularExpression) != nil && n < 1000 { n *= 1000 }
        return n
    }

    /// La persona contestó lo que el asistente preguntó. Devuelve nil si en realidad es otra orden.
    static func continuar(_ p: PendienteChat, _ respuesta: String) -> (String, AccionChat?)? {
        let q = Consultas.normalizar(respuesta)
        let palabras = q.split(separator: " ").count
        let pareceOrden = ["venta", "vende", "compra", "abon", "gast", "imprim", "cuanto", "quien", "debe",
                           "inventario", "cierre", "agrega", "registra", "manda", "?"].contains { q.contains($0) }
        if pareceOrden && palabras > 3 { return nil }
        if ["no", "cancela", "olvidalo", "nada", "dejalo"].contains(q) { return ("Va, lo dejamos.", nil) }

        switch p {
        case .nombreContacto(let tipo):
            let tel = respuesta.filter(\.isNumber)
            let nombre = respuesta.filter { !$0.isNumber }
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return prepararContacto(tipo: tipo, nombre: nombre.capitalized, telefono: tel.count >= 7 ? tel : "")
        case .nombreAbono(let m, let f, let aProv):
            let nuevoMonto = m > 0 ? m : monto(en: respuesta)
            let nombre = respuesta.filter { !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return prepararAbono(nombre: nombre, monto: nuevoMonto, forma: f, aProveedor: aProv)
        case .ladoAbono(let nombre, let m, let f):
            let pagamos = q.contains("le pag") || q.contains("pagamos") || q.contains("nosotros")
            guard pagamos || q.contains("nos") || q.contains("abon") || q.contains("cobr") || q.contains("el ") else { return nil }
            return prepararAbono(nombre: nombre, monto: m, forma: f, aProveedor: pagamos)
        case .montoAbono(let nombre, let f, let aProv):
            let m = monto(en: respuesta)
            guard m > 0 else { return nil }
            return prepararAbono(nombre: nombre, monto: m, forma: formaMencionada(q) ?? f, aProveedor: aProv)
        case .montoGasto(let c, let concepto, let f):
            let m = monto(en: respuesta)
            guard m > 0 else { return nil }
            return prepararGasto(categoria: c, concepto: concepto, monto: m, forma: formaMencionada(q) ?? f)
        case .nombreMensaje:
            return mensaje(para: respuesta)
        case .nombreEstadoCuenta(let hoja):
            return imprimirEstadoDeCuenta(nombre: respuesta, dias: 30, hoja: hoja)
        case .nombreVenta(let rs):
            return prepararVenta(cliente: respuesta, renglones: rs)
        }
    }

    // MARK: - Modo básico: entiende órdenes sencillas

    /// Quién se menciona en la pregunta. Si hay varios posibles, devuelve el mensaje para preguntar cuál.
    private static func mencionado(_ pregunta: String, tipo: TipoContacto? = nil) -> (nombre: String, duda: String?) {
        let lista = Consultas.buscarContactos(pregunta, tipo: tipo)
        if lista.count > 1 {
            let nombres = lista.prefix(4).compactMap(\.nombre).joined(separator: ", ")
            return ("", "¿Cuál de ellos? \(nombres)")
        }
        return (lista.first?.nombre ?? "", nil)
    }

    /// "imprime el ticket del folio 12", "hoja del estado de cuenta de Pablo",
    /// "registra venta a Pablo 2 cuartos 90 kg a 120"...
    static func interpretar(_ pregunta: String) -> (String, AccionChat?)? {
        let q = Consultas.normalizar(pregunta).replacingOccurrences(of: ",", with: "")
        let tiene: ([String]) -> Bool = { $0.contains { q.contains($0) } }
        let hoja = tiene(["hoja", "pdf", "carta"])

        // Abrir una sección: "abre inventario", "llévame a caja"
        if tiene(["abre ", "abrir ", "llevame a", "ir a ", "vete a", "muestrame "]) {
            for s in Seccion.allCases where q.contains(Consultas.normalizar(s.titulo)) {
                return ("Abriendo \(s.titulo).", .ir(s))
            }
        }

        // Cierre del día
        if tiene(["cierre", "cerrar el dia", "como cerramos", "como nos fue"]) {
            let r = CierreDia.calcular(Consultas.fecha(pregunta), ctx: ctx)
            return (CierreDia.textoNotificacion(r),
                    .imprimir(titulo: "Cierre del día", reporte: CierreDia.reporte(r), formato: hoja ? .carta : .ticket))
        }

        // Nuevo cliente / proveedor: "agrega un cliente nuevo Juan Pérez 8112345678"
        if q.range(of: #"(agrega|nuevo|nueva|registra|da de alta|alta)\b.*\b(cliente|proveedor)"#, options: .regularExpression) != nil
            && !tiene(["venta", "compra", "abon", "gasto", "pago", "mensaje", "debe"]) {
            let tipo: TipoContacto = q.contains("proveedor") ? .proveedor : .cliente
            let tel = String(q.filter(\.isNumber))
            var nombre = pregunta
            for quitar in ["agrega", "agregar", "registra", "registrar", "da de alta", "dar de alta", "alta", "un", "una", "nuevo", "nueva",
                           "cliente", "proveedor", "llamado", "llamada", "que se llama", "a", "al", "de", "con", "tel", "telefono", "teléfono", ":", ","] {
                nombre = nombre.replacingOccurrences(of: #"(?i)(^|\s)"# + NSRegularExpression.escapedPattern(for: quitar) + #"(?=\s|$)"#,
                                                     with: " ", options: .regularExpression)
            }
            nombre = nombre.filter { !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return prepararContacto(tipo: tipo, nombre: nombre.capitalized, telefono: tel.count >= 7 ? tel : "")
        }

        // Gastos: "gasté 1,200 de diésel", "gasto de luz 850 transferencia"
        if ["gaste", "gasto", "gastamos", "pague la luz", "pague el gas", "cargue diesel", "echamos diesel"].contains(where: { q.contains($0) })
            && q.contains(where: \.isNumber) && !q.contains("cuanto") && !q.contains("cuales") {
            var m = numero(despuesDe: #"(de|por|gaste|gastamos|gasto|en)\s+\$?\s*"#, en: q)
                ?? numero(antesDe: #"\s*(pesos|varos|mil)?"#, en: q) ?? 0
            if q.range(of: #"\d+\s*mil\b"#, options: .regularExpression) != nil && m < 1000 { m *= 1000 }
            let c = categoria(pregunta)
            return prepararGasto(categoria: c, concepto: c == .otro ? pregunta : "", monto: m, forma: forma(pregunta))
        }

        // Compras: "compra a Carnes del Norte de 4 cuartos 380 kg a 95"
        if q.range(of: #"^(registra|anota|nueva|haz|hazme|captura)?\s*(una )?compra\b|\bcompramos\b|\ble compre\b"#, options: .regularExpression) != nil
            && q.contains(where: \.isNumber) {
            let prov = mencionado(pregunta, tipo: .proveedor).nombre
            var r = RenglonBorrador(producto: producto(pregunta))
            if let n = numero(antesDe: #"\s*cuartos?"#, en: q) { r.cuartos = max(1, Int(truncating: n as NSNumber)) }
            if let k = numero(antesDe: #"\s*(kg|kgs|kilos?)"#, en: q) { r.kilos = k }
            if let p = numero(despuesDe: #"\b(a|precio|en)\s+\$?\s*"#, en: q) { r.precioKilo = p }
            return prepararCompra(proveedor: prov, renglones: [r])
        }

        // Abonos: "Pablo abonó 5000", "registra un abono de Pablo de 2,000 en transferencia",
        // "le pagamos 10000 a Carnes del Norte"
        if ["abono", "abona", "pago ", "pago de", "pagó", "pagamos", "le pague", "cobre", "cobramos"].contains(where: { q.contains(Consultas.normalizar($0)) })
            && !q.contains("cuanto") && !q.contains("cuando") && !q.contains("ultimo") && !q.contains("debe")
            && q.contains(where: \.isNumber) {
            let monto = numero(despuesDe: #"(de|con|por|abono|abona|pago|pagamos|pague|cobre|cobramos|\$)\s*\$?\s*"#, en: q)
                ?? numero(antesDe: #"\s*(pesos|varos|mil)?"#, en: q) ?? 0
            var m = monto
            if q.range(of: #"\d+\s*mil\b"#, options: .regularExpression) != nil && m < 1000 { m *= 1000 }
            let aProveedor: Bool? = (q.contains("pagamos") || q.contains("le pague") || q.contains("proveedor")) ? true
                : (q.contains("abono") || q.contains("cobr")) ? false : nil
            let (nombre, duda) = mencionado(pregunta)
            if nombre.isEmpty {
                BuzonAcciones.shared.pendiente = .nombreAbono(monto: m, forma: forma(pregunta), aProveedor: aProveedor)
                return (duda ?? "¿De quién es el abono?", nil)
            }
            return prepararAbono(nombre: nombre, monto: m, forma: forma(pregunta), aProveedor: aProveedor)
        }

        // Mandar mensaje: "mándale mensaje a Pablo", "escríbele a Pablo"
        if ["manda", "mandale", "envia", "enviale", "escribele", "mensaje a", "whatsapp"].contains(where: { q.contains($0) }) {
            let (nombre, duda) = mencionado(pregunta)
            if !nombre.isEmpty { return mensaje(para: nombre) }
            if duda == nil, q.contains("debe") || q.contains("deuda"), let c = mayorDeudor() { return mensaje(para: c.nombre ?? "") }
            BuzonAcciones.shared.pendiente = .nombreMensaje
            return (duda ?? "¿A quién le mando el mensaje?", nil)
        }

        // Registrar venta (órdenes, no preguntas como "¿cuánto vendimos?")
        let ordenesVenta = ["registra", "anota", "apunta", "nueva venta", "hazme una venta", "haz una venta",
                            "crea una venta", "vendele", "vende ", "agrega una venta", "captura"]
        if ordenesVenta.contains(where: { q.hasPrefix($0) || q.contains(" " + $0) })
            && !tiene(["compra", "gasto", "abon", "pago", "cliente nuevo", "proveedor nuevo", "mensaje"]) {
            let (cliente, duda) = mencionado(pregunta, tipo: .cliente)
            var r = RenglonBorrador(producto: producto(pregunta))
            if let n = numero(antesDe: #"\s*cuartos?"#, en: q) { r.cuartos = max(1, Int(truncating: n as NSNumber)) }
            if let k = numero(antesDe: #"\s*(kg|kgs|kilos?)"#, en: q) { r.kilos = k }
            if let p = numero(despuesDe: #"\b(a|precio|en)\s+\$?\s*"#, en: q) ?? numero(despuesDe: #"\$\s*"#, en: q) { r.precioKilo = p }
            if let duda {
                BuzonAcciones.shared.pendiente = .nombreVenta(renglones: [r])
                return (duda, nil)
            }
            return prepararVenta(cliente: cliente, renglones: [r])
        }

        guard tiene(["imprim", "ticket", "hoja", "pdf"]) else { return nil }
        if let r = q.range(of: #"(folio|nota|venta)\s*(#|numero|no\.?)?\s*([a-z]\s*-?\s*)?\d+"#, options: .regularExpression) {
            let trozo = String(q[r]).replacingOccurrences(of: #"^(folio|nota|venta)\s*(#|numero|no\.?)?\s*"#, with: "", options: .regularExpression)
            return imprimirVenta(folio: trozo, hoja: hoja)
        }
        if tiene(["estado de cuenta", "cuenta de", "saldo de"]) || !Consultas.buscarContactos(pregunta).isEmpty {
            let (nombre, duda) = mencionado(pregunta)
            if !nombre.isEmpty { return imprimirEstadoDeCuenta(nombre: nombre, dias: tiene(["semana"]) ? 7 : 30, hoja: hoja) }
            if tiene(["estado de cuenta"]) {
                BuzonAcciones.shared.pendiente = .nombreEstadoCuenta(hoja: hoja)
                return (duda ?? "¿De quién es el estado de cuenta?", nil)
            }
        }
        if tiene(["compras y ventas", "ventas y compras"]) {
            let d = Consultas.fecha(pregunta)
            return ("Listo el reporte de compras y ventas de \(Consultas.nombreDia(d)).",
                    .imprimir(titulo: "Compras y ventas", reporte: Reportes.comprasYVentas(d, ctx: ctx), formato: hoja ? .carta : .ticket))
        }
        if tiene(["ventas", "del dia", "de hoy", "de ayer", "corte"]) {
            return imprimirVentasDelDia(Consultas.fecha(pregunta), hoja: hoja)
        }
        return imprimirVenta(folio: nil, hoja: hoja)   // "imprime el ticket" → la última venta
    }

    private static func numero(antesDe sufijo: String, en t: String) -> Decimal? {
        guard let r = t.range(of: #"(\d+(\.\d+)?)"# + sufijo, options: .regularExpression) else { return nil }
        let s = t[r].prefix { $0.isNumber || $0 == "." }
        return Decimal(string: String(s), locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func numero(despuesDe prefijo: String, en t: String) -> Decimal? {
        guard let r = t.range(of: prefijo + #"\d+(\.\d+)?(?!\d|\.\d|\s*(cuarto|kg|kilo))"#, options: .regularExpression) else { return nil }
        let trozo = t[r]
        guard let i = trozo.firstIndex(where: \.isNumber) else { return nil }
        let s = trozo[i...].prefix { $0.isNumber || $0 == "." }
        return Decimal(string: String(s), locale: Locale(identifier: "en_US_POSIX"))
    }
}
