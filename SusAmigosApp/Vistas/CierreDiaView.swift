//
//  CierreDiaView.swift
//  Pantalla del cierre del día (se abre desde Caja o al tocar la notificación).
//

import SwiftUI
import CoreData
import UserNotifications

struct CierreDiaView: View {
    let dia: Date
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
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
                        .efectoPuntero()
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
            } header: { Text("Efectivo en caja") }
            Section {
                ForEach(r.porForma) { FilaDineroForma(fila: $0) }
            } header: { Text("Por forma de pago") } footer: {
                Text("Solo el efectivo está en el cajón. Lo demás se revisa en el banco.")
            }
            Section {
                fila("Pagaron al momento", r.pagadoAlMomento, .green)
                fila("Quedó a crédito", r.aCredito, .red)
                fila("Cobros de deudas anteriores", r.cobradoDeAntes, .green)
            } header: { Text("Ventas y cobros") } footer: {
                Text("A crédito es lo que se fió ese día. Lo que se debe hoy está en Deudas.")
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
    @AppStorage(Pref.cifrasEnAviso) private var cifras = true
    @State private var explicar = false
    @State private var comoActivar = false
    #if DEBUG
    @State private var probado = false
    #endif

    var body: some View {
        Form {
            Section {
                Toggle("Mandar el cierre del día", isOn: $activo)
                    .onChange(of: activo) { _, on in
                        if on {
                            // El permiso se pide después de este aviso, no al abrir la app.
                            explicar = true
                        } else {
                            CierreDia.activo = false
                            Task { await CierreDia.programar() }
                        }
                    }
                if activo {
                    DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute)
                        .onChange(of: hora) { _, h in
                            let c = Calendar.current.dateComponents([.hour, .minute], from: h)
                            CierreDia.minutos = (c.hour ?? 20) * 60 + (c.minute ?? 0)
                            Task { await CierreDia.programar() }
                        }
                    Toggle("Mostrar cantidades en el aviso", isOn: $cifras)
                        .onChange(of: cifras) { _, _ in Task { await CierreDia.programar() } }
                }
            } footer: {
                Text("Llega una notificación con lo vendido, lo cobrado, lo que debería haber en caja y quién quedó debiendo. Al tocarla se abre el cierre completo para imprimirlo. El aviso se puede ver con el equipo bloqueado: apaga las cantidades si otras personas lo usan.")
            }
            #if DEBUG
            Section {
                Button(probado ? "Enviada: llega en 5 segundos" : "Probar ahora", systemImage: "bell.badge") {
                    probado = true
                    Task { await CierreDia.probar() }
                }
            }
            #endif
        }
        .formStyle(.grouped)
        .navigationTitle("Cierre del día")
        .alert("Aviso de cierre", isPresented: $explicar) {
            Button("Activar") { Task { await activarAviso() } }
            Button("Ahora no", role: .cancel) { activo = false }
        } message: {
            Text("A la hora que elijas, la app te avisa con lo vendido, lo cobrado y lo que debería haber en caja. Para eso necesita permiso de notificaciones.")
        }
        .alert("Notificaciones desactivadas", isPresented: $comoActivar) {
            Button("Abrir Configuración") { CierreDia.abrirConfiguracion() }
            Button("Cerrar", role: .cancel) {}
        } message: {
            Text("Actívalas en Configuración → Notificaciones → Sus Amigos, y vuelve a encender el aviso de cierre.")
        }
    }

    /// Pide el permiso solo después de que el usuario leyó para qué sirve.
    private func activarAviso() async {
        let concedido = await CierreDia.pedirPermiso()
        let estado = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if concedido || estado == .authorized || estado == .provisional {
            CierreDia.activo = true
            await CierreDia.programar()
        } else {
            activo = false
            CierreDia.activo = false
            comoActivar = true
        }
    }
}
