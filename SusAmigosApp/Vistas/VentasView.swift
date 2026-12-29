//
//  VentasView.swift
//  Lista de ventas, detalle, nueva/editar y cancelar.
//

import SwiftUI
import CoreData

struct VentasView: View {
    @FetchRequest(sortDescriptors: [SortDescriptor(\Venta.fecha, order: .reverse)],
                  predicate: Rango.dia(.now), animation: .default)
    private var ventas: FetchedResults<Venta>
    @Environment(\.horizontalSizeClass) private var clase
    @Bindable private var nav = Navegacion.shared
    @State private var mostrarNueva = false
    @State private var elegida: Venta.ID?
    @State private var abierta: Venta?
    @State private var dia = Date()
    @State private var busqueda = ""
    @State private var buscarAbierto = false

    /// Con búsqueda se buscan TODAS las ventas (por folio o cliente); sin búsqueda, solo las del día.
    private var visibles: [Venta] { Array(ventas) }

    private func actualizarFiltro() {
        let texto = busqueda.trimmingCharacters(in: .whitespaces)
        if texto.isEmpty {
            ventas.nsPredicate = Rango.dia(dia)
        } else if texto.contains(where: \.isNumber), !Folios.candidatos(texto).isEmpty {
            // "15" encuentra 15, A-15, B-15…; "A-15" solo esa.
            let c = Folios.candidatos(texto).map { NSNumber(value: $0) }
            ventas.nsPredicate = NSPredicate(format: "folio IN %@ OR cliente.nombre CONTAINS[cd] %@", c, texto)
        } else {
            ventas.nsPredicate = NSPredicate(format: "cliente.nombre CONTAINS[cd] %@ OR cliente.negocio CONTAINS[cd] %@", texto, texto)
        }
    }
    private var activas: [Venta] { visibles.filter { $0.estado != Estado.cancelada } }
    private var totalDia: Decimal {
        var t: Decimal = 0
        for v in activas { t += v.total.valor }
        return t
    }
    private var lineas: [Linea] {
        var ls: [Linea] = []
        for v in activas { ls += v.lineasArray }
        return ls
    }
    private var canceladas: Int { visibles.count - activas.count }

