//
//  ComprasView.swift
//  Lista de compras por día, detalle y cancelar.
//

import SwiftUI
import CoreData

struct ComprasView: View {
    @FetchRequest(sortDescriptors: [SortDescriptor(\Compra.fecha, order: .reverse)],
                  predicate: Rango.dia(.now), animation: .default)
    private var compras: FetchedResults<Compra>
    @Environment(\.horizontalSizeClass) private var clase
    @Bindable private var nav = Navegacion.shared
    @State private var nueva = false
    @State private var dia = Date()

    private var delDia: [Compra] {
        compras.filter { Calendar.current.isDate($0.fecha ?? .distantPast, inSameDayAs: dia) }
    }
    private var activas: [Compra] { delDia.filter { $0.estado != Estado.cancelada } }
    private var totalDia: Decimal {
        var t: Decimal = 0
        for c in activas { t += c.total.valor }
        return t
    }
    private var kilosDia: Decimal {
        var ls: [Linea] = []
        for c in activas { ls += c.lineasArray }
        return ls.kilosTotal
    }
    private var cuartosDia: Int {
        var ls: [Linea] = []
        for c in activas { ls += c.lineasArray }
        return ls.cuartosRes
    }

    var body: some View {
        NavigationStack {
            List {
                ResumenDia(titulo: "Comprado en el día", total: totalDia.dinero,
                           icono: "shippingbox.fill", color: .orange,
                           datos: [
                               DatoResumen(titulo: activas.count == 1 ? "nota" : "notas", valor: "\(activas.count)"),
                               DatoResumen(titulo: "cuartos", valor: "\(cuartosDia)",
                                           detalle: cuartosDia > 0 ? Canales.texto(cuartosDia) : nil),
                               DatoResumen(titulo: "kilos", valor: kilosDia.kg),
                           ])
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if delDia.isEmpty {
                    FilaVacia(titulo: "Sin compras este día", icono: "shippingbox", detalle: "Registra una con el botón +")
                }
                ForEach(delDia) { c in
                    NavigationLink(value: c) { CompraFila(compra: c) }
                        .filaTarjeta()
                }
            }
            .listStyle(.plain)
            .fondoApp()
            .navigationTitle("Compras")
            .tituloCompacto()
            .botonAyuda("compras")
            .navigationDestination(for: Compra.self) { CompraDetalleView(compra: $0) }
            .toolbar {
                ToolbarItem(placement: .selectorFecha) { SelectorDia(dia: $dia) }
                ToolbarItem(placement: .primaryAction) {
                    Button { nueva = true } label: { Label("Nueva compra", systemImage: "plus") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $nueva) { CompraFormView(compra: nil) }
            .siguiendoHoy($dia)
            .onChange(of: dia) { _, d in compras.nsPredicate = Rango.dia(d) }
            .onChange(of: nav.abrirNuevaCompra) { _, abrir in
                guard abrir else { return }
                nueva = true
                nav.abrirNuevaCompra = false
            }
            .onAppear {
                if nav.abrirNuevaCompra { nueva = true; nav.abrirNuevaCompra = false }
            }
        }
    }
}

struct CompraFila: View {
    @ObservedObject var compra: Compra
    var body: some View {
        NotaFila(contacto: compra.proveedor, vacio: "Sin proveedor", folio: compra.folio, fecha: compra.fecha,
                 lineas: compra.lineasArray, total: compra.total.valor, estado: compra.estado)
    }
}

struct CompraDetalleView: View {
    @ObservedObject var compra: Compra
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @State private var editar = false
    @State private var confirmar = false

    private var lineas: [Linea] { compra.lineasArray.sorted { $0.orden < $1.orden } }

    var body: some View {
        List {
            Section {
                LabeledContent("Proveedor", value: compra.proveedor?.nombre ?? "—")
                LabeledContent("Fecha", value: compra.fecha?.corta ?? "—")
                LabeledContent("Estado") {
                    if compra.estado == Estado.cancelada { EstadoEtiqueta(estado: compra.estado) }
                    else { MarcaCobro(cobro: CobroNota.de(pagado: PagosNota.suma(PagosNota.activos(compra)), total: compra.total.valor)) }
                }
                LabeledContent("Total") { Text(compra.total.valor.dinero).font(.title3.bold()) }
                if let n = compra.notas, !n.isEmpty { LabeledContent("Comentarios", value: n) }
                PieDispositivo(creadoPor: compra.creadoPor, creadoEn: compra.creadoEn,
                               creadoEnDispositivo: compra.creadoEnDispositivo,
                               modificadoPor: compra.modificadoPor, modificadoEn: compra.modificadoEn,
                               modificadoEnDispositivo: compra.modificadoEnDispositivo)
            }
            SeccionPagos(pagos: PagosNota.activos(compra), total: compra.total.valor, cancelada: compra.estado == Estado.cancelada)
            Section("Renglones") {
                ForEach(lineas) { l in
                    HStack { Text(l.borrador.descripcion); Spacer(); Text(l.importe.valor.dinero).monospacedDigit() }
                }
            }
        }
        .navigationTitle("Compra \(compra.folioTexto)")
        .toolbar {
            if compra.estado != Estado.cancelada {
                Menu {
                    Button { editar = true } label: { Label("Editar compra", systemImage: "pencil") }
                    Button(role: .destructive) { confirmar = true } label: {
                        Label("Cancelar compra", systemImage: "xmark.circle")
                    }
                } label: {
                    Label("Opciones", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $editar) { CompraFormView(compra: compra) }
        .confirmationDialog("¿Cancelar la compra \(compra.folioTexto)?", isPresented: $confirmar) {
            Button("Cancelar compra", role: .destructive) {
                do { try OperacionesNota.cancelar(compra: compra, repo: repo) }
                catch { AvisoError.shared.texto = error.localizedDescription }
            }
        }
    }
}
