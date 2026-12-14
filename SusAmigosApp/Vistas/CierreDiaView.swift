//
//  CierreDiaView.swift
//  Pantalla del cierre del día (se abre desde Caja o al tocar la notificación).
//

import SwiftUI
import CoreData

struct CierreDiaView: View {
    let dia: Date
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var r: ResumenCierre?
    @State private var imprimir = false
    @State private var formato: FormatoPDF = .ticket

    var body: some View {
        NavigationStack {
            Group {
                if let r { contenido(r) } else { ProgressView() }
            }
            .navigationTitle("Cierre del día")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { imprimir = true } label: { Label("Imprimir", systemImage: "printer") }
                        .disabled(r == nil)
                }
            }
            .sheet(isPresented: $imprimir) {
                if let r { HojaImpresion(titulo: "Cierre del día", reporte: CierreDia.reporte(r), formato: $formato) }
            }
            .task { r = CierreDia.calcular(dia, ctx: ctx) }
        }
        .tamanoMac(520, 540)
    }

    private func contenido(_ r: ResumenCierre) -> some View {
        List {
            Section {
                ResumenDia(titulo: r.dia.formatted(.dateTime.weekday(.wide).day().month(.wide)).primeraMayuscula,
                           total: r.vendido.dinero, icono: "moon.stars.fill", color: .indigo,
                           datos: [
                               DatoResumen(titulo: "notas", valor: "\(r.notas)",
                                           detalle: r.canceladas > 0 ? "\(r.canceladas) canceladas" : nil),
                               DatoResumen(titulo: "cobrado", valor: r.cobrado.dinero),
                               DatoResumen(titulo: "a crédito", valor: r.aCredito.dinero),
                           ])
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                fila("Con cuánto se abrió", r.fondo)
                fila("+ Cobros en efectivo", r.cobradoEfectivo, .green)
                fila("− Pagos a proveedores", r.pagadoEfectivo, .orange)
                fila("− Gastos en efectivo", r.gastosEfectivo, .red)
                LabeledContent {
                    Text(r.deberiaHaber.dinero).font(.title3.bold()).monospacedDigit()
                } label: {
                    Label("Debería haber en caja", systemImage: "banknote.fill").font(.headline)
                }
            } header: { Text("Caja") } footer: {
                if r.cobradoOtros > 0 { Text("Además se cobraron \(r.cobradoOtros.dinero) por transferencia o cheque.") }
            }
            Section("Movimientos") {
                fila("Compras", r.comprado)
                fila("Gastos (todos)", r.gastosTotal)
                LabeledContent("Kilos vendidos", value: r.kilosVendidos.kg)
                LabeledContent("Cuartos", value: "salieron \(r.cuartosSalieron) · entraron \(r.cuartosEntraron)")
                LabeledContent("En existencia", value: Canales.texto(r.existencia))
            }
            Section(r.debiendo.isEmpty ? "Todos los de hoy pagaron" : "Quedaron debiendo (\(r.debiendo.count))") {
                ForEach(r.debiendo, id: \.nombre) { d in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.nombre).font(.body.weight(.medium))
                            Text("Hoy compró \(d.hoy.dinero)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(d.saldo.dinero).monospacedDigit().foregroundStyle(.red)
                    }
                }
            }
        }
        .fondoApp()
    }

    private func fila(_ t: String, _ v: Decimal, _ color: Color = .primary) -> some View {
        LabeledContent(t) {
            Text(v.dinero).monospacedDigit().foregroundStyle(v == 0 ? Color.secondary : color)
        }
    }
}

/// Ajustes → Cierre del día.
struct CierreAjustes: View {
    @State private var activo = CierreDia.activo
    @State private var hora = Calendar.current.date(byAdding: .minute, value: CierreDia.minutos,
                                                    to: Calendar.current.startOfDay(for: .now)) ?? .now
    @State private var probado = false

    var body: some View {
        Form {
            Section {
                Toggle("Mandar el cierre del día", isOn: $activo)
                    .onChange(of: activo) { _, on in
                        CierreDia.activo = on
                        Task { if on { _ = await CierreDia.pedirPermiso() }; await CierreDia.programar() }
                    }
                if activo {
                    DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                        .onChange(of: hora) { _, h in
                            let c = Calendar.current.dateComponents([.hour, .minute], from: h)
                            CierreDia.minutos = (c.hour ?? 20) * 60 + (c.minute ?? 0)
                            Task { await CierreDia.programar() }
                        }
                }
            } footer: {
                Text("Llega una notificación con lo vendido, lo cobrado, lo que debería haber en caja y quién quedó debiendo. Al tocarla se abre el cierre completo para imprimirlo.")
            }
            Section {
                Button(probado ? "Enviada: llega en 5 segundos" : "Probar ahora", systemImage: "bell.badge") {
                    probado = true
                    Task { await CierreDia.probar() }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Cierre del día")
    }
}
