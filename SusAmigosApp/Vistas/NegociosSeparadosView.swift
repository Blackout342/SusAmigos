//
//  NegociosSeparadosView.swift
//  Llegaron dos negocios distintos con datos a la misma cuenta. Nada se mezcla hasta que la persona decida.
//

import CoreData
import SwiftUI

struct NegociosSeparadosView: View {
    let negocios: [NegocioDetectado]
    @State private var persistencia = PersistenceController.shared
    @State private var elegido: NegocioDetectado?
    @State private var unir = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Label("Hay \(negocios.count) negocios distintos en esta cuenta", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(.orange)
                Text("Puede pasar si se crearon en equipos diferentes, o si uno tenía datos de prueba. No se mezclaron y no se puede capturar hasta elegir.")
            }
            ForEach(negocios) { n in
                Section(n.nombre) {
                    LabeledContent("Creado", value: n.creado?.corta ?? "—")
                    LabeledContent("Contactos", value: "\(n.contactos)")
                    LabeledContent("Ventas", value: "\(n.ventas)")
                    LabeledContent("Compras", value: "\(n.compras)")
                    LabeledContent("Último movimiento", value: n.ultimo?.corta ?? "—")
                    LabeledContent("Capturado en", value: n.equipos.isEmpty ? "—" : n.equipos)
                    Button("Éste es el negocio real") { elegido = n }
                }
            }
            Section {
                Button("Son el mismo negocio: unirlos", role: .destructive) { unir = true }
            } footer: { Text("Únelos solo si los dos tienen datos verdaderos. Unir no se puede deshacer.") }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .confirmationDialog("¿Quedarte con este negocio?", isPresented: Binding(get: { elegido != nil }, set: { if !$0 { elegido = nil } }), presenting: elegido) { n in
            Button("Quedarme con éste y apartar lo demás", role: .destructive) {
                do { try persistencia.quedarse(con: n.id) } catch { self.error = error.localizedDescription }
            }
        } message: { _ in Text("Lo demás se guarda antes en un respaldo de este equipo y se quita de la app, aquí y en los otros equipos de esta cuenta.") }
        .confirmationDialog("¿Unir los negocios?", isPresented: $unir) {
            Button("Unirlos en uno solo", role: .destructive) {
                do { try persistencia.unirNegocios() } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Clientes, ventas y deudas de todos quedan juntos. Antes se guarda una copia.") }
    }
}
