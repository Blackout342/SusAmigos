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
    @State private var avisoError = AvisoError.shared

    /// iPad y Mac a pantalla ancha. En Split View angosto (compact) se queda la rueda.
    private var esRegular: Bool { claseHorizontal != .compact }

    /// Orden de la barra lateral.
    private let barra: [Seccion] = [
        .inicio, .ventas, .compras, .gastos, .deudas, .caja, .inventario,
        .clientes, .proveedores, .reportes, .preguntar, .bitacora, .ajustes
    ]

    var body: some View {
        Group {
            // Primero se abre el store, luego se elige el negocio y al final se pide el PIN.
            if persistencia.cambiandoBase {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let falla = persistencia.fallaApertura, !persistencia.enDemo {
                BaseNoAbreView(motivo: falla)
            } else if !persistencia.listo && !persistencia.enDemo {
                EsperaArranque()
            } else if persistencia.necesitaEleccion {
                EleccionNegocio()
            } else if !persistencia.negociosSeparados.isEmpty && !persistencia.enDemo {
                NegociosSeparadosView(negocios: persistencia.negociosSeparados)
            } else if Sesion.shared.bloqueado && !persistencia.enDemo {
                AccesoView { Sesion.desbloquear() }
                    .id(usuarioID)
                    .transition(.opacity)
            } else {
                principal
            }
        }
        .sheet(isPresented: $nav.abrirManual, onDismiss: { nav.temaManual = nil }) {
            ManualView(temaInicial: nav.temaManual)
        }
        .animation(.easeInOut(duration: 0.2), value: Sesion.shared.bloqueado)
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 640)
        #endif
        .onChange(of: fase) { _, nueva in
            switch nueva {
            case .active:
                CubiertaPrivada.quitar()
                Sesion.volvio()
                Task { await persistencia.revisarICloud() }
            case .inactive:
                CubiertaPrivada.poner()
                Sesion.salio()
            case .background:
                CubiertaPrivada.poner()
                Sesion.salio()
                RespaldoAutomatico.shared.alSalir()
            @unknown default: break
            }
        }
        .onChange(of: persistencia.listo) { _, listo in
            guard listo, !persistencia.enDemo else { return }
            prepararArranque()
        }
        .task {
            // Si el store ya estaba listo al aparecer la vista, onChange no dispara.
            guard persistencia.listo, !persistencia.enDemo else { return }
            prepararArranque()
        }
        .background { atajosTeclado }
        .overlay(alignment: .top) { BannerAviso() }
        .alert("No se pudo guardar", isPresented: Binding(
            get: { avisoError.texto != nil }, set: { if !$0 { avisoError.texto = nil } }
        )) {
            Button("Aceptar") { avisoError.texto = nil }
        } message: { Text("No se hizo el cambio. Inténtalo otra vez.\n\n\(avisoError.texto ?? "")") }
    }

    private var principal: some View {
        Group {
            if esRegular { columna } else { PrincipalConRueda() }
        }
        // Abajo en iPad y Mac: arriba tapaba el contenido debajo de la barra de herramientas.
        .safeAreaInset(edge: esRegular ? .bottom : .top, spacing: 0) { franja }
    }

    /// Demostración, o el estado de iCloud cuando hay algo que decir.
    @ViewBuilder
    private var franja: some View {
        Group {
            if persistencia.enDemo {
                HStack {
                    Text("DEMO").font(.caption.bold())
                    Spacer()
                    Button("Salir") { Task { await persistencia.salirDeDemostracion() } }
                        .font(.caption.bold())
                        .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(.vertical, 4)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(.orange)
            } else if persistencia.puedeReconectar {
                Button { Task { await persistencia.reabrir() } } label: {
                    Label("iCloud ya está disponible. Toca para conectar", systemImage: "icloud")
                        .font(.footnote.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .background(Color.blue.opacity(0.18))
            } else if persistencia.modoLocal && PersistenceController.usarICloud {
                Text("Sin cuenta de iCloud: los cambios se guardan solo en este equipo")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(Color.orange.opacity(0.18))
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
                    Label(s.titulo, systemImage: s.icono)
                        .tag(s)
                }
            }
            .navigationTitle("Sus Amigos")
        } detail: {
            nav.seccion.vista
        }
    }

    /// Copia del día y ajustes a datos viejos, cuando el store real ya está abierto.
    private func prepararArranque() {
        let contexto = persistencia.contextoActivo
        // Primero la copia; después cualquier ajuste a datos viejos.
        RespaldoAutomatico.shared.iniciar()
        RefrescoSaldos.shared.iniciar()
        Respaldo.limpiarTemporales()
        Integridad.shared.programar()
        if !persistencia.modoLocal { Sincronizacion.shared.iniciar() }
        Perfiles.migrarNombreViejo(ctx: contexto)
        Perfiles.asignarDuenoUnico(ctx: contexto)
        PagosNota.migrarSiHaceFalta(ctx: contexto)
        DatosTicket.migrar(ctx: contexto, empresa: persistencia.empresaActual())
        #if DEBUG
        Pruebas.correrAlAbrir()
        #endif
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
