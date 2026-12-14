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
    }
}
