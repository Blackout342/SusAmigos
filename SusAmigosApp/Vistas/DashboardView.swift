//
//  DashboardView.swift
//  Pantalla de inicio: resumen del negocio de un vistazo.
//

import SwiftUI
import CoreData
import Charts

struct DashboardView: View {
    @FetchRequest(sortDescriptors: [SortDescriptor(\Venta.fecha, order: .reverse)],
                  predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
                      NSPredicate(format: "estado != 'cancelada'"), Rango.meses(.now, anteriores: 1)]),
                  animation: .default)
    private var ventas: FetchedResults<Venta>

    @FetchRequest(sortDescriptors: [SortDescriptor(\Contacto.nombre)],
                  predicate: Contacto.predicado(.cliente))
    private var clientes: FetchedResults<Contacto>

    @FetchRequest(sortDescriptors: [SortDescriptor(\Contacto.nombre)],
                  predicate: Contacto.predicado(.proveedor))
    private var proveedores: FetchedResults<Contacto>

    @FetchRequest(sortDescriptors: [], predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
        NSPredicate(format: "estado != 'cancelada'"), Rango.dia(.now)]))
    private var abonos: FetchedResults<Abono>
    @FetchRequest(sortDescriptors: [], predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
        NSPredicate(format: "estado != 'cancelada'"), Rango.meses(.now)]))
    private var gastos: FetchedResults<Gasto>
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }

    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "activo == YES"))
    private var usuarios: FetchedResults<Usuario>
    @AppStorage("usuarioActualID") private var usuarioID = ""

    @AppStorage(Pref.graficaInicio) private var mostrarGrafica = true
    @State private var nuevaVenta = false
    @State private var nuevoCobro = false
    @State private var nuevoGasto = false
    @State private var nuevaCompra = false
    private let cal = Calendar.current

    // MARK: - Cálculos

    private var hoy: [Venta] { ventas.filter { cal.isDateInToday($0.fecha ?? .distantPast) } }
    private var ayer: [Venta] { ventas.filter { cal.isDateInYesterday($0.fecha ?? .distantPast) } }
    private var mes: [Venta] {
        ventas.filter { cal.isDate($0.fecha ?? .distantPast, equalTo: .now, toGranularity: .month) }
    }

    private func total(_ v: [Venta]) -> Decimal {
        var t: Decimal = 0
        for x in v { t += x.total.valor }
        return t
    }
    private func lineas(_ v: [Venta]) -> [Linea] {
        var ls: [Linea] = []
        for x in v { ls += x.lineasArray }
        return ls
    }
    private func kilos(_ v: [Venta]) -> Decimal { lineas(v).kilosTotal }
    private func cuartos(_ v: [Venta]) -> Int { lineas(v).cuartosRes }

    private func positivos(_ cs: FetchedResults<Contacto>) -> Decimal {
        var t: Decimal = 0
        for c in cs where c.saldo > 0 { t += c.saldo }
        return t
    }
    private var porCobrar: Decimal { positivos(clientes) }
    private var cobradoHoy: Decimal {
        var t: Decimal = 0
        for a in abonos where a.direccion == "cobro" && cal.isDateInToday(a.fecha ?? .distantPast) { t += a.monto.valor }
        return t
    }
    private var gastosMes: Decimal {
        var t: Decimal = 0
        for g in gastos where cal.isDate(g.fecha ?? .distantPast, equalTo: .now, toGranularity: .month) { t += g.monto.valor }
        return t
    }
    private var porPagar: Decimal { positivos(proveedores) }
    private var deudores: [Contacto] {
        clientes.filter { $0.saldo > 0 }.sorted { $0.saldo > $1.saldo }.prefix(6).map { $0 }
    }

    private var ultimos14: [VentaDia] {
        var res: [VentaDia] = []
        for i in (0..<14).reversed() {
            let fecha = cal.date(byAdding: .day, value: -i, to: .now) ?? .now
            let dia = cal.startOfDay(for: fecha)
            var t: Decimal = 0
            for v in ventas where cal.isDate(v.fecha ?? .distantPast, inSameDayAs: dia) { t += v.total.valor }
            res.append(VentaDia(dia: dia, total: NSDecimalNumber(decimal: t).doubleValue))
        }
        return res
    }

    private var porProducto: [(Producto, Decimal)] {
        let ls = lineas(mes)
        var res: [(Producto, Decimal)] = []
        for p in Producto.allCases {
            var t: Decimal = 0
            for l in ls where l.productoTipo == p { t += l.importe.valor }
            res.append((p, t))
        }
        return res
    }

    // MARK: - Vista

    /// 2 o 3 columnas en iPad/Mac; 2 en el teléfono.
    @Environment(\.horizontalSizeClass) private var clase
    @State private var ancho: CGFloat = 1000
    private var columnas: [GridItem] {
        let n = clase == .regular ? (ancho >= 1000 ? 3 : 2) : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: n)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    saludo
                    EstadoConexion()
                    PrimerosPasos()
                    PanelAvisos()
                    accionesRapidas
                    tarjetas
                    if mostrarGrafica {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 10) {
                            graficaVentas.frame(minWidth: 420)
                            mezclaProductos.frame(width: 260)
                        }
                        VStack(spacing: 10) { graficaVentas; mezclaProductos }
                    }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 10) {
                            ultimasVentas.frame(minWidth: 380)
                            topDeudores.frame(minWidth: 280)
                        }
                        VStack(spacing: 10) { ultimasVentas; topDeudores }
                    }
                }
                .padding(12)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ancho = $0 }
            }
            .fondoApp()
            .navigationTitle("Inicio")
            .tituloCompacto()
            .botonAyuda("inicio")
            #if os(macOS)
            .toolbar {
                Button { nuevaVenta = true } label: { Label("Nueva venta", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
            }
            #endif
            .sheet(isPresented: $nuevaVenta) { VentaFormView(venta: nil) }
            .alCambiarDia { _ in
                let activa = NSPredicate(format: "estado != 'cancelada'")
                func con(_ p: NSPredicate) -> NSPredicate { NSCompoundPredicate(andPredicateWithSubpredicates: [activa, p]) }
                ventas.nsPredicate = con(Rango.meses(.now, anteriores: 1))
                abonos.nsPredicate = con(Rango.dia(.now))
                gastos.nsPredicate = con(Rango.meses(.now))
            }
            .sheet(isPresented: $nuevoCobro) { AbonoFormView(tipo: .cliente) }
            .sheet(isPresented: $nuevaCompra) { CompraFormView(compra: nil) }
            .sheet(isPresented: $nuevoGasto) { GastoFormView(gasto: nil) }
        }
    }

    private func ancho(_ v: Decimal, de maximo: Decimal, en w: CGFloat) -> CGFloat {
        guard maximo > 0 else { return 0 }
        return w * CGFloat(NSDecimalNumber(decimal: v / maximo).doubleValue)
    }

    @ViewBuilder
    private var saludo: some View {
        if let yo = usuarios.first(where: { $0.id?.uuidString == usuarioID }) {
            HStack(spacing: 12) {
                AvatarUsuario(usuario: yo, tam: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Hola, \((yo.nombre ?? "").components(separatedBy: " ").first ?? "")").font(.title2.bold())
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).primeraMayuscula)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private var accionesRapidas: some View {
        HStack(spacing: 8) {
            Accion(titulo: "Nueva venta", icono: "cart.badge.plus") { nuevaVenta = true }
            Accion(titulo: "Cobrar", icono: "banknote") { nuevoCobro = true }
            Accion(titulo: "Compra", icono: "shippingbox") { nuevaCompra = true }
            Accion(titulo: "Gasto", icono: "fuelpump") { nuevoGasto = true }
        }
    }

    private var tarjetas: some View {
        let u = Calculos.utilidad(mes: .now, ctx: ctx)
        let existencia = Calculos.existenciaCuartos(ctx: ctx)
        return LazyVGrid(columns: columnas, spacing: 10) {
            Tarjeta(titulo: "Ventas hoy", valor: total(hoy).dinero,
                    detalle: comparacion, icono: "cart.fill", color: .blue)
                .llevaA(.ventas)
            Tarjeta(titulo: "Notas hoy", valor: "\(hoy.count)",
                    detalle: "\(cuartosTexto(cuartos(hoy))) · \(kilos(hoy).kg)", icono: "doc.text.fill", color: .indigo)
                .llevaA(.ventas)
            Tarjeta(titulo: "Cobrado hoy", valor: cobradoHoy.dinero,
                    detalle: "abonos de clientes", icono: "banknote.fill", color: .green)
                .llevaA(.caja)
            Tarjeta(titulo: "En existencia", valor: Canales.texto(existencia),
                    detalle: cuartosTexto(existencia), icono: "square.split.2x2.fill",
                    color: existencia < 0 ? .red : .teal)
                .llevaA(.inventario)
            Tarjeta(titulo: "Ventas del mes", valor: total(mes).dinero,
                    detalle: "\(mes.count) notas · \(kilos(mes).kg)", icono: "calendar", color: .cyan)
                .llevaA(.reportes)
            Tarjeta(titulo: "Utilidad del mes", valor: u.utilidad.dinero,
                    detalle: "Gastos \(gastosMes.dinero)", icono: "chart.line.uptrend.xyaxis",
                    color: u.utilidad >= 0 ? .green : .red)
                .llevaA(.reportes)
            Tarjeta(titulo: "Por cobrar", valor: porCobrar.dinero,
                    detalle: "\(clientes.filter { $0.saldo > 0 }.count) clientes deben",
                    icono: "arrow.down.circle.fill", color: .red)
                .llevaA(.clientes)
            Tarjeta(titulo: "Por pagar", valor: porPagar.dinero,
                    detalle: "a proveedores", icono: "arrow.up.circle.fill", color: .orange)
                .llevaA(.proveedores)
        }
    }

    private var comparacion: String {
        let a = total(ayer)
        guard a > 0 else { return "Ayer: sin ventas" }
        let cambio: Decimal = (total(hoy) - a) / a * 100
        let pct = NSDecimalNumber(decimal: cambio).doubleValue
        return String(format: "%@%.0f%% vs ayer", pct >= 0 ? "+" : "", pct)
    }

    private var graficaVentas: some View {
        Panel(titulo: "Ventas últimos 14 días") {
            Chart(ultimos14) { d in
                BarMark(x: .value("Día", d.dia, unit: .day), y: .value("Total", d.total))
                    .foregroundStyle(cal.isDateInToday(d.dia) ? Color.accentColor : Color.accentColor.opacity(0.45))
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: Plataforma.esTelefono ? 4 : 2)) {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .chartYAxis {
                AxisMarks { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName))) } }
                }
            }
            .frame(height: 170)
        }
    }

    private var mezclaProductos: some View {
        Panel(titulo: "Mes por producto") {
            VStack(spacing: 8) {
                let max = porProducto.map(\.1).max() ?? 1
                ForEach(porProducto, id: \.0) { p, v in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(p.titulo).font(.caption)
                            Spacer()
                            Text(v.dinero).font(.caption.bold()).monospacedDigit()
                        }
                        GeometryReader { g in
                            Capsule().fill(.quaternary)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(p.color)
                                        .frame(width: ancho(v, de: max, en: g.size.width))
                                }
                        }
                        .frame(height: 6)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var ultimasVentas: some View {
        Panel(titulo: "Últimas ventas") {
            if ventas.isEmpty {
                Text("Sin ventas todavía").font(.callout).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(ventas.prefix(8)) { v in
                    HStack(spacing: 8) {
                        Text("#\(v.folioTexto)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .leading)
                        Text(v.cliente?.nombre ?? "—").lineLimit(1)
                        Spacer()
                        Text((v.fecha ?? .now).formatted(date: .omitted, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(v.total.valor.dinero).monospacedDigit().frame(minWidth: 90, alignment: .trailing)
                    }
                    .font(.callout)
                    .padding(.vertical, 5)
                    Divider()
                }
            }
        }
    }

    private var topDeudores: some View {
        Panel(titulo: "Quién debe más") {
            if deudores.isEmpty {
                Text("Nadie debe 🎉").font(.callout).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(deudores) { c in
                    HStack(spacing: 8) {
                        Avatar(foto: c.foto, nombre: c.nombre ?? "", tam: 24)
                        Text(c.nombre ?? "").lineLimit(1)
                        Spacer()
                        Text(c.saldo.dinero).monospacedDigit().foregroundStyle(.red)
                    }
                    .font(.callout)
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
    }
}

struct VentaDia: Identifiable {
    let dia: Date
    let total: Double
    var id: Date { dia }
}

extension Producto {
    var color: Color {
        switch self {
        case .cuartoRes: .red
        case .kilosRes: .orange
        case .puerco: .pink
        case .otro: .purple
        }
    }
}

// MARK: - Componentes

struct Tarjeta: View {
    let titulo: String
    let valor: String
    let detalle: String
    let icono: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icono).foregroundStyle(color)
                Text(titulo).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            Text(valor).font(.system(.title2, design: .rounded).bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(detalle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12).padding(.leading, 16).padding(.trailing, 12)
        // Mismo estilo que el resumen del día: tarjeta blanca con franja de color a la izquierda.
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.tarjeta))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16).fill(color).frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct Panel<Contenido: View>: View {
    let titulo: String
    @ViewBuilder let contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.subheadline.weight(.semibold))
            contenido
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.12)))
    }
}
