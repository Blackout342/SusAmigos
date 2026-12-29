//
//  NegocioIntents.swift
//  Atajos de Siri. Las cifras salen de Core Data, no de un modelo de lenguaje.
//

import AppIntents
import CoreData
import SwiftUI

// MARK: - Saldo

struct SaldoClienteIntent: AppIntent {
    static var title: LocalizedStringResource = "Saldo de un cliente"
    static var description = IntentDescription("Dice cuánto te debe un cliente o cuánto le debes a un proveedor.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var shortcutTileColor: ShortcutTileColor = .orange

    @Parameter(title: "Cliente")
    var cliente: ContactoEntity

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let puerta = await PuertaIntent.contexto()
        guard case .listo(let ctx) = puerta else {
            let aviso = mensajePuerta(puerta)
            return .result(dialog: IntentDialog(stringLiteral: aviso)) {
                MontoSnippet(titulo: "Saldo", valor: "—", detalle: aviso)
            }
        }
        let (texto, saldo) = await MainActor.run { saldoDe(cliente.id, ctx: ctx) }
        return .result(dialog: IntentDialog(stringLiteral: texto)) {
            MontoSnippet(titulo: cliente.nombre, valor: saldo.dinero, detalle: cliente.tipo)
        }
    }

    @MainActor
    private func saldoDe(_ id: UUID, ctx: NSManagedObjectContext) -> (String, Decimal) {
        let solicitud = Contacto.fetchRequest()
        solicitud.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        solicitud.fetchLimit = 1
        guard let c = (try? ctx.fetch(solicitud))?.first else { return ("No encontré ese contacto.", 0) }
        // La frase dice quién le debe a quién: cliente, proveedor o ambos.
        return (Consultas.saldoDe(c), abs(c.saldo))
    }
}

// MARK: - Ventas de hoy

struct VentasHoyIntent: AppIntent {
    static var title: LocalizedStringResource = "Ventas de hoy"
    static var description = IntentDescription("Kilos y total vendido hoy.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var shortcutTileColor: ShortcutTileColor = .lime

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let puerta = await PuertaIntent.contexto()
        guard case .listo(let ctx) = puerta else {
            let aviso = mensajePuerta(puerta)
            return .result(dialog: IntentDialog(stringLiteral: aviso)) {
                MontoSnippet(titulo: "Hoy", valor: "—", detalle: aviso)
            }
        }
        let (kilos, total, notas) = await MainActor.run { ventasDeHoy(ctx) }
        let texto = notas == 0 ? "Hoy no hay ventas." : "Hoy van \(kilos.kg) y \(total.dinero)."
        return .result(dialog: IntentDialog(stringLiteral: texto)) {
            MontoSnippet(titulo: "Ventas de hoy", valor: total.dinero, detalle: kilos.kg)
        }
    }

    @MainActor
    private func ventasDeHoy(_ ctx: NSManagedObjectContext) -> (Decimal, Decimal, Int) {
        let solicitud = Venta.fetchRequest()
        solicitud.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            Rango.dia(.now),
            NSPredicate(format: "estado != %@", Estado.cancelada)
        ])
        let ventas = (try? ctx.fetch(solicitud)) ?? []
        var kilos: Decimal = 0
        var total: Decimal = 0
        for v in ventas {
            total += v.total.valor
            kilos += v.lineasArray.kilosTotal
        }
        return (kilos, total, ventas.count)
    }
}

// MARK: - Deudas a proveedores

struct DeudasProveedoresIntent: AppIntent {
    static var title: LocalizedStringResource = "Deudas a proveedores"
    static var description = IntentDescription("A quién le debes y cuánto.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var shortcutTileColor: ShortcutTileColor = .red

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let puerta = await PuertaIntent.contexto()
        guard case .listo(let ctx) = puerta else {
            return .result(dialog: IntentDialog(stringLiteral: mensajePuerta(puerta)))
        }
        let texto = await MainActor.run { listaProveedores(ctx) }
        return .result(dialog: IntentDialog(stringLiteral: texto))
    }

