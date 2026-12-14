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

    @State private var persistencia = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Al cambiar de store (local, iCloud o demo) las listas se rearman con ese contexto.
                .id(ObjectIdentifier(persistencia.contextoActivo))
                .environment(\.managedObjectContext, persistencia.contextoActivo)
                .environment(\.repositorio, CoreDataRepositorio())
                .task {
                    AvisoCierre.shared.iniciar()
                }
                .modifier(AplicarPreferencias())
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        #endif
    }
}

#if canImport(UIKit)
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        // Sin capability no se acepta el share: no se crea CKContainer.
        guard PersistenceController.usarICloud else { return }
        PersistenceController.shared.recibirInvitacion(cloudKitShareMetadata)
    }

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
        guard PersistenceController.usarICloud else { return }
        PersistenceController.shared.recibirInvitacion(cloudKitShareMetadata)
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata, PersistenceController.usarICloud {
            PersistenceController.shared.recibirInvitacion(metadata)
        }
    }
}
#else
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        guard PersistenceController.usarICloud else { return }
        PersistenceController.shared.recibirInvitacion(metadata)
    }
}
#endif
