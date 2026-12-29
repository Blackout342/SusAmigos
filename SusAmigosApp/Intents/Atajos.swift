//
//  Atajos.swift
//  Frases en español para que Siri reconozca la app por su nombre.
//

import AppIntents

struct AtajosSusAmigos: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SaldoClienteIntent(),
            phrases: ["¿Cuánto me debe \(\.$cliente) en \(.applicationName)?"],
            shortTitle: "Saldo de cliente",
            systemImageName: "person.crop.circle"
        )
        AppShortcut(
            intent: VentasHoyIntent(),
            phrases: ["Ventas de hoy en \(.applicationName)"],
            shortTitle: "Ventas de hoy",
            systemImageName: "cart"
        )
        AppShortcut(
            intent: NuevaVentaIntent(),
            phrases: ["Nueva venta en \(.applicationName)"],
            shortTitle: "Nueva venta",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: RegistrarGastoIntent(),
            phrases: ["Registra un gasto en \(.applicationName)"],
            shortTitle: "Registrar gasto",
            systemImageName: "fuelpump"
        )
        AppShortcut(
            intent: DeudasProveedoresIntent(),
            phrases: ["¿A quién le debo en \(.applicationName)?"],
            shortTitle: "Deudas a proveedores",
            systemImageName: "truck.box"
        )
        AppShortcut(
            intent: AbrirSeccionIntent(),
            phrases: ["Abre \(\.$seccion) en \(.applicationName)"],
            shortTitle: "Abrir sección",
            systemImageName: "square.grid.2x2"
        )
        AppShortcut(
            intent: AbrirManualIntent(),
            phrases: ["Abre el manual en \(.applicationName)"],
            shortTitle: "Abrir manual",
            systemImageName: "book"
        )
    }
}

/// Abre el manual sin leer datos del negocio, también desde la pantalla del PIN.
struct AbrirManualIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir manual de Sus Amigos"
    static var description = IntentDescription("Abre el manual de uso.")
    static var openAppWhenRun = true
    static var shortcutTileColor: ShortcutTileColor = .blue

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run {
            Navegacion.shared.temaManual = nil
            Navegacion.shared.abrirManual = true
        }
        return .result(dialog: "Abriendo el manual.")
    }
}