    @MainActor
    private func listaProveedores(_ ctx: NSManagedObjectContext) -> String {
        let solicitud = Contacto.fetchRequest()
        solicitud.predicate = Contacto.predicado(.proveedor)
        let todos = (try? ctx.fetch(solicitud)) ?? []
        let deudas = todos
            .map { ($0.nombre ?? "Sin nombre", $0.saldoComo(.proveedor)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        guard !deudas.isEmpty else { return "No le debes a ningún proveedor." }
        let top = deudas.prefix(4).map { "\($0.0) \($0.1.dinero)" }
        var texto = "Le debes a " + top.joined(separator: ", ")
        if deudas.count > 4 { texto += " y \(deudas.count - 4) más" }
        return texto + "."
    }
}

// MARK: - Registrar gasto

struct RegistrarGastoIntent: AppIntent {
    static var title: LocalizedStringResource = "Registrar un gasto"
    static var description = IntentDescription("Guarda un gasto después de confirmarlo.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var shortcutTileColor: ShortcutTileColor = .purple

    /// Siri entrega el monto como moneda; el valor que se guarda es Decimal.
    @Parameter(title: "Monto")
    var monto: IntentCurrencyAmount

    @Parameter(title: "Concepto")
    var concepto: String

    @Parameter(title: "Forma de pago", default: .efectivo)
    var forma: FormaPago

    private var cantidad: Decimal { monto.amount }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let puerta = await PuertaIntent.contexto()
        guard case .listo(let ctx) = puerta else {
            return .result(dialog: IntentDialog(stringLiteral: mensajePuerta(puerta)))
        }
        let limpio = concepto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cantidad > 0, !limpio.isEmpty else {
            return .result(dialog: "El gasto necesita un monto y un concepto.")
        }
        // No se guarda nada hasta que la persona confirme en el teléfono.
        try await requestConfirmation(dialog: "¿Guardar \(cantidad.dinero) de \(limpio)?")
        let forma = forma
        let ok = await MainActor.run { guardar(cantidad, limpio, forma, ctx) }
        return .result(dialog: IntentDialog(stringLiteral: ok ? "Gasto guardado: \(cantidad.dinero)." : "No se pudo guardar el gasto."))
    }

    @MainActor
    private func guardar(_ monto: Decimal, _ concepto: String, _ forma: FormaPago, _ ctx: NSManagedObjectContext) -> Bool {
        let g = Gasto(context: ctx)
        PersistenceController.shared.asignar(g)
        g.id = UUID()
        g.estado = Estado.activa
        g.creadoPor = "Siri"
        g.creadoEn = .now
        g.marcarCreadoAqui()
        g.categoria = CategoriaGasto.otro.rawValue
        g.concepto = concepto
        g.monto = NSDecimalNumber(decimal: monto)
        g.formaPago = forma.rawValue
        g.fecha = .now
        Registro.anotar(ctx, accion: "creó", entidad: "Gasto", referencia: g.id,
                        detalle: "Siri · \(concepto): \(monto.dinero)", autor: "Siri")
        do {
            try Guardado.guardar(ctx)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Abrir la app

struct NuevaVentaIntent: AppIntent {
    static var title: LocalizedStringResource = "Nueva venta"
    static var description = IntentDescription("Abre el formulario de una venta.")
    static var openAppWhenRun = true
    static var shortcutTileColor: ShortcutTileColor = .blue

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if await puertaCerrada() {
            return .result(dialog: IntentDialog(stringLiteral: PuertaIntent.configurar))
        }
        await MainActor.run {
            Navegacion.shared.seccion = .ventas
            Navegacion.shared.abrirNuevaVenta = true
        }
        return .result(dialog: "Abriendo una venta nueva.")
    }
}

struct AbrirSeccionIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir una sección"
    static var description = IntentDescription("Abre Inicio, Ventas, Compras u otra pantalla.")
    static var openAppWhenRun = true
    static var shortcutTileColor: ShortcutTileColor = .teal

    @Parameter(title: "Sección")
    var seccion: Seccion

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if await puertaCerrada() {
            return .result(dialog: IntentDialog(stringLiteral: PuertaIntent.configurar))
        }
        let destino = seccion
        await MainActor.run { Navegacion.shared.seccion = destino }
        return .result(dialog: IntentDialog(stringLiteral: "Abriendo \(destino.titulo)."))
    }
}

extension Seccion: AppEnum {
    nonisolated static var typeDisplayRepresentation: TypeDisplayRepresentation { "Sección" }
    nonisolated static var caseDisplayRepresentations: [Seccion: DisplayRepresentation] {
        [
            .inicio: "Inicio",
            .preguntar: "Preguntar",
            .ventas: "Ventas",
            .compras: "Compras",
            .caja: "Caja",
            .gastos: "Gastos",
            .clientes: "Clientes",
            .proveedores: "Proveedores",
            .deudas: "Deudas",
            .inventario: "Inventario",
            .reportes: "Reportes",
            .bitacora: "Bitácora",
            .ajustes: "Ajustes"
        ]
    }
}

extension FormaPago: AppEnum {
    nonisolated static var typeDisplayRepresentation: TypeDisplayRepresentation { "Forma de pago" }
    nonisolated static var caseDisplayRepresentations: [FormaPago: DisplayRepresentation] {
        [
            .efectivo: "Efectivo",
            .tarjeta: "Tarjeta",
            .transferencia: "Transferencia",
            .cheque: "Cheque",
            .otro: "Otro"
        ]
    }
}

/// Tarjeta corta que Siri muestra junto al diálogo.
struct MontoSnippet: View {
    let titulo: String
    let valor: String
    let detalle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.subheadline).foregroundStyle(.secondary)
            Text(valor).font(.title.bold())
            if !detalle.isEmpty {
                Text(detalle).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

@MainActor
private func puertaCerrada() async -> Bool {
    let p = PersistenceController.shared
    return p.enDemo || PersistenceController.decision == .pendiente
}

nonisolated private func mensajePuerta(_ resultado: PuertaIntent.Resultado) -> String {
    switch resultado {
    case .configurar: PuertaIntent.configurar
    case .espera: PuertaIntent.espera
    case .apagado: PuertaIntent.apagado
    case .listo: PuertaIntent.configurar
    }
}
