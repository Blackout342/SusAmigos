//
//  ContentView.swift
//  Navegación: barra lateral en iPad/Mac (ancho regular) y rueda en iPhone o Split View angosto.
//

import SwiftUI
import CoreData
#if canImport(UIKit)
import UIKit
#endif

struct ContentView: View {
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @Environment(\.horizontalSizeClass) private var claseHorizontal
    @Environment(\.scenePhase) private var fase
    @State private var persistencia = PersistenceController.shared
    @Bindable private var nav = Navegacion.shared

    /// iPad y Mac a pantalla ancha. En Split View angosto (compact) se queda la rueda.
    private var esRegular: Bool { claseHorizontal != .compact }

    /// Orden de la barra lateral. Contactos abre clientes; proveedores sigue en la misma lista.
    private let barra: [Seccion] = [
        .inicio, .ventas, .compras, .gastos, .deudas, .caja, .inventario,
        .clientes, .proveedores, .reportes, .preguntar, .bitacora, .ajustes
    ]

    var body: some View {
        Group {
            // Primero se abre el store, luego se elige el negocio y al final se pide el PIN.
            if !persistencia.listo && !persistencia.enDemo {
                EsperaArranque()
            } else if persistencia.necesitaEleccion {
                EleccionNegocio()
            } else if Sesion.shared.bloqueado && !persistencia.enDemo {
                AccesoView { Sesion.desbloquear() }
                    .id(usuarioID)
                    .transition(.opacity)
            } else {
                principal
            }
        }
        .animation(.easeInOut(duration: 0.2), value: Sesion.shared.bloqueado)
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 640)
        #endif
        .onChange(of: fase) { _, nueva in
            switch nueva {
            case .active: Sesion.volvio()
            case .inactive, .background: Sesion.salio()
            @unknown default: break
            }
        }
        .onChange(of: persistencia.listo) { _, listo in
            guard listo, !persistencia.enDemo else { return }
            prepararArranque()
            Respaldo.automatico(ctx: persistencia.contextoActivo)
            if !persistencia.modoLocal { Sincronizacion.shared.iniciar() }
        }
        .task {
            // Si el store ya estaba listo al aparecer la vista, onChange no dispara.
            guard persistencia.listo, !persistencia.enDemo else { return }
            prepararArranque()
        }
        .background { atajosTeclado }
    }

    private var principal: some View {
        VStack(spacing: 0) {
            if persistencia.enDemo {
                HStack {
                    Text("DEMO").font(.caption.bold())
                    Spacer()
                    Button("Salir") { persistencia.salirDeDemostracion() }
                        .font(.caption.bold())
                        .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(.vertical, 4)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(.orange)
            } else if persistencia.modoLocal {
                Text("Sin conexión a iCloud, los cambios se guardan en este dispositivo")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(Color.orange.opacity(0.18))
            }
            if esRegular {
                columna
            } else {
                PrincipalConRueda()
            }
        }
        // El PIN de fábrica abre la sesión, pero no se puede seguir usándolo.
        .sheet(isPresented: Binding(
            get: { Sesion.shared.debeCambiarPIN && !persistencia.enDemo },
            set: { _ in }
        )) {
            if let usuario = Perfiles.actual(ctx: persistencia.contextoActivo) {
                CambiarPINView(usuario: usuario, obligatorio: true)
            }
        }
    }

    /// Barra lateral + detalle. La sección es la misma que usa la rueda.
    private var columna: some View {
        NavigationSplitView {
            List(selection: Binding(
                get: { nav.seccion },
                set: { if let s = $0 { nav.seccion = s } }
            )) {
                ForEach(barra) { s in
                    Label(tituloBarra(s), systemImage: s.icono)
                        .tag(s)
                }
            }
            .navigationTitle("Sus Amigos")
        } detail: {
            nav.seccion.vista
        }
    }

    /// Perfil heredado y PIN de fábrica, cuando el store real ya está abierto.
    private func prepararArranque() {
        let contexto = persistencia.contextoActivo
        Perfiles.migrarNombreViejo(ctx: contexto)
        PIN.asignarPorDefecto(ctx: contexto)
    }

    private func tituloBarra(_ s: Seccion) -> String {
        if s == .clientes { return "Contactos" }
        return s.titulo
    }

    /// ⌘N venta, ⌘⇧N compra, ⌘F buscar, ⌘R reportes. Sirven en iPad con teclado y en Mac.
    private var atajosTeclado: some View {
        Group {
            Button("Nueva venta") {
                nav.seccion = .ventas
                nav.abrirNuevaVenta = true
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Nueva compra") {
                nav.seccion = .compras
                nav.abrirNuevaCompra = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Buscar") {
                let conBusqueda: Set<Seccion> = [.ventas, .clientes, .proveedores, .bitacora]
                if !conBusqueda.contains(nav.seccion) { nav.seccion = .ventas }
                nav.buscarPendiente = true
            }
            .keyboardShortcut("f", modifiers: .command)
            Button("Reportes") { nav.seccion = .reportes }
                .keyboardShortcut("r", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Espera a que abra el store. A los 8 s ofrece la demostración para no quedarse en blanco.
private struct EsperaArranque: View {
    @State private var persistencia = PersistenceController.shared
    @State private var tarda = false

    var body: some View {
        VStack(spacing: 16) {
            ProgressView("Abriendo el negocio…")
            if tarda {
                Text("Está tardando más de lo normal")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                BotonModoDemostracion()
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(8))
            guard !persistencia.listo, !persistencia.enDemo else { return }
            tarda = true
        }
    }
}

#Preview {
    ContentView().environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
}