    var body: some View {
        NavigationStack {
            Group {
                if clase == .regular { tablaAncha } else { listaCompacta }
            }
            .searchable(text: $busqueda, isPresented: $buscarAbierto, prompt: "Folio o cliente")
            .fondoApp()
            .navigationTitle("Ventas")
            .tituloCompacto()
            .botonAyuda("ventas")
            .navigationDestination(for: Venta.self) { VentaDetalleView(venta: $0) }
            .navigationDestination(item: $abierta) { VentaDetalleView(venta: $0) }
            .toolbar {
                ToolbarItem(placement: .selectorFecha) {
                    SelectorDia(dia: $dia).disabled(!busqueda.isEmpty)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { mostrarNueva = true } label: { Label("Nueva venta", systemImage: "plus") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $mostrarNueva) { VentaFormView(venta: nil) }
            .siguiendoHoy($dia)
            .onChange(of: dia) { _, _ in actualizarFiltro() }
            .onChange(of: busqueda) { _, _ in actualizarFiltro() }
            .onChange(of: nav.abrirNuevaVenta) { _, abrir in
                guard abrir else { return }
                mostrarNueva = true
                nav.abrirNuevaVenta = false
            }
            .onChange(of: nav.buscarPendiente) { _, pedir in
                guard pedir, nav.seccion == .ventas else { return }
                buscarAbierto = true
                nav.buscarPendiente = false
            }
            .onAppear {
                if nav.abrirNuevaVenta { mostrarNueva = true; nav.abrirNuevaVenta = false }
                if nav.buscarPendiente && nav.seccion == .ventas { buscarAbierto = true; nav.buscarPendiente = false }
            }
        }
    }

    /// En iPad/Mac el listado es una tabla con las columnas del día.
    private var tablaAncha: some View {
        VStack(spacing: 0) {
            ResumenDia(titulo: busqueda.isEmpty ? "Vendido en el día" : "Total encontrado",
                       total: totalDia.dinero, icono: "cart.fill", color: .blue,
                       datos: datosResumen)
                .padding(12)
            Table(visibles, selection: $elegida) {
                TableColumn("Folio") { v in
                    NavigationLink(value: v) { Text(v.folioTexto) }
                }
                .width(min: 60, ideal: 80, max: 110)
                TableColumn("Fecha") { Text(($0.fecha ?? .distantPast).formatted(date: .abbreviated, time: .shortened)) }
                TableColumn("Cliente") { Text($0.cliente?.nombre ?? "—") }
                TableColumn("Kilos") { Text($0.lineasArray.kilosTotal.kg) }
                TableColumn("Total") { Text($0.total.valor.dinero).monospacedDigit() }
                TableColumn("Pagó") { Text($0.estado == Estado.cancelada ? "—" : PagosNota.suma(PagosNota.activos($0)).dinero).monospacedDigit() }
                TableColumn("Estado") { v in
                    if v.estado == Estado.cancelada { EstadoEtiqueta(estado: v.estado) }
                    else { MarcaCobro(cobro: CobroNota.de(pagado: PagosNota.suma(PagosNota.activos(v)), total: v.total.valor)) }
                }
            }
            // Doble clic en cualquier parte del renglón abre la nota.
            .contextMenu(forSelectionType: Venta.ID.self) { ids in
                if let v = visibles.first(where: { ids.contains($0.id) }) {
                    Button("Ver nota \(v.folioTexto)") { abierta = v }
                }
            } primaryAction: { ids in
                abierta = visibles.first { ids.contains($0.id) }
            }
        }
    }

    private var listaCompacta: some View {
        List {
            ResumenDia(titulo: busqueda.isEmpty ? "Vendido en el día" : "Total encontrado",
                       total: totalDia.dinero, icono: "cart.fill", color: .blue,
                       datos: datosResumen)
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            EstadoConexion(compacto: true)
                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            if visibles.isEmpty {
                if busqueda.isEmpty {
                    FilaVacia(titulo: "Sin ventas este día", icono: "cart", detalle: "Registra una con el botón +")
                } else {
                    FilaVacia(titulo: "Nada con \"\(busqueda)\"", icono: "magnifyingglass")
                }
            }
            ForEach(visibles) { v in
                NavigationLink(value: v) { VentaFila(venta: v, conFecha: !busqueda.isEmpty) }
                    .filaTarjeta()
            }
        }
        .listStyle(.plain)
    }

    private var datosResumen: [DatoResumen] {
        [
            DatoResumen(titulo: activas.count == 1 ? "nota" : "notas", valor: "\(activas.count)",
                        detalle: canceladas > 0 ? "\(canceladas) canceladas" : nil),
            DatoResumen(titulo: "cuartos", valor: "\(lineas.cuartosRes)",
                        detalle: lineas.cuartosRes > 0 ? Canales.texto(lineas.cuartosRes) : nil),
            DatoResumen(titulo: "kilos", valor: lineas.kilosTotal.kg),
        ]
    }
}

struct VentaFila: View {
    @ObservedObject var venta: Venta
    var conFecha = false
    var body: some View {
        NotaFila(contacto: venta.cliente, vacio: "Sin cliente", folio: venta.folio, fecha: venta.fecha,
                 lineas: venta.lineasArray, total: venta.total.valor, estado: venta.estado, conFecha: conFecha)
    }
}

/// Renglón de una nota (venta o compra) en forma de tarjeta:
///   [foto]  Nombre                 $52,000.00
///           #1 · 9:04 p.m.     5 cuartos · 400 kg
struct NotaFila: View {
    let contacto: Contacto?
    let vacio: String
    let folio: Int64
    let fecha: Date?
    let lineas: [Linea]
    let total: Decimal
    let estado: String?
    var conFecha = false
    private var cancelada: Bool { estado == Estado.cancelada }
    private var cuando: String {
        let f = fecha ?? Date()
        return conFecha ? f.formatted(.dateTime.day().month(.abbreviated).hour().minute())
                        : f.formatted(date: .omitted, time: .shortened)
    }
    private var producto: String {
        var partes: [String] = []
        if lineas.cuartosRes > 0 { partes.append(cuartosTexto(lineas.cuartosRes)) }
        partes.append(lineas.kilosTotal.kg)
        return partes.joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 12) {
            Avatar(foto: contacto?.foto, nombre: contacto?.nombre ?? "", tam: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(contacto?.nombre ?? vacio)
                        .font(.body.weight(.semibold)).lineLimit(1)
                    EstadoEtiqueta(estado: estado)
                    Spacer(minLength: 6)
                    Text(total.dinero)
                        .font(.body.weight(.bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .strikethrough(cancelada)
                        .foregroundStyle(cancelada ? .secondary : .primary)
                }
                HStack(spacing: 8) {
                    Text("#\(Folios.texto(folio)) · \(cuando)")
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(producto)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .opacity(cancelada ? 0.6 : 1)
    }
}

extension View {
    /// Cada renglón como tarjeta redondeada sobre el fondo de la app (incluye la flechita del NavigationLink).
    func filaTarjeta() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 10, leading: 24, bottom: 10, trailing: 22))
            .listRowSeparator(.hidden)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.tarjeta)
                    .padding(.horizontal, 12).padding(.vertical, 4)
            )
    }
}

