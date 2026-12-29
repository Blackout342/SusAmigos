//
//  Asistente.swift
//  Preguntas en lenguaje normal con Apple Intelligence (Foundation Models, en el dispositivo,
//  sin internet). El modelo NO inventa cifras: llama a las herramientas de abajo, que leen
//  la base de datos con `Consultas`. Sin Apple Intelligence se usa el modo básico.
//

import Foundation
import Observation
import CoreData
#if canImport(FoundationModels)
import FoundationModels
#endif

struct MensajeChat: Identifiable {
    let id = UUID()
    let deUsuario: Bool
    var texto: String
    var conIA = false
    var accion: AccionChat? = nil
}

@Observable
final class ChatAsistente {
    var mensajes: [MensajeChat] = []
    var pensando = false
    /// Estado vivo de cada tarjeta, por id del borrador. Sobrevive al scroll y a que la vista se redibuje.
    var estadosBorrador: [UUID: EstadoBorrador] = [:]
    @ObservationIgnored private var sesion: AnyObject?

    /// ¿Hay Apple Intelligence en este equipo?
    var conIA: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// Por qué no está disponible (para mostrarlo).
    var motivoSinIA: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return ""
            case .unavailable(.deviceNotEligible): return "Este equipo no tiene Apple Intelligence."
            case .unavailable(.appleIntelligenceNotEnabled): return "Activa Apple Intelligence en Ajustes del sistema para respuestas más completas."
            case .unavailable(.modelNotReady): return "Apple Intelligence se está descargando; mientras, se usa el modo básico."
            case .unavailable: return "Apple Intelligence no está disponible."
            }
        }
        #endif
        return "Requiere iOS 26 o macOS 26 con Apple Intelligence."
    }

    func nuevaConversacion() {
        mensajes = []
        estadosBorrador = [:]
        sesion = nil
    }

    /// El diccionario manda. Si todavía no hay nada guardado, se usa el estado inicial del borrador.
    func estado(de id: UUID, inicial: EstadoBorrador = .pendiente) -> EstadoBorrador {
        estadosBorrador[id] ?? inicial
    }

    func marcarGuardado(_ id: UUID, folio: String?, resumen: String, objeto: NSManagedObject) {
        estadosBorrador[id] = .guardado(folio: folio, resumen: resumen, objectID: objeto.objectID)
    }

    func descartarBorrador(_ id: UUID) {
        estadosBorrador[id] = .descartado
    }

    /// Texto del asistente después de guardar. No llama al modelo: la cifra ya está en la base.
    func confirmar(_ texto: String) {
        mensajes.append(MensajeChat(deUsuario: false, texto: texto))
    }

    @MainActor
    func preguntar(_ texto: String) async {
        let p = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !pensando else { return }
        mensajes.append(MensajeChat(deUsuario: true, texto: p))
        pensando = true
        defer { pensando = false }

        // ¿Es la respuesta a algo que preguntó el asistente? ("¿Cómo se llama?" → "Juan Pablo")
        if let pend = BuzonAcciones.shared.pendiente {
            BuzonAcciones.shared.pendiente = nil
            if let (texto, accion) = AccionesChat.continuar(pend, p) {
                mensajes.append(MensajeChat(deUsuario: false, texto: texto, conIA: conIA, accion: accion))
                return
            }
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            BuzonAcciones.shared.ultima = nil
            BuzonAcciones.shared.datos = []
            if let r = await responderConIA(p) {
                let accion = BuzonAcciones.shared.ultima ?? AccionesChat.sugerirMensaje(p)
                let datos = BuzonAcciones.shared.datos
                let pendienteIA = BuzonAcciones.shared.pendiente
                BuzonAcciones.shared.ultima = nil
                BuzonAcciones.shared.datos = []
                defer { if BuzonAcciones.shared.pendiente == nil { BuzonAcciones.shared.pendiente = pendienteIA } }
                // Si se consultaron datos, se muestran EXACTOS (con nombres y cantidades);
                // el modelo solo entiende la pregunta, no reescribe las cifras.
                if !datos.isEmpty {
                    mensajes.append(MensajeChat(deUsuario: false, texto: datos.joined(separator: "\n\n"),
                                                conIA: true, accion: accion))
                    return
                }
                // No consultó datos: si el modo básico sí sabe contestar con cifras reales, se usa ese
                // (evita respuestas vagas como "los clientes deben menos que los proveedores").
                if AccionesChat.interpretar(p) == nil && Consultas.responder(p).hasPrefix("No entendí") {
                    mensajes.append(MensajeChat(deUsuario: false, texto: r, conIA: true, accion: accion))
                    return
                }
            }
        }
        #endif
        // Modo básico: primero órdenes (imprimir / registrar venta), luego preguntas.
        if let (texto, accion) = AccionesChat.interpretar(p) {
            mensajes.append(MensajeChat(deUsuario: false, texto: texto, accion: accion))
        } else {
            mensajes.append(MensajeChat(deUsuario: false, texto: Consultas.responder(p),
                                        accion: AccionesChat.sugerirMensaje(p)))
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, macOS 26.0, *)
    @MainActor
    private func responderConIA(_ p: String) async -> String? {
        for intento in 0..<2 {
            let s = (sesion as? LanguageModelSession) ?? Self.crearSesion()
            sesion = s
            do {
                let r = try await s.respond(to: p)
                return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
                sesion = nil   // la plática se hizo muy larga: empieza una nueva y reintenta
                if intento == 0 { continue }
            } catch {
                sesion = nil
                return nil     // cualquier otro problema → modo básico
            }
        }
        return nil
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func crearSesion() -> LanguageModelSession {
        let hoy = Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        return LanguageModelSession(
            tools: [HerramientaSaldo(), HerramientaDeudores(), HerramientaDia(),
                    HerramientaCliente(), HerramientaInventario(), HerramientaMes(),
                    HerramientaImprimir(), HerramientaVenta(), HerramientaMejoresClientes(),
                    HerramientaMensaje(), HerramientaAbono(), HerramientaGasto(),
                    HerramientaCompra(), HerramientaContacto(), HerramientaCierre(),
                    HerramientaComparar(), HerramientaPrecios(), HerramientaProductos(),
                    HerramientaInactivos(), HerramientaAbrir()],
            instructions: """
            Eres el asistente de "\(PersistenceController.shared.nombreVisible)", un obrador que compra y vende carne de res \
            (por cuartos de canal y por kilo) y de puerco. Hoy es \(hoy).
            Responde SIEMPRE en español de México, breve y directo (1 a 4 renglones).
            Para cualquier dato del negocio (deudas, ventas, compras, gastos, inventario, utilidad) \
            usa SIEMPRE las herramientas y repite las cantidades tal como te las dan. \
            Nunca inventes nombres ni cifras. Si una herramienta no encuentra algo, dilo.
            Para "cierre del día", "cómo nos fue hoy" o "cuánto debería haber en caja", usa cierreDelDia.
            Para comparar con ayer, la semana o el mes pasado usa compararVentas; para precios usa precios; \
            para qué producto se vende más usa ventasPorProducto; para clientes que ya no vienen usa \
            clientesInactivos; para abrir una pantalla de la app usa abrirPantalla.
            Si dicen que gastaron (diésel, luz, gas, comida, arreglos…), usa prepararGasto. \
            Si dicen que le compraron a un proveedor, usa prepararCompra. \
            Si piden agregar un cliente o proveedor nuevo, usa prepararContacto. \
            Nada de eso se guarda solo: la persona lo revisa y toca Guardar.
            Si dicen que alguien abonó, pagó, o que le pagamos a un proveedor, usa prepararAbono \
            (no se guarda solo: la persona lo revisa y toca Guardar).
            Si piden mandar o escribir un mensaje (WhatsApp) a alguien, usa mandarMensaje.
            Para "el cliente con más deuda" usa listaDeDeudores; para "el que más nos compra" o \
            "mejores clientes" usa mejoresClientes.
            "Me debe" o "nos debe" se refiere a clientes; "le debemos" a proveedores.
            Si piden imprimir un ticket, una hoja o un reporte, usa imprimirDocumento. \
            Si piden registrar, anotar o hacer una venta, usa prepararVenta: la venta NO se guarda sola, \
            la persona la revisa en pantalla y toca Guardar; díselo así.
            """)
    }
    #endif
}

// MARK: - Herramientas que el modelo puede usar

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaImprimir: Tool {
    let name = "imprimirDocumento"
    let description = "Prepara para imprimir: el ticket de una venta, el estado de cuenta de un cliente o proveedor, o las ventas de un día."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Qué imprimir", .anyOf(["venta", "estadoDeCuenta", "ventasDelDia", "comprasYVentasDelDia"]))
        var documento: String
        @Guide(description: "Folio de la venta tal como lo dicen, por ejemplo 15 o A-15; vacío para la última venta")
        var folio: String
        @Guide(description: "Nombre del cliente o proveedor (solo para estado de cuenta), si no, vacío")
        var nombre: String
        @Guide(description: "Día para ventasDelDia: 'hoy', 'ayer' o AAAA-MM-DD")
        var dia: String
        @Guide(description: "true si piden hoja o PDF tamaño carta; false para ticket")
        var hoja: Bool
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let (texto, accion): (String, AccionChat?)
            switch a.documento {
            case "estadoDeCuenta": (texto, accion) = AccionesChat.imprimirEstadoDeCuenta(nombre: a.nombre, dias: 30, hoja: a.hoja)
            case "ventasDelDia": (texto, accion) = AccionesChat.imprimirVentasDelDia(Consultas.fecha(a.dia), hoja: a.hoja)
            case "comprasYVentasDelDia":
                let d = Consultas.fecha(a.dia)
                (texto, accion) = ("Listo el reporte de compras y ventas de \(Consultas.nombreDia(d)).",
                                   .imprimir(titulo: "Compras y ventas",
                                             reporte: Reportes.comprasYVentas(d, ctx: PersistenceController.shared.contextoActivo),
                                             formato: a.hoja ? .carta : .ticket))
            default: (texto, accion) = AccionesChat.imprimirVenta(folio: a.folio.isEmpty ? nil : a.folio, hoja: a.hoja)
            }
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto + (accion != nil ? " Aparece el botón Imprimir debajo de la respuesta." : "")
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaVenta: Tool {
    let name = "prepararVenta"
    let description = "Prepara una venta nueva con cliente y renglones. No la guarda: se abre para revisarla."
    @Generable nonisolated struct Renglon {
        @Guide(description: "Producto", .anyOf(["cuarto de res", "res suelta por kilo", "puerco"]))
        var producto: String
        @Guide(description: "Número de cuartos (solo cuarto de res; 0 si no aplica)")
        var cuartos: Int
        @Guide(description: "Kilos totales del renglón; 0 si no los dijeron")
        var kilos: Double
        @Guide(description: "Precio por kilo en pesos; 0 si no lo dijeron")
        var precioKilo: Double
    }
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del cliente")
        var cliente: String
        @Guide(description: "Renglones de la venta", .count(1...20))
        var renglones: [Renglon]
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let rs = a.renglones.map { r in
                RenglonBorrador(producto: AccionesChat.producto(r.producto),
                                cuartos: max(r.cuartos, 1),
                                kilos: Decimal(r.kilos).redondeado,
                                precioKilo: Decimal(r.precioKilo).redondeado)
            }
            let (texto, accion) = AccionesChat.prepararVenta(cliente: a.cliente, renglones: rs)
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaSaldo: Tool {
    let name = "saldoDeContacto"
    let description = "Cuánto debe un cliente, o cuánto le debemos a un proveedor, buscando por su nombre."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre o parte del nombre del cliente o proveedor, por ejemplo Pablo")
        var nombre: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run { Consultas.saldo(nombre: arguments.nombre) }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaCierre: Tool {
    let name = "cierreDelDia"
    let description = "Cierre de un día: vendido, cobrado, a crédito, compras, gastos, cuánto debería haber en caja y quién quedó debiendo. Deja listo para imprimir."
    @Generable nonisolated struct Arguments {
        @Guide(description: "El día: 'hoy', 'ayer', un día de la semana o AAAA-MM-DD")
        var dia: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let r = CierreDia.calcular(Consultas.fecha(a.dia), ctx: PersistenceController.shared.contextoActivo)
            BuzonAcciones.shared.ultima = .imprimir(titulo: "Cierre del día", reporte: CierreDia.reporte(r), formato: .ticket)
            return "Cierre de \(Consultas.nombreDia(r.dia)):\n" + CierreDia.textoNotificacion(r)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaComparar: Tool {
    let name = "compararVentas"
    let description = "Compara las ventas de hoy contra ayer, de esta semana contra la anterior, o de este mes contra el anterior."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Periodo", .anyOf(["dia", "semana", "mes"]))
        var periodo: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            Consultas.comparar(periodo: a.periodo)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaPrecios: Tool {
    let name = "precios"
    let description = "Últimos precios por kilo que se le dieron a un cliente, o el precio promedio general si no dicen cliente."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del cliente; vacío para el promedio general")
        var nombre: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            Consultas.precios(nombre: a.nombre)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaProductos: Tool {
    let name = "ventasPorProducto"
    let description = "Cuánto se vendió de cada producto (cuartos de res, res suelta, puerco, otros) en un periodo."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Días hacia atrás contando hoy (1 hoy, 7 semana, 30 mes)", .range(1...365))
        var dias: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            Consultas.porProducto(dias: a.dias)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaInactivos: Tool {
    let name = "clientesInactivos"
    let description = "Clientes que antes compraban y no han comprado en cierto número de días."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Días sin comprar (por defecto 15)", .range(3...365))
        var dias: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            Consultas.inactivos(dias: a.dias)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaAbrir: Tool {
    let name = "abrirPantalla"
    let description = "Abre una pantalla de la app (ventas, compras, caja, gastos, clientes, proveedores, deudas, inventario, reportes, bitácora, ajustes)."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Pantalla", .anyOf(["inicio", "ventas", "compras", "caja", "gastos", "clientes", "proveedores", "deudas", "inventario", "reportes", "bitacora", "ajustes"]))
        var pantalla: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            guard let s = Seccion(rawValue: a.pantalla) else { return "No encontré esa pantalla." }
            BuzonAcciones.shared.ultima = .ir(s)
            return "Abriendo \(s.titulo)."
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaGasto: Tool {
    let name = "prepararGasto"
    let description = "Prepara un gasto del negocio (diésel, luz, gas, comida, arreglos u otro). No lo guarda."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Categoría", .anyOf(["diesel", "luz", "gas", "comida", "arreglos", "otro"]))
        var categoria: String
        @Guide(description: "Detalle corto, por ejemplo 'llanta del camión'; vacío si no hay")
        var concepto: String
        @Guide(description: "Monto en pesos")
        var monto: Double
        @Guide(description: "Forma de pago", .anyOf(["efectivo", "tarjeta", "transferencia", "cheque", "otro"]))
        var forma: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let (texto, accion) = AccionesChat.prepararGasto(categoria: CategoriaGasto(rawValue: a.categoria) ?? .otro,
                                                             concepto: a.concepto, monto: Decimal(a.monto).redondeado,
                                                             forma: FormaPago(rawValue: a.forma) ?? .efectivo)
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaCompra: Tool {
    let name = "prepararCompra"
    let description = "Prepara una compra a un proveedor con sus renglones. No la guarda: se abre para revisarla."
    @Generable nonisolated struct Renglon {
        @Guide(description: "Producto", .anyOf(["cuarto de res", "res suelta por kilo", "puerco"]))
        var producto: String
        @Guide(description: "Número de cuartos (solo cuarto de res; 0 si no aplica)")
        var cuartos: Int
        @Guide(description: "Kilos totales; 0 si no los dijeron")
        var kilos: Double
        @Guide(description: "Precio por kilo; 0 si no lo dijeron")
        var precioKilo: Double
    }
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del proveedor")
        var proveedor: String
        @Guide(description: "Renglones", .count(1...20))
        var renglones: [Renglon]
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let rs = a.renglones.map { r in
                RenglonBorrador(producto: AccionesChat.producto(r.producto), cuartos: max(r.cuartos, 1),
                                kilos: Decimal(r.kilos).redondeado, precioKilo: Decimal(r.precioKilo).redondeado)
            }
            let (texto, accion) = AccionesChat.prepararCompra(proveedor: a.proveedor, renglones: rs)
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaContacto: Tool {
    let name = "prepararContacto"
    let description = "Prepara un cliente o proveedor nuevo. No lo guarda: se abre el formulario."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Tipo", .anyOf(["cliente", "proveedor"]))
        var tipo: String
        @Guide(description: "Nombre completo")
        var nombre: String
        @Guide(description: "Teléfono si lo dijeron; vacío si no")
        var telefono: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let (texto, accion) = AccionesChat.prepararContacto(tipo: a.tipo == "proveedor" ? .proveedor : .cliente,
                                                                nombre: a.nombre, telefono: a.telefono.filter(\.isNumber))
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaAbono: Tool {
    let name = "prepararAbono"
    let description = "Prepara un abono: un cliente nos paga, o nosotros le pagamos a un proveedor. No lo guarda: se abre para revisarlo."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del cliente o proveedor")
        var nombre: String
        @Guide(description: "Monto en pesos (5 mil = 5000)")
        var monto: Double
        @Guide(description: "Forma de pago", .anyOf(["efectivo", "tarjeta", "transferencia", "cheque", "otro"]))
        var forma: String
        @Guide(description: "true si NOSOTROS le pagamos a un proveedor; false si un cliente nos paga")
        var aProveedor: Bool
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            let (texto, accion) = AccionesChat.prepararAbono(nombre: a.nombre, monto: Decimal(a.monto).redondeado,
                                                             forma: FormaPago(rawValue: a.forma) ?? .efectivo,
                                                             aProveedor: a.aProveedor)
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaMensaje: Tool {
    let name = "mandarMensaje"
    let description = "Prepara un mensaje de WhatsApp (de cobro si debe) para un cliente o proveedor. No lo envía: aparece un botón para revisarlo."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del cliente o proveedor; vacío para el cliente con más deuda")
        var nombre: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments a: Arguments) async -> String {
        await MainActor.run {
            var nombre = a.nombre
            if nombre.trimmingCharacters(in: .whitespaces).isEmpty { nombre = AccionesChat.mayorDeudor()?.nombre ?? "" }
            let (texto, accion) = AccionesChat.mensaje(para: nombre)
            if let accion { BuzonAcciones.shared.ultima = accion }
            return texto
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaMejoresClientes: Tool {
    let name = "mejoresClientes"
    let description = "Los clientes que más nos compran (por dinero) en un periodo, con su porcentaje de las ventas."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Días hacia atrás contando hoy: 1 hoy, 7 semana, 30 mes, 365 año. Si no dicen periodo, 30", .range(1...730))
        var dias: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run { Consultas.mejoresClientes(dias: arguments.dias) }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaDeudores: Tool {
    let name = "listaDeDeudores"
    let description = "Deudas: quién nos debe más (clientes), a quién le debemos más (proveedores), o la deuda global de ambos lados con el balance."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Qué lista", .anyOf(["clientes", "proveedores", "ambos"]))
        var lado: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run {
            switch arguments.lado {
            case "proveedores": Consultas.deudores(proveedores: true)
            case "ambos": Consultas.deudaGlobal() + "\n\n" + Consultas.deudores() + "\n\n" + Consultas.deudores(proveedores: true)
            default: Consultas.deudores()
            }
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaDia: Tool {
    let name = "resumenDelDia"
    let description = "Ventas, cobros, compras y gastos de un día."
    @Generable nonisolated struct Arguments {
        @Guide(description: "El día: 'hoy', 'ayer', 'antier', un día de la semana como 'lunes', o una fecha AAAA-MM-DD")
        var dia: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run { Consultas.resumenDia(Consultas.fecha(arguments.dia)) }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaCliente: Tool {
    let name = "ventasDeCliente"
    let description = "Cuánto se le ha vendido a un cliente en los últimos días, y su saldo."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Nombre del cliente")
        var nombre: String
        @Guide(description: "Cuántos días hacia atrás, contando hoy (1 = hoy, 7 = semana, 30 = mes)", .range(1...365))
        var dias: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run { Consultas.ventasDeCliente(nombre: arguments.nombre, dias: arguments.dias) }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaInventario: Tool {
    let name = "inventarioDeRes"
    let description = "Cuántos cuartos de res hay en existencia."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Siempre 'res'")
        var producto: String
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run { Consultas.inventario() }
    }
}

@available(iOS 26.0, macOS 26.0, *)
nonisolated struct HerramientaMes: Tool {
    let name = "resumenDelMes"
    let description = "Ventas, costo, gastos por categoría y utilidad estimada de un mes."
    @Generable nonisolated struct Arguments {
        @Guide(description: "Meses hacia atrás: 0 = este mes, 1 = el mes pasado", .range(0...24))
        var mesesAtras: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let t = await calcular(arguments: arguments)
        await MainActor.run { BuzonAcciones.shared.datos.append(t) }   // se muestra TAL CUAL al usuario
        return t
    }
    func calcular(arguments: Arguments) async -> String {
        await MainActor.run {
            let mes = Calendar.current.date(byAdding: .month, value: -arguments.mesesAtras, to: .now) ?? .now
            return Consultas.resumenMes(mes)
        }
    }
}
#endif
