//
//  SusAmigosAppApp.swift
//  SusAmigosApp
//

import SwiftUI
import CoreData
import CloudKit

@main
struct SusAmigosAppApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .task {
                    Respaldo.automatico(ctx: persistenceController.container.viewContext)
                    Sincronizacion.shared.iniciar()
                    AvisoCierre.shared.iniciar()
                }
                .modifier(AplicarPreferencias())
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        #endif
    }
}

/// Recibe las invitaciones de iCloud ("te compartieron el negocio").
enum Invitaciones {
    static func aceptar(_ metadata: CKShare.Metadata) {
        Task { try? await PersistenceController.shared.aceptar(metadata) }
    }
}

#if canImport(UIKit)
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Invitaciones.aceptar(cloudKitShareMetadata)
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Invitaciones.aceptar(metadata)
        }
    }
}
#else
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Invitaciones.aceptar(metadata)
    }
}
#endif
