//
//  AvisosViews.swift
//  Panel de avisos en Inicio y hoja para mandar el mensaje de cobro.
//

import SwiftUI
import CoreData

struct PanelAvisos: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @State private var avisos: [Aviso] = []
    @State private var cobrar: Contacto?
    /// Para recalcular cuando cambian los datos.
    @FetchRequest(sortDescriptors: [], predicate: Rango.dia(.now)) private var hoy: FetchedResults<Venta>
    @FetchRequest(sortDescriptors: [], predicate: Rango.dia(.now)) private var abonosHoy: FetchedResults<Abono>

    @State private var hoyClave = Date.now.claveDia

    var body: some View {
        Group {
            if avisos.isEmpty {
                Panel(titulo: "Avisos") {
                    Label("Todo en orden: nadie atrasado, inventario suficiente y sin folios repetidos.",
                          systemImage: "checkmark.seal.fill")
                        .font(.subheadline).foregroundStyle(.green)
                }
            } else {
                Panel(titulo: "Avisos (\(avisos.count))") {
                    VStack(spacing: 0) {
                        ForEach(avisos) { a in
                            fila(a)
                            if a.id != avisos.last?.id { Divider().padding(.leading, 34) }
                        }
                    }
                }
            }
        }
        .task(id: "\(hoy.count)-\(abonosHoy.count)-\(RespaldoAutomatico.shared.aviso?.detalle ?? "")-\(Integridad.shared.pendientes.count)-\(hoyClave)") { avisos = Avisos.calcular(ctx: ctx) }
        .sheet(item: $cobrar) { MensajeCobroView(contacto: $0) }
        .alCambiarDia { _ in
            hoy.nsPredicate = Rango.dia(.now); abonosHoy.nsPredicate = Rango.dia(.now)
            hoyClave = Date.now.claveDia
        }
    }

    private func color(_ t: Aviso.Tipo) -> Color {
        switch t { case .respaldo: .red; case .datos: .orange; case .cobro: .red; case .precio: .blue; case .inventario: .orange; case .folio: .purple }
    }

    private func fila(_ a: Aviso) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: a.icono).foregroundStyle(color(a.tipo)).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.titulo).font(.subheadline.weight(.semibold))
                Text(a.detalle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if a.tipo == .respaldo {
                Button("Ajustes") { Navegacion.ir(.ajustes) }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            if let c = a.contacto {
                Button { cobrar = c } label: {
                    Label("Cobrar", systemImage: "message.fill").font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }
}

struct MensajeCobroView: View {
    @ObservedObject var contacto: Contacto
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var abrir
    @State private var texto = ""
    @State private var cargando = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Avatar(foto: contacto.foto, nombre: contacto.nombre ?? "", tam: 36)
                        VStack(alignment: .leading) {
                            Text(contacto.nombre ?? "").font(.headline)
                            Text(contacto.saldo > 0 ? "Debe \(contacto.saldo.dinero)" : "Al corriente")
                                .font(.subheadline).foregroundStyle(contacto.saldo > 0 ? .red : .secondary)
                        }
                    }
                }
                Section {
                    if cargando {
                        HStack { ProgressView(); Text("Redactando…").foregroundStyle(.secondary) }
                    } else {
                        TextEditor(text: $texto).frame(minHeight: 140)
                    }
                } header: { Text("Mensaje") } footer: { Text("Puedes editarlo antes de mandarlo.") }
                Section {
                    if let url = MensajeCobro.whatsapp(contacto.telefono, texto) {
                        Button { abrir(url) } label: { Label("Mandar por WhatsApp", systemImage: "message.fill") }
                    } else {
                        Label("Agrega su teléfono para mandarlo por WhatsApp", systemImage: "phone.badge.plus")
                            .foregroundStyle(.secondary)
                    }
                    ShareLink(item: texto) { Label("Compartir / otra app", systemImage: "square.and.arrow.up") }
                    Button("Volver a redactar", systemImage: "arrow.clockwise") { Task { await redactar() } }
                }
                .disabled(cargando)
            }
            .formStyle(.grouped)
            .navigationTitle(contacto.saldo > 0 ? "Mensaje de cobro" : "Mensaje")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .task { await redactar() }
        }
        .tamanoMac(480, 540)
    }

    private func redactar() async {
        cargando = true
        texto = await MensajeCobro.generar(contacto)
        cargando = false
    }
}
