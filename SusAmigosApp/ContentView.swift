//
//  ContentView.swift
//  Navegación principal: barra lateral en Mac, pestañas en iPhone.
//

import SwiftUI
import CoreData
#if canImport(UIKit)
import UIKit
#endif

struct ContentView: View {
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.scenePhase) private var fase

    var body: some View {
        Group {
            // Bloqueado: no se dibuja nada de la app (ni la barra de herramientas).
            if Sesion.shared.bloqueado {
                AccesoView { Sesion.desbloquear() }
                    .id(usuarioID)
                    .transition(.opacity)
            } else {
                principal
            }
        }
        .animation(.easeInOut(duration: 0.2), value: Sesion.shared.bloqueado)
        #if os(macOS)
        // Ventana mínima: las hojas (nueva venta, cobro…) caben completas con sus botones.
        .frame(minWidth: 860, minHeight: 640)
        #endif
        .onChange(of: fase) { _, nueva in
            switch nueva {
            case .active: Sesion.volvio()
            case .inactive, .background: Sesion.salio()
            @unknown default: break
            }
        }
        .onAppear {
            Perfiles.migrarNombreViejo(ctx: ctx)
            PIN.asignarPorDefecto(ctx: ctx)
        }
    }

    @ViewBuilder
    private var principal: some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            PrincipalConRueda()
        } else {
            pestanas
        }
        #else
        pestanas
        #endif
    }

    private var pestanas: some View {
        @Bindable var nav = Navegacion.shared
        return TabView(selection: $nav.seccion) {
            Tab(Seccion.inicio.titulo, systemImage: Seccion.inicio.icono, value: Seccion.inicio) { Seccion.inicio.vista }
            Tab(Seccion.preguntar.titulo, systemImage: Seccion.preguntar.icono, value: Seccion.preguntar) { Seccion.preguntar.vista }
            TabSection("Día a día") {
                Tab(Seccion.ventas.titulo, systemImage: Seccion.ventas.icono, value: Seccion.ventas) { Seccion.ventas.vista }
                Tab(Seccion.compras.titulo, systemImage: Seccion.compras.icono, value: Seccion.compras) { Seccion.compras.vista }
                Tab(Seccion.caja.titulo, systemImage: Seccion.caja.icono, value: Seccion.caja) { Seccion.caja.vista }
                Tab(Seccion.gastos.titulo, systemImage: Seccion.gastos.icono, value: Seccion.gastos) { Seccion.gastos.vista }
            }
            TabSection("Cuentas") {
                Tab(Seccion.clientes.titulo, systemImage: Seccion.clientes.icono, value: Seccion.clientes) { Seccion.clientes.vista }
                Tab(Seccion.proveedores.titulo, systemImage: Seccion.proveedores.icono, value: Seccion.proveedores) { Seccion.proveedores.vista }
                Tab(Seccion.deudas.titulo, systemImage: Seccion.deudas.icono, value: Seccion.deudas) { Seccion.deudas.vista }
            }
            TabSection("Control") {
                Tab(Seccion.inventario.titulo, systemImage: Seccion.inventario.icono, value: Seccion.inventario) { Seccion.inventario.vista }
                Tab(Seccion.reportes.titulo, systemImage: Seccion.reportes.icono, value: Seccion.reportes) { Seccion.reportes.vista }
                Tab(Seccion.bitacora.titulo, systemImage: Seccion.bitacora.icono, value: Seccion.bitacora) { Seccion.bitacora.vista }
                Tab(Seccion.ajustes.titulo, systemImage: Seccion.ajustes.icono, value: Seccion.ajustes) { Seccion.ajustes.vista }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// Pantalla temporal para secciones que aún no construimos.
struct Pendiente: View {
    let titulo: String
    var body: some View {
        NavigationStack {
            ContentUnavailableView(titulo, systemImage: "hammer",
                                   description: Text("Próximamente"))
                .navigationTitle(titulo)
        }
    }
}

#Preview {
    ContentView().environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
}
