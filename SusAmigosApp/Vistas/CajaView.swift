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
    /// Dinero con el que se abrió la caja ese día (se guarda por día en este equipo).
    @State private var fondo: Decimal = 0
    @State private var nuevoCobro = false
    @State private var nuevoPago = false
    @State private var nuevoGasto = false
    @State private var editarAbono: Abono?
    @State private var editarGasto: Gasto?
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

    private static func claveFondo(_ d: Date) -> String {
        "fondoCaja-" + d.formatted(.iso8601.year().month().day())
    }
    static func fondoGuardado(_ d: Date) -> Decimal {
        Decimal(string: UserDefaults.standard.string(forKey: claveFondo(d)) ?? "") ?? 0
    }

    /// Cuánto dinero en efectivo debería haber en la caja.
    private var balanceDelDia: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Debería haber en caja", systemImage: "banknote.fill")
                    .font(.headline)
                Spacer()
                Text(deberiaHaber.dinero)
                    .font(.title.bold()).monospacedDigit()
                    .foregroundStyle(deberiaHaber >= 0 ? Color.primary : Color.red)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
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
                    .onChange(of: fondo) { _, f in
                        UserDefaults.standard.set(NSDecimalNumber(decimal: f).stringValue, forKey: Self.claveFondo(dia))
                    }
            }
            renglon("+ Cobros en efectivo", suma(cobros, soloEfectivo: true), .green)
            renglon("− Pagos a proveedores en efectivo", suma(pagos, soloEfectivo: true), .orange)
            renglon("− Gastos en efectivo", suma(gastosDia, soloEfectivo: true), .red)
            Text("Vendido en el día: \(vendido.dinero) · cobrado en total: \(suma(cobros).dinero)")
                .font(.caption).foregroundStyle(.secondary)
            let otros = suma(cobros) - suma(cobros, soloEfectivo: true)
            if otros > 0 {
                Text("Además se cobraron \(otros.dinero) por transferencia o cheque (no están en la caja).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.blue.opacity(0.25)))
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
                                        Button("Cancelar gasto", role: .destructive) { Acciones.cancelar(g, ctx: ctx) }
                                    }
                                }
                        }
                    } header: { encabezado("Gastos", suma(gastosDia)) }
                }
            }
            .fondoApp()
            .navigationTitle("Caja")
            .tituloCompacto()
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
                fondo = Self.fondoGuardado(d)
            }
            .onAppear {
                fondo = Self.fondoGuardado(dia)
                if nav.mostrarCierre { cierre = true; nav.mostrarCierre = false }
            }
            .onChange(of: nav.mostrarCierre) { _, m in
                if m { dia = .now; cierre = true; nav.mostrarCierre = false }
            }
            .sheet(isPresented: $cierre) { CierreDiaView(dia: dia) }
            .sheet(isPresented: $nuevoCobro) { AbonoFormView(tipo: .cliente) }
            .sheet(isPresented: $nuevoPago) { AbonoFormView(tipo: .proveedor) }
            .sheet(isPresented: $nuevoGasto) { GastoFormView(gasto: nil) }
            .sheet(item: $editarAbono) { a in
                AbonoFormView(tipo: a.direccion == "pago" ? .proveedor : .cliente, abono: a)
            }
            .sheet(item: $editarGasto) { GastoFormView(gasto: $0) }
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
                                Button("Cancelar abono", role: .destructive) { Acciones.cancelar(a, ctx: ctx) }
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
