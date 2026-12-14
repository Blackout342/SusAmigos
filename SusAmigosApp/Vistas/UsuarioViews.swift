//
//  UsuarioViews.swift
//  Quién usa el dispositivo, nombre del negocio, iCloud y compartir.
//

import SwiftUI
import CoreData
import CloudKit
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Avatar de usuario: foto o iniciales con su color.
struct AvatarUsuario: View {
    @ObservedObject var usuario: Usuario
    var tam: CGFloat = 32

    var body: some View {
        Avatar(foto: usuario.foto, nombre: usuario.nombre ?? "", tam: tam, color: ColorPerfil.de(usuario.color))
    }
}

enum ColorPerfil {
    static func de(_ nombre: String?) -> Color {
        switch nombre {
        case "green": .green
        case "orange": .orange
        case "pink": .pink
        case "purple": .purple
        case "teal": .teal
        case "red": .red
        case "indigo": .indigo
        default: .blue
        }
    }
}

/// Crear o editar un perfil de usuario.
struct PerfilFormView: View {
    let usuario: Usuario?
    var alGuardar: (Usuario) -> Void = { _ in }
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var nombre = ""
    @State private var puesto = ""
    @State private var telefono = ""
    @State private var color = "blue"
    @State private var foto: Data?
    @State private var fotoItem: PhotosPickerItem?
    @State private var pin = ""
    @State private var pin2 = ""
    @State private var confirmarReset = false

    private var limpio: String { nombre.trimmingCharacters(in: .whitespaces) }
    private var pinOK: Bool { usuario != nil || (PIN.valido(pin) && pin == pin2) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        Avatar(foto: foto, nombre: nombre, tam: 84, color: ColorPerfil.de(color))
                        VStack(alignment: .leading, spacing: 8) {
                            PhotosPicker(selection: $fotoItem, matching: .images) {
                                Label(foto == nil ? "Agregar foto" : "Cambiar foto", systemImage: "camera")
                            }
                            if foto != nil {
                                Button("Quitar foto", role: .destructive) { foto = nil }.font(.caption)
                            }
                            HStack(spacing: 6) {
                                ForEach(Perfiles.colores, id: \.self) { c in
                                    Circle().fill(ColorPerfil.de(c))
                                        .frame(width: 18, height: 18)
                                        .overlay(Circle().strokeBorder(.primary, lineWidth: color == c ? 2 : 0))
                                        .onTapGesture { color = c }
                                }
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }
                Section("Datos") {
                    TextField("Nombre *", text: $nombre)
                    TextField("Puesto (ej. Dueño, Cajera, Repartidor)", text: $puesto)
                    TextField("Teléfono", text: $telefono)
                }
                if usuario == nil {
                    Section {
                        SecureField("PIN (4 números)", text: $pin)
                        SecureField("Confirmar PIN", text: $pin2)
                    } header: {
                        Text("PIN para entrar")
                    } footer: {
                        if !pin2.isEmpty && pin != pin2 { Text("Los PIN no coinciden").foregroundStyle(.red) }
                        else { Text("Se pide cada vez que se abre la app o se bloquea.") }
                    }
                } else if let u = usuario, Perfiles.idActual != u.id {
                    Section {
                        Button("Restablecer su PIN a \(PIN.porDefecto)") { confirmarReset = true }
                    } footer: {
                        Text("Para cuando se le olvida. Queda registrado en la bitácora; pídele que lo cambie al entrar.")
                    }
                    .confirmationDialog("¿Restablecer el PIN de \(u.nombre ?? "")?", isPresented: $confirmarReset) {
                        Button("Restablecer a \(PIN.porDefecto)", role: .destructive) {
                            PIN.asignar(PIN.porDefecto, a: u)
                            Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: u.id,
                                            detalle: "Restableció el PIN de \(u.nombre ?? "")")
                            try? repo.guardar()
                        }
                    }
                }
                if let u = usuario, Perfiles.idActual != u.id {
                    Section {
                        Button("Desactivar perfil", role: .destructive) {
                            u.activo = false
                            Registro.anotar(ctx, accion: "canceló", entidad: "Usuario", referencia: u.id,
                                            detalle: "Desactivó el perfil de \(u.nombre ?? "")")
                            try? repo.guardar()
                            dismiss()
                        }
                    } footer: {
                        Text("Ya no aparece para elegir. Su historial se conserva.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(usuario == nil ? "Nuevo perfil" : "Editar perfil")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar).disabled(limpio.isEmpty || nombreRepetido || !pinOK)
                }
            }
            .onAppear {
                guard let u = usuario else { return }
                nombre = u.nombre ?? ""; puesto = u.puesto ?? ""; telefono = u.telefono ?? ""
                color = u.color ?? "blue"; foto = u.foto
            }
            .onChange(of: fotoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        foto = Imagenes.comprimir(data, maximo: 400)
                    }
                }
            }
        }
        .tamanoMac(420, 440)
    }

    /// Dos perfiles con el mismo nombre confundirían la bitácora.
    private var nombreRepetido: Bool {
        Perfiles.todos(ctx: ctx).contains { $0.nombre?.lowercased() == limpio.lowercased() && $0 != usuario }
    }

    private func guardar() {
        let u: Usuario
        if let existente = usuario {
            u = existente
            if existente.nombre != limpio {
                Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: u.id,
                                detalle: "Perfil: \(existente.nombre ?? "") → \(limpio)")
            }
        } else {
            u = Perfiles.crear(nombre: limpio, ctx: ctx)
            PIN.asignar(pin, a: u)
            Registro.anotar(ctx, accion: "creó", entidad: "Usuario", referencia: u.id, detalle: "Perfil de \(limpio)")
        }
        u.nombre = limpio
        u.puesto = puesto
        u.telefono = telefono
        u.color = color
        u.foto = foto
        try? repo.guardar()
        if Perfiles.idActual == u.id { Perfiles.usar(u) }
        alGuardar(u)
        dismiss()
    }
}

/// Lo que se comparte con ShareLink: la invitación de iCloud al negocio completo.
struct NegocioCompartible: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { _ in
            // El ShareLink de Ajustes no se muestra si iCloud está apagado; esto evita el contenedor si igual se pide.
            guard PersistenceController.usarICloud else {
                throw NSError(domain: "Negocio", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "iCloud desactivado"
                ])
            }
            let contenedor = CKContainer(identifier: PersistenceController.containerID)
            return .prepareShare(container: contenedor, allowedSharingOptions: .standard) {
                try await PersistenceController.shared.compartirEmpresa()
            }
        }
    }
}