struct EstadoEtiqueta: View {
    let estado: String?
    var body: some View {
        if estado == Estado.cancelada {
            Text("Cancelada").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                .background(.red.opacity(0.15), in: Capsule()).foregroundStyle(.red)
        } else if estado == Estado.editada {
            Text("Editada").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                .background(.orange.opacity(0.15), in: Capsule()).foregroundStyle(.orange)
        }
    }
}

struct VentaDetalleView: View {
    @ObservedObject var venta: Venta
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @State private var editar = false
    @State private var confirmarCancelar = false
    @State private var imprimir = false
    @State private var formato: FormatoPDF = .ticket
    @FetchRequest private var historial: FetchedResults<Bitacora>

    init(venta: Venta) {
        self.venta = venta
        _historial = FetchRequest(
            sortDescriptors: [SortDescriptor(\Bitacora.fecha, order: .reverse)],
            predicate: NSPredicate(format: "referenciaID == %@", (venta.id ?? UUID()) as CVarArg))
    }

    private var lineas: [Linea] {
        venta.lineasArray.sorted { $0.orden < $1.orden }
    }
    private var cancelada: Bool { venta.estado == Estado.cancelada }

    var body: some View {
        List {
            Section {
                LabeledContent("Cliente", value: venta.cliente?.nombre ?? "—")
                LabeledContent("Fecha", value: venta.fecha?.corta ?? "—")
                LabeledContent("Estado") {
                    if cancelada { EstadoEtiqueta(estado: venta.estado) }
                    else { MarcaCobro(cobro: CobroNota.de(pagado: PagosNota.suma(PagosNota.activos(venta)), total: venta.total.valor)) }
                }
                LabeledContent("Total") { Text(venta.total.valor.dinero).font(.title3.bold()) }
                if let n = venta.notas, !n.isEmpty { LabeledContent("Notas", value: n) }
                PieDispositivo(creadoPor: venta.creadoPor, creadoEn: venta.creadoEn,
                               creadoEnDispositivo: venta.creadoEnDispositivo,
                               modificadoPor: venta.modificadoPor, modificadoEn: venta.modificadoEn,
                               modificadoEnDispositivo: venta.modificadoEnDispositivo)
            }
            Section("Renglones") {
                ForEach(lineas) { l in
                    HStack {
                        Text(l.borrador.descripcion)
                        Spacer()
                        Text(l.importe.valor.dinero).monospacedDigit()
                    }
                }
            }
            SeccionPagos(pagos: PagosNota.activos(venta), total: venta.total.valor, cancelada: cancelada)
            Section("Historial") {
                ForEach(historial) { b in
                    VStack(alignment: .leading) {
                        Text("\(b.usuario ?? "—") \(b.accion ?? "")").bold()
                        Text("\(b.fecha?.corta ?? "") · \(Dispositivo.visible(b.dispositivo))")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(b.detalle ?? "").font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Folio \(venta.folioTexto)")
        .toolbar {
            Button { imprimir = true } label: { Label("Imprimir", systemImage: "printer") }
            if !cancelada {
                Menu {
                    Button { editar = true } label: { Label("Editar nota", systemImage: "pencil") }
                    Button(role: .destructive) { confirmarCancelar = true } label: {
                        Label("Cancelar venta", systemImage: "xmark.circle")
                    }
                } label: {
                    Label("Opciones", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $editar) { VentaFormView(venta: venta) }
        .sheet(isPresented: $imprimir) {
            HojaImpresion(titulo: "Nota folio \(venta.folioTexto)", reporte: Reportes.ticket(venta), formato: $formato)
        }
        .confirmationDialog("¿Cancelar la venta folio \(venta.folioTexto)?", isPresented: $confirmarCancelar) {
            Button("Cancelar venta", role: .destructive, action: cancelar)
        } message: {
            let pagos = PagosNota.activos(venta)
            if pagos.isEmpty {
                Text("No se borra: queda registrada como cancelada y deja de sumar a la deuda del cliente.")
            } else {
                Text("No se borra: queda registrada como cancelada. También se cancela el pago de \(pagos.reduce(Decimal(0)) { $0 + $1.monto.valor }.dinero) que se registró con esta nota.")
            }
        }
    }

    private func cancelar() {
        do { try OperacionesNota.cancelar(venta: venta, repo: repo) }
        catch { AvisoError.shared.texto = error.localizedDescription }
    }
}

/// Pagos hechos dentro de una nota: cuánto, cómo, cuándo y quién lo anotó.
struct SeccionPagos: View {
    let pagos: [Abono]
    let total: Decimal
    let cancelada: Bool

    var body: some View {
        if !cancelada {
            Section("Pagos de esta nota") {
                if pagos.isEmpty {
                    Text("Sin pago al momento: quedó a crédito.").foregroundStyle(.secondary)
                }
                ForEach(pagos) { a in
                    let forma = FormaPago.leer(a.formaPago)
                    HStack {
                        Label(forma.titulo, systemImage: forma.icono)
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(a.monto.valor.dinero).monospacedDigit()
                            Text("\(a.fecha?.corta ?? "—") · \(a.creadoPor ?? "—")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                let queda = total - PagosNota.suma(pagos)
                if queda > 0, !pagos.isEmpty {
                    LabeledContent("Quedó a deber", value: queda.dinero)
                }
            }
        }
    }
}

/// Selector de día limpio: ‹ Hoy, 19 oct › y calendario al picar la fecha.
struct SelectorDia: View {
    @Binding var dia: Date
    @State private var calendario = false
    private let cal = Calendar.current

    private var etiqueta: String {
        let fecha = dia.formatted(.dateTime.day().month(.abbreviated))
        if cal.isDateInToday(dia) { return "Hoy, \(fecha)" }
        if cal.isDateInYesterday(dia) { return "Ayer, \(fecha)" }
        return dia.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    var body: some View {
        HStack(spacing: 2) {
            Button { mover(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                .accessibilityLabel("Día anterior")
            Button { calendario.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                    Text(etiqueta).fontWeight(.semibold)
                }
                .font(.callout)
                .frame(minWidth: 130)
            }
            .popover(isPresented: $calendario) {
                VStack(spacing: 8) {
                    DatePicker("", selection: $dia, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    Button("Ir a hoy") { dia = .now; calendario = false }
                        .disabled(cal.isDateInToday(dia))
                }
                .padding(12)
                .frame(width: 280)
            }
            Button { mover(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                .accessibilityLabel("Día siguiente")
                .disabled(cal.isDateInToday(dia))
        }
        .buttonStyle(.borderless)
    }

    private func mover(_ n: Int) {
        dia = cal.date(byAdding: .day, value: n, to: dia) ?? dia
    }
}
