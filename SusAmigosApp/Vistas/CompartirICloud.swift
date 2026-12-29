//
//  CompartirICloud.swift
//  Invitar, ver participantes y quitar acceso sobre el CKShare de la Empresa.
//  iOS usa UICloudSharingController. macOS usa NSSharingService.
//

import SwiftUI
import CloudKit
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

/// Sección Usuarios: el dueño invita y quita; quien entra por invitación solo ve quién compartió.
struct UsuariosNubeView: View {
    @State private var persistencia = PersistenceController.shared
    @State private var share: CKShare?
    @State private var mostrarInvitar = false
    @State private var mensaje: String?

    private var soyDueno: Bool {
        guard !persistencia.esInvitado else { return false }
        if let rol = share?.currentUserParticipant?.role { return rol == .owner }
        return true
    }

    private var nombreDueno: String {
        share?.owner.userIdentity.nameComponents?.formatted() ?? "el dueño"
    }

    var body: some View {
        Form {
            if !PersistenceController.usarICloud {
                Section {
                    Text("iCloud está apagado en esta versión")
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await invitar() }
                    } label: {
                        Label("Invitar", systemImage: "person.badge.plus")
                    }
                    .disabled(true)
                }
            } else if persistencia.esInvitado {
                Section {
                    Label("Compartido por \(nombreDueno)", systemImage: "person.2.fill")
                } footer: {
                    Text("Este dispositivo usa el negocio que te invitaron. Quien lo creó administra las invitaciones.")
                }
            } else if soyDueno {
                Section {
                    Button {
                        Task { await invitar() }
                    } label: {
                        Label("Invitar", systemImage: "person.badge.plus")
                    }
                    .efectoPuntero()
                    .disabled(persistencia.modoLocal || persistencia.enDemo)
                } footer: {
                    Text("La invitación abre el controlador de iCloud. Los demás entran con su Apple ID.")
                }
                if let share {
                    Section("Participantes") {
                        ForEach(Array(share.participants.enumerated()), id: \.offset) { _, p in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(nombre(p))
                                    Text(p.role == .owner ? "Dueño" : "Participante")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if p.role != .owner {
                                    Button("Quitar", role: .destructive) {
                                        Task { await quitar(p) }
                                    }
                                    .efectoPuntero()
                                }
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Usuarios")
        .task {
            guard PersistenceController.usarICloud else { return }
            share = persistencia.shareActual()
        }
        .sheet(isPresented: $mostrarInvitar, onDismiss: { share = persistencia.shareActual() }) {
            if let share, let container = persistencia.ckContainer {
                HojaCompartir(share: share, container: container)
            }
        }
        .alert("iCloud", isPresented: Binding(get: { mensaje != nil }, set: { if !$0 { mensaje = nil } })) {
            Button("Aceptar") { mensaje = nil }
        } message: {
            Text(mensaje ?? "")
        }
    }

    private func nombre(_ p: CKShare.Participant) -> String {
        p.userIdentity.nameComponents?.formatted() ?? "Participante"
    }

    private func invitar() async {
        guard persistencia.ckContainer != nil else {
            mensaje = "iCloud desactivado"
            return
        }
        do {
            share = try await persistencia.compartirEmpresa()
            mostrarInvitar = true
        } catch {
            mensaje = error.localizedDescription
        }
    }

    private func quitar(_ participante: CKShare.Participant) async {
        do {
            try await persistencia.quitarParticipante(participante)
            share = persistencia.shareActual()
        } catch {
            mensaje = error.localizedDescription
        }
    }
}

struct HojaCompartir: View {
    let share: CKShare
    let container: CKContainer

    var body: some View {
        #if os(iOS)
        ControlCompartirIOS(share: share, container: container)
            .ignoresSafeArea()
        #else
        ControlCompartirMac(share: share)
        #endif
    }
}

#if os(iOS)
/// UICloudSharingController: invitar, ver gente y quitar acceso con la interfaz del sistema.
struct ControlCompartirIOS: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controlador = UICloudSharingController(share: share, container: container)
        controlador.availablePermissions = [.allowReadWrite, .allowPrivate]
        controlador.delegate = context.coordinator
        return controlador
    }

    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinador { Coordinador() }

    final class Coordinador: NSObject, UICloudSharingControllerDelegate {
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            AvisoError.shared.texto = Sincronizacion.mensaje(error)
        }

        func itemTitle(for csc: UICloudSharingController) -> String? {
            PersistenceController.shared.nombreVisible
        }
    }
}
#else
/// NSSharingService de iCloud para invitar desde el Mac.
struct ControlCompartirMac: View {
    let share: CKShare
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProgressView("Abriendo la invitación…")
            .padding(40)
            .onAppear {
                guard let container = PersistenceController.shared.ckContainer else {
                    dismiss()
                    return
                }
                let proveedor = NSItemProvider()
                proveedor.registerCloudKitShare(share, container: container)
                let servicio = NSSharingService(named: .cloudSharing)
                servicio?.delegate = DelegadoNube.shared
                servicio?.perform(withItems: [proveedor])
                dismiss()
            }
    }
}

/// El servicio de compartir exige un delegado que siga vivo mientras se muestra el panel.
final class DelegadoNube: NSObject, NSCloudSharingServiceDelegate {
    static let shared = DelegadoNube()

    func options(for service: NSSharingService, share provider: NSItemProvider) -> NSSharingService.CloudKitOptions {
        [.allowPrivate, .allowReadWrite]
    }

    func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any]) -> NSWindow? {
        NSApp.keyWindow
    }
}
#endif
