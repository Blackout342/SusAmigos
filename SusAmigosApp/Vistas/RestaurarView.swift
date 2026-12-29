//
//  RestaurarView.swift
//  Un solo camino para restaurar: elegir archivo, pedir el código si está protegido, enseñar qué trae y confirmar.
//

import CoreData
import SwiftUI
import UniformTypeIdentifiers

struct BotonRestaurar: View {
    var titulo = "Restaurar desde un respaldo…"
    /// Un archivo ya elegido (la última copia de este equipo). nil: se abre el selector.
    var archivo: URL? = nil
    var alTerminar: () -> Void = {}
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }

    @State private var importando = false
    @State private var data: Data?
    @State private var nombre = ""
    @State private var codigo = ""
    @State private var pedirCodigo = false
    @State private var contenido: Respaldo.Contenido?
    @State private var mensaje: String?
    @State private var terminado = false

    var body: some View {
        Button {
            if let archivo { abrir(archivo) } else { importando = true }
        } label: { Label(titulo, systemImage: "arrow.counterclockwise") }
        .fileImporter(isPresented: $importando, allowedContentTypes: [.json]) { r in
            switch r {
            case .success(let url): abrir(url)
            case .failure(let e): mensaje = e.localizedDescription
            }
        }
        .alert("Respaldo protegido", isPresented: $pedirCodigo) {
            TextField("Código de recuperación", text: $codigo)
            Button("Abrir") { despues { revisar(codigo: CofreRespaldo.limpiar(codigo)) } }
            Button("Cancelar", role: .cancel) { limpiar() }
        } message: {
            Text("Escribe las 24 letras y números que se anotaron al proteger los respaldos. Los guiones no importan.")
        }
        .alert("¿Restaurar este respaldo?", isPresented: Binding(get: { contenido != nil }, set: { if !$0 { contenido = nil } })) {
            if let c = contenido, c.nuevos > 0 {
                Button("Agregar \(c.nuevos) registros") { despues(restaurar) }
            }
            Button("Volver", role: .cancel) { limpiar() }
        } message: { Text(texto) }
        .alert("Respaldo", isPresented: Binding(get: { mensaje != nil }, set: { if !$0 { mensaje = nil } })) {
            Button("Aceptar") { if terminado { terminado = false; alTerminar() } }
        } message: { Text(mensaje ?? "") }
    }

    /// Una alerta no puede abrir otra mientras se cierra.
    private func despues(_ accion: @escaping () -> Void) {
        Task { try? await Task.sleep(for: .milliseconds(500)); accion() }
    }

    private func limpiar() { data = nil; codigo = "" }

    private var texto: String {
        guard let c = contenido else { return "" }
        let ventas = (Decimal(string: c.ventas, locale: Locale(identifier: "en_US_POSIX")) ?? 0).dinero
        let origen = [c.negocio, c.fecha?.corta ?? "", "ventas por \(ventas)", "formato \(c.version)"].filter { !$0.isEmpty }.joined(separator: " · ")
        guard c.nuevos > 0 else { return "\(origen)\n\nTodo lo de este archivo ya está aquí. No hay nada que agregar." }
        var t = "\(origen)\n\nSe agregan \(c.nuevos) registros que faltan. Los \(c.existentes) que ya están no cambian: restaurar no deshace ediciones ni cancelaciones."
        if c.distintos > 0 { t += "\n\n\(c.distintos) ya están aquí con otros datos: se queda lo de este equipo." }
        if PersistenceController.usarICloud, !PersistenceController.shared.modoLocal {
            t += "\n\nHazlo en un solo equipo. A los demás les llega por iCloud."
        }
        return t
    }

    private func abrir(_ url: URL) {
        do {
            let acceso = url.startAccessingSecurityScopedResource()
            defer { if acceso { url.stopAccessingSecurityScopedResource() } }
            data = try Data(contentsOf: url)
            nombre = url.lastPathComponent
            despues { revisar(codigo: CofreRespaldo.codigo) }
        } catch { mensaje = "No se pudo leer el respaldo: \(error.localizedDescription)" }
    }

    /// Primero se enseña qué trae el archivo; nada cambia hasta confirmar.
    private func revisar(codigo c: String?) {
        guard let data else { return }
        do {
            contenido = try Respaldo.revisar(data, codigo: c, ctx: ctx)
            codigo = c ?? ""
        } catch ErrorRespaldo.necesitaCodigo {
            pedirCodigo = true
        } catch ErrorRespaldo.codigoIncorrecto where codigo.isEmpty {
            pedirCodigo = true   // el código de este equipo es de otro respaldo
        } catch {
            mensaje = error.localizedDescription
            limpiar()
        }
    }

    private func restaurar() {
        guard let data else { return }
        do {
            try Respaldo.copiaPrevia(ctx: ctx)
            let r = try Respaldo.restaurar(data, codigo: codigo.isEmpty ? nil : codigo, ctx: ctx)
            Registro.anotar(ctx, accion: "creó", entidad: "Respaldo", referencia: nil,
                            detalle: "Restauró \(r.nuevos) registros desde \(nombre)")
            Guardado.intentar(ctx)
            terminado = true
            mensaje = "Listo: se agregaron \(r.nuevos) registros. \(r.existentes) ya existían."
        } catch {
            mensaje = "No se pudo restaurar: \(error.localizedDescription)"
        }
        limpiar()
    }
}

