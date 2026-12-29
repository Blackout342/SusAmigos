//
//  BaseNoAbreView.swift
//  La base no abrió. No se deja capturar: lo que se escribiera aquí no quedaría guardado.
//

import SwiftUI

struct BaseNoAbreView: View {
    let motivo: String
    @State private var persistencia = PersistenceController.shared

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 52)).foregroundStyle(.orange)
            Text("No se pudo abrir el negocio").font(.title.bold())
            Text("Tus datos no se borraron. Por seguridad no se puede capturar hasta que abra bien. Revisa que el equipo tenga espacio libre y vuelve a intentarlo.")
                .foregroundStyle(.secondary)
            Button { Task { await persistencia.reabrir() } } label: {
                Label("Reintentar", systemImage: "arrow.clockwise").frame(maxWidth: 260)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            if let url = Respaldo.ultimo {
                ShareLink(item: url) {
                    Label("Compartir el último respaldo", systemImage: "square.and.arrow.up").frame(maxWidth: 260)
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
            Text("Detalle: \(motivo)")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
