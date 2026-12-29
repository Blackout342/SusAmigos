//
//  CubiertaPrivada.swift
//  Tapa las cifras cuando la app sale de la pantalla: el selector de apps guarda una foto de lo último que se vio.
//  Va en su propia ventana para cubrir también las hojas abiertas. En Mac no hace falta.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum CubiertaPrivada {
    #if os(iOS)
    private static var ventanas: [ObjectIdentifier: UIWindow] = [:]

    static func poner() {
        // En la pantalla del PIN no hay cifras. Así tampoco estorba a Face ID.
        guard !Sesion.shared.bloqueado || PersistenceController.shared.enDemo else { return }
        for case let escena as UIWindowScene in UIApplication.shared.connectedScenes where escena.activationState != .foregroundActive {
            let clave = ObjectIdentifier(escena)
            guard ventanas[clave] == nil else { continue }
            let v = UIWindow(windowScene: escena)
            v.windowLevel = .alert + 1
            v.rootViewController = UIHostingController(rootView: TapaPrivada())
            v.isHidden = false
            ventanas[clave] = v
        }
    }

    static func quitar() {
        for v in ventanas.values { v.isHidden = true }
        ventanas = [:]
    }
    #else
    static func poner() {}
    static func quitar() {}
    #endif
}

private struct TapaPrivada: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
            Text("Sus Amigos").font(.title2.bold())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.fondoApp)
        .ignoresSafeArea()
    }
}
