//
//  PrimerosPasos.swift
//  Guía para el primer uso: qué falta configurar. Se va solita cuando todo está listo.
//

import SwiftUI
import CoreData

struct PrimerosPasos: View {
    @Environment(\.managedObjectContext) private var ctx
    @AppStorage("ocultarPrimerosPasos") private var ocultar = false
    @AppStorage("respaldoManual") private var respaldoManual = false
    @FetchRequest(sortDescriptors: []) private var contactos: FetchedResults<Contacto>
    @FetchRequest(sortDescriptors: []) private var usuarios: FetchedResults<Usuario>
    @State private var hayCompras = false
    @State private var hayVentas = false

    private struct Paso: Identifiable {
        let id: String
        let titulo: String
        let hecho: Bool
        let destino: Seccion
    }

    private var pasos: [Paso] {
        [
            Paso(id: "clientes", titulo: "Agrega a tus clientes", hecho: contactos.contains { $0.tipo == "cliente" }, destino: .clientes),
            Paso(id: "proveedores", titulo: "Agrega a tus proveedores", hecho: contactos.contains { $0.tipo == "proveedor" }, destino: .proveedores),
            Paso(id: "compras", titulo: "Registra lo que hay en el almacén (una compra)", hecho: hayCompras, destino: .compras),
            Paso(id: "ventas", titulo: "Registra tu primera venta", hecho: hayVentas, destino: .ventas),
            Paso(id: "personas", titulo: "Agrega a las personas que van a capturar", hecho: usuarios.count > 1, destino: .ajustes),
            Paso(id: "respaldo", titulo: "Guarda un respaldo en un archivo", hecho: respaldoManual, destino: .ajustes),
        ]
    }

    var body: some View {
        let lista = pasos
        let hechos = lista.filter(\.hecho).count
        if !ocultar && hechos < lista.count {
            Panel(titulo: "Primeros pasos · \(hechos) de \(lista.count)") {
                ProgressView(value: Double(hechos), total: Double(lista.count))
                ForEach(lista) { p in
                    Button { Navegacion.ir(p.destino) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: p.hecho ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(p.hecho ? Color.green : Color.secondary)
                            Text(p.titulo)
                                .strikethrough(p.hecho)
                                .foregroundStyle(p.hecho ? .secondary : .primary)
                            Spacer()
                            if !p.hecho { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                        }
                        .font(.callout)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(p.hecho)
                }
                Button("Ocultar esta guía") { ocultar = true }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
            .onAppear(perform: revisar)
        }
    }

    private func revisar() {
        hayCompras = ((try? ctx.count(for: Compra.fetchRequest())) ?? 0) > 0
        hayVentas = ((try? ctx.count(for: Venta.fetchRequest())) ?? 0) > 0
    }
}
