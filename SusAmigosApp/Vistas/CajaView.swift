//
//  CajaView.swift
//  Caja del día: lo que se cobró, lo que se pagó a proveedores y los gastos.
//  Sirve para cuadrar el efectivo al final del día.
//

import SwiftUI
import CoreData

struct CajaView: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @FetchRequest(sortDescriptors: [SortDescriptor(\Abono.fecha, order: .reverse)],
                  predicate: Rango.dia(.now), animation: .default)
    private var abonos: FetchedResults<Abono>
    @FetchRequest(sortDescriptors: [SortDescriptor(\Gasto.fecha, order: .reverse)],
                  predicate: Rango.dia(.now), animation: .default)
    private var gastos: FetchedResults<Gasto>
    @FetchRequest(sortDescriptors: [], predicate: Rango.dia(.now))
    private var ventas: FetchedResults<Venta>

    @State private var cierre = false
    @Bindable private var nav = Navegacion.shared

    @State private var dia = Date()
    /// Dinero con el que se abrió la caja ese día. Está en la base: lo ven todos los equipos.
    @State private var fondo: Decimal = 0
    @State private var pendiente: (Date, Decimal)?
    @State private var guardarFondo: Task<Void, Never>?
    @FetchRequest(sortDescriptors: [], predicate: Caja.predicado(.now)) private var fondosDia: FetchedResults<FondoCaja>
    @State private var nuevoCobro = false
    @State private var nuevoPago = false
    @State private var nuevoGasto = false
    @State private var editarAbono: Abono?
    @State private var editarGasto: Gasto?
    @State private var porCancelar: CancelacionPendiente?
    private let cal = Calendar.current

    private func delDia(_ f: Date?) -> Bool { cal.isDate(f ?? .distantPast, inSameDayAs: dia) }

    private var cobros: [Abono] { abonos.filter { $0.direccion == "cobro" && delDia($0.fecha) } }
    private var pagos: [Abono] { abonos.filter { $0.direccion == "pago" && delDia($0.fecha) } }
    private var gastosDia: [Gasto] { gastos.filter { delDia($0.fecha) } }

    private func suma(_ a: [Abono], soloEfectivo: Bool = false) -> Decimal {
        var t: Decimal = 0
        for x in a where x.estado != Estado.cancelada && (!soloEfectivo || (x.formaPago ?? "efectivo") == "efectivo") {
            t += x.monto.valor
        }
        return t
    }
    private func suma(_ g: [Gasto], soloEfectivo: Bool = false) -> Decimal {
        var t: Decimal = 0
        for x in g where x.estado != Estado.cancelada && (!soloEfectivo || (x.formaPago ?? "efectivo") == "efectivo") {
            t += x.monto.valor
        }
        return t
    }
    private var vendido: Decimal {
        var t: Decimal = 0
        for v in ventas where v.estado != Estado.cancelada { t += v.total.valor }
        return t
    }
    private var efectivoNeto: Decimal {
        suma(cobros, soloEfectivo: true) - suma(pagos, soloEfectivo: true) - suma(gastosDia, soloEfectivo: true)
    }

    private var deberiaHaber: Decimal { fondo + efectivoNeto }

    /// Guarda poco después de terminar de escribir, no en cada número.
    private func programarFondo(_ monto: Decimal) {
        guardarFondo?.cancel()
        guard monto != Caja.fondo(dia, ctx: ctx) else { return }
        pendiente = (dia, monto)
        guardarFondo = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            escribirFondo()
        }
    }

    private func escribirFondo() {
        guardarFondo?.cancel()
        guard let (d, monto) = pendiente else { return }
        pendiente = nil
        do { try Caja.guardarFondo(monto, dia: d, repo: repo) }
        catch { AvisoError.shared.texto = error.localizedDescription }
    }

    private func cambiarDia(_ d: Date) {
        escribirFondo()
        fondosDia.nsPredicate = Caja.predicado(d)
        fondo = Caja.fondo(d, ctx: ctx)
    }

    /// Cuánto dinero en efectivo debería haber en la caja.
    private var balanceDelDia: some View {
        VStack(alignment: .leading, spacing: 10) {
            // El título arriba y la cantidad abajo: en el iPhone no caben juntos con miles de pesos.
            Label("Efectivo que debería haber", systemImage: "banknote.fill")
                .font(.headline)
            Text(deberiaHaber.dinero)
                .font(.title.bold()).monospacedDigit()
                .foregroundStyle(deberiaHaber >= 0 ? Color.primary : Color.red)
                .lineLimit(1).minimumScaleFactor(0.6)
            Divider()
            HStack {
                Text("Con cuánto se abrió")
                Spacer()
                Text("$").foregroundStyle(.secondary)
                CampoDecimal(valor: $fondo)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 110)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1)))
                    .onChange(of: fondo) { _, f in programarFondo(f) }
                    .onSubmit(escribirFondo)
            }
            renglon("+ Cobros en efectivo", suma(cobros, soloEfectivo: true), .green)
            renglon("− Pagos a proveedores en efectivo", suma(pagos, soloEfectivo: true), .orange)
            renglon("− Gastos en efectivo", suma(gastosDia, soloEfectivo: true), .red)
            Text("Vendido en el día: \(vendido.dinero) · cobrado en total: \(suma(cobros).dinero)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.blue.opacity(0.25)))
    }

    /// Todo el dinero del día, no solo los billetes.
    private var porForma: some View {
        let filas = Caja.porForma(abonos: cobros + pagos, gastos: gastosDia)
        let entro = filas.reduce(Decimal(0)) { $0 + $1.entro }
        let salio = filas.reduce(Decimal(0)) { $0 + $1.salio }
        return VStack(alignment: .leading, spacing: 10) {
            Label("Por forma de pago", systemImage: "creditcard.fill").font(.headline)
            Divider()
            ForEach(filas) { FilaDineroForma(fila: $0) }
            Divider()
            renglon("Entró en total", entro, .green)
            renglon("Salió en total", salio, .red)
            Text("Solo el efectivo está en el cajón. Lo demás se revisa en el banco.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.tarjeta))
    }

    private func renglon(_ t: String, _ v: Decimal, _ color: Color) -> some View {
        HStack {
            Text(t).foregroundStyle(.secondary)
            Spacer()
            Text(v.dinero).monospacedDigit().foregroundStyle(v == 0 ? Color.secondary : color)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                balanceDelDia
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                porForma
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                Button { cierre = true } label: {
                    Label("Ver cierre del día", systemImage: "moon.stars.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(.indigo)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                if cobros.isEmpty && pagos.isEmpty && gastosDia.isEmpty {
                    FilaVacia(titulo: "Sin movimientos de caja", icono: "banknote",
                              detalle: "Registra cobros, pagos o gastos con el botón +")
                }

                seccionAbonos("Cobros a clientes", cobros, color: .green, icono: "arrow.down")
                seccionAbonos("Pagos a proveedores", pagos, color: .orange, icono: "arrow.up")

                if !gastosDia.isEmpty {
                    Section {
                        ForEach(gastosDia) { g in
                            let cat = CategoriaGasto(rawValue: g.categoria ?? "") ?? .otro
                            let cancelado = g.estado == Estado.cancelada
                            FilaIcono(icono: cat.icono, color: cat.color,
                                      titulo: (g.concepto?.isEmpty == false ? g.concepto! : cat.titulo),
                                      subtitulo: subtitulo(g.formaPago, g.creadoPor, g.fecha),
                                      monto: g.monto.valor.dinero, tachado: cancelado)
                                .contextMenu {
                                    if !cancelado {
                                        Button("Editar") { editarGasto = g }
                                        Button("Cancelar gasto", role: .destructive) { porCancelar = .gasto(g) { Acciones.cancelar(g, ctx: ctx) } }
                                    }
                                }
                        }
                    } header: { encabezado("Gastos", suma(gastosDia)) }
                }
            }
            .fondoApp()
            .navigationTitle("Caja")
            .tituloCompacto()
            .botonAyuda("caja")
            .toolbar {
                ToolbarItem(placement: .selectorFecha) { SelectorDia(dia: $dia) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { nuevoCobro = true } label: { Label("Cobro de cliente", systemImage: "arrow.down.circle") }
                        Button { nuevoPago = true } label: { Label("Pago a proveedor", systemImage: "arrow.up.circle") }
                        Button { nuevoGasto = true } label: { Label("Gasto", systemImage: "creditcard") }
                    } label: {
                        Label("Registrar", systemImage: "plus")
                    }
                    .efectoPuntero()
                }
            }
            .onChange(of: dia) { _, d in
                abonos.nsPredicate = Rango.dia(d)
                gastos.nsPredicate = Rango.dia(d)
                ventas.nsPredicate = Rango.dia(d)
                cambiarDia(d)
            }
            // Otro equipo cambió el fondo de este día.
            .onChange(of: fondosDia.map { $0.monto.valor }) { _, _ in
                if pendiente == nil { fondo = Caja.fondo(dia, ctx: ctx) }
            }
            .onDisappear(perform: escribirFondo)
            .onAppear {
                fondo = Caja.fondo(dia, ctx: ctx)
                if nav.mostrarCierre { cierre = true; nav.mostrarCierre = false }
            }
            .onChange(of: nav.mostrarCierre) { _, m in
                if m { dia = .now; cierre = true; nav.mostrarCierre = false }
            }
            .onChange(of: cierre) { _, abre in if abre { escribirFondo() } }
            .sheet(isPresented: $cierre) { CierreDiaView(dia: dia) }
            .siguiendoHoy($dia)
            .sheet(isPresented: $nuevoCobro) { AbonoFormView(tipo: .cliente) }
            .sheet(isPresented: $nuevoPago) { AbonoFormView(tipo: .proveedor) }
            .sheet(isPresented: $nuevoGasto) { GastoFormView(gasto: nil) }
            .sheet(item: $editarAbono) { a in
                AbonoFormView(tipo: a.direccion == "pago" ? .proveedor : .cliente, abono: a)
            }
            .sheet(item: $editarGasto) { GastoFormView(gasto: $0) }
            .confirmaCancelacion($porCancelar)
        }
    }

    @ViewBuilder
    private func seccionAbonos(_ titulo: String, _ lista: [Abono], color: Color, icono: String) -> some View {
        if !lista.isEmpty {
            Section {
                ForEach(lista) { a in
                    let cancelado = a.estado == Estado.cancelada
                    let forma = FormaPago(rawValue: a.formaPago ?? "") ?? .efectivo
                    FilaIcono(icono: forma.icono, color: color,
                              titulo: a.contacto?.nombre ?? "—",
                              subtitulo: subtitulo(a.formaPago, a.creadoPor, a.fecha) + (a.notas?.isEmpty == false ? " · \(a.notas!)" : ""),
                              monto: a.monto.valor.dinero, tachado: cancelado)
                        .contextMenu {
                            if !cancelado {
                                Button("Editar") { editarAbono = a }
                                Button("Cancelar abono", role: .destructive) { porCancelar = .abono(a) { Acciones.cancelar(a, ctx: ctx) } }
                            }
                        }
                }
            } header: { encabezado(titulo, suma(lista)) }
        }
    }

    private func encabezado(_ t: String, _ total: Decimal) -> some View {
        HStack { Text(t); Spacer(); Text(total.dinero).monospacedDigit() }
    }

    private func subtitulo(_ forma: String?, _ quien: String?, _ fecha: Date?) -> String {
        let f = FormaPago(rawValue: forma ?? "")?.titulo ?? "Efectivo"
        let hora = (fecha ?? .now).formatted(date: .omitted, time: .shortened)
        return "\(f) · \(hora) · \(quien ?? "—")"
    }
}

/// Una forma de pago: cuánto quedó y, debajo, cuánto entró y salió.
struct FilaDineroForma: View {
    let fila: DineroForma
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: fila.forma.icono).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(fila.forma.titulo)
                Text(fila.sinMovimiento ? "Sin movimiento" : "Entró \(fila.entro.dinero) · Salió \(fila.salio.dinero)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(fila.neto.dinero).font(.body.weight(.semibold)).monospacedDigit()
                .foregroundStyle(fila.sinMovimiento ? Color.secondary : (fila.neto < 0 ? Color.red : Color.primary))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}