/// Protege los respaldos con un código. Se activa solo cuando la persona demuestra que lo anotó.
struct ProteccionRespaldo: View {
    @State private var activo = CofreRespaldo.codigo != nil
    @State private var nuevo: String?
    @State private var prueba = ""
    @State private var viendo: String?
    @State private var quitar = false
    @State private var error: String?

    var body: some View {
        Section {
            if activo {
                Label("Respaldos protegidos con código", systemImage: "lock.shield.fill").foregroundStyle(.green)
                if let viendo {
                    Text(CofreRespaldo.legible(viendo)).font(.body.monospaced()).textSelection(.enabled)
                } else {
                    Button("Ver el código") {
                        Task { if await Biometria.confirmarDueno(para: "Ver el código de recuperación").ok { viendo = CofreRespaldo.codigo } }
                    }
                }
                Button("Dejar de proteger", role: .destructive) { quitar = true }
            } else if let nuevo {
                Text(CofreRespaldo.legible(nuevo)).font(.body.monospaced().bold()).textSelection(.enabled)
                Text("Anótalo en papel y guárdalo fuera de este equipo. Sin él, nadie puede abrir los respaldos: ni tú ni nosotros.")
                    .font(.callout)
                TextField("Escribe aquí el código que anotaste", text: $prueba)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                Button("Ya lo anoté, proteger") { activar(nuevo) }
                    .disabled(CofreRespaldo.limpiar(prueba) != nuevo)
                Button("Cancelar", role: .cancel) { self.nuevo = nil; prueba = "" }
            } else {
                Button { nuevo = CofreRespaldo.nuevoCodigo() } label: {
                    Label("Proteger los respaldos con un código…", systemImage: "lock.shield")
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        } header: { Text("Protección") } footer: {
            Text(activo
                 ? "Los respaldos nuevos salen cifrados. Para restaurar en otro equipo se pide el código. Los respaldos de antes siguen sin protección: bórralos cuando ya no los necesites."
                 : "Sin protección, cualquiera que abra el archivo puede ver clientes, deudas y ventas.")
        }
        .confirmationDialog("¿Dejar de proteger los respaldos?", isPresented: $quitar) {
            Button("Dejar de proteger", role: .destructive) { CofreRespaldo.quitar(); activo = false; viendo = nil }
        } message: { Text("Los respaldos nuevos se podrán leer sin código. Los que ya están protegidos lo seguirán pidiendo: no tires el papel.") }
    }

    private func activar(_ codigo: String) {
        do {
            try CofreRespaldo.guardar(codigo)
            guard CofreRespaldo.codigo == codigo else { throw ErrorRespaldo.danado }
            activo = true; nuevo = nil; prueba = ""; error = nil
            RespaldoAutomatico.shared.hacer()
        } catch { self.error = "No se pudo proteger: \(error.localizedDescription)" }
    }
}
