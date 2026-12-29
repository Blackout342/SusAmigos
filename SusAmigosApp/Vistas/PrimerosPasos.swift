//
//  PrimerosPasos.swift
//  Guía para el primer uso: qué falta configurar. Se va solita cuando todo está listo.
//

import SwiftUI
import CoreData
import CloudKit

/// Primera pantalla: crear el negocio en este Apple ID o esperar una invitación.
struct EleccionNegocio: View {
    @State private var persistencia = PersistenceController.shared
    @State private var paso: Paso = PersistenceController.usarICloud && PersistenceController.decision == .unirme ? .unirme : .elegir

    private enum Paso { case elegir, confirmar, unirme }

    var body: some View {
        NavigationStack {
            Group {
                switch paso {
                case .elegir: opciones
                case .confirmar: confirmar
                case .unirme: unirme
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fondoApp()
            .navigationTitle("Este dispositivo")
        }
        .overlay(alignment: .bottom) {
            BotonModoDemostracion()
        }
    }

    private var opciones: some View {
        VStack(alignment: .leading, spacing: 16) {
            if persistencia.faltaNegocio || persistencia.perdioAcceso {
                VStack(alignment: .leading, spacing: 10) {
                    Label(persistencia.perdioAcceso ? "Ya no tienes acceso al negocio" : "El negocio no está en este equipo",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.orange)
                    Text(persistencia.perdioAcceso
                         ? "El dueño dejó de compartirlo contigo. Pídele otra invitación."
                         : "Aquí había datos y ahora la base está vacía. Puede ser porque se cerró la sesión de iCloud. Si es así, vuelve a entrar con la misma cuenta. Si no, restaura la última copia.")
                        .font(.callout)
                    if !persistencia.perdioAcceso, let ultimo = Respaldo.ultimo {
                        BotonRestaurar(titulo: "Restaurar la última copia de este equipo", archivo: ultimo) { entrar() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
            }
            Text("¿Cómo vas a usar la app aquí?")
                .font(.title2.bold())
            CampoNombreDispositivo()
            Button {
                paso = .confirmar
            } label: {
                opcion(titulo: "Crear el negocio en este dispositivo",
                       detalle: "Este Apple ID queda como dueño de los datos.",
                       icono: "plus.circle.fill")
            }
            .buttonStyle(.plain)
            .efectoPuntero()
            Button {
                persistencia.elegirUnirse()
                paso = .unirme
            } label: {
                opcion(titulo: "Unirme a un negocio existente",
                       detalle: PersistenceController.usarICloud
                           ? "Entras con el enlace que te manda el dueño. Aquí no se crea un negocio."
                           : "iCloud está apagado en esta versión",
                       icono: "person.badge.plus")
            }
            .buttonStyle(.plain)
            .efectoPuntero()
            .disabled(!PersistenceController.usarICloud)
            BotonRestaurar(titulo: "Ya tengo un respaldo: restaurarlo aquí") { entrar() }
                .buttonStyle(.bordered)
        }
    }

    /// El respaldo trajo el negocio: este equipo ya tiene uno.
    private func entrar() {
        PersistenceController.decision = .crear
        persistencia.revisarTrasCompartir()
    }

    private var confirmar: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Crear el negocio en este dispositivo")
                .font(.title2.bold())
            Text("El Apple ID de iCloud que está activo en este dispositivo será el dueño de los datos. Las demás personas entran solo si tú las invitas.")
            if PersistenceController.usarICloud {
                Text("¿Ya usas la app en otro equipo con este mismo Apple ID? No lo crees otra vez: espera un momento y el negocio aparece solo.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            LabeledContent("Estado de iCloud", value: persistencia.textoEstadoCuenta)
            LabeledContent("Cuenta", value: persistencia.nombreCuenta ?? "Sin nombre")
            if persistencia.modoLocal {
                Text("Ahora mismo iCloud no está disponible. El negocio se guarda en este dispositivo y se puede compartir cuando la cuenta esté lista.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Sí, crear el negocio aquí") {
                persistencia.confirmarCreacionLocal()
            }
            .buttonStyle(.borderedProminent)
            .efectoPuntero()
            Button("Volver") { paso = .elegir }
                .buttonStyle(.borderless)
        }
    }

    private var unirme: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Unirme a un negocio existente")
                .font(.title2.bold())
            Text("Pide al dueño que te invite desde Ajustes → Usuarios. Cuando te llegue el enlace (Mensajes, Mail o el botón Compartir), ábrelo en este dispositivo. El sistema te pregunta si aceptas y la app entra a ese negocio.")
            Text("Esta opción no crea un negocio nuevo. Si creas uno aquí, este dispositivo tendría su propio negocio aparte.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Ya abrí el enlace") {
                persistencia.revisarTrasCompartir()
            }
            .buttonStyle(.borderedProminent)
            .efectoPuntero()
            .disabled(!PersistenceController.usarICloud)
            Button("Volver") {
                PersistenceController.decision = .pendiente
                paso = .elegir
            }
            .buttonStyle(.borderless)
        }
    }

    private func opcion(titulo: String, detalle: String, icono: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icono).font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(titulo).font(.headline)
                Text(detalle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.tarjeta))
    }
}

struct PrimerosPasos: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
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
        // Personas y respaldo solo los puede hacer el admin.
        let administro = Perfiles.administra(ctx: ctx)
        let lista = pasos.filter { administro || !["personas", "respaldo"].contains($0.id) }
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
        hayCompras = ((try? repo.contar(Compra.fetchRequest())) ?? 0) > 0
        hayVentas = ((try? repo.contar(Venta.fetchRequest())) ?? 0) > 0
    }
}
