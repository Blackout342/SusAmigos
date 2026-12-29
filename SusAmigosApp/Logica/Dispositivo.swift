//
//  Dispositivo.swift
//  Identifica este equipo y deja su nombre en cada movimiento.
//  El nombre vive en este aparato (UserDefaults). En el registro se copia la etiqueta,
//  para que los demás equipos vean "iPad mostrador (iPad Air)" aunque ellos se llamen distinto.
//

import CoreData
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import SystemConfiguration
#endif

enum Dispositivo {
    /// Identificador de esta instalación. Se crea una vez y no cambia aunque renombres el equipo.
    static var id: UUID {
        let clave = "idDispositivo"
        if let texto = UserDefaults.standard.string(forKey: clave), let guardado = UUID(uuidString: texto) {
            return guardado
        }
        let nuevo = UUID()
        UserDefaults.standard.set(nuevo.uuidString, forKey: clave)
        return nuevo
    }

    /// Nombre que le puso la persona. Vacío significa "usa la sugerencia".
    static var nombre: String {
        let puesto = UserDefaults.standard.string(forKey: "nombreDispositivo")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return puesto.isEmpty ? sugerencia : puesto
    }

    /// Lo que se propone si todavía no hay nombre: el del Mac, o "iPad de Juan" en el teléfono y la tablet.
    static var sugerencia: String {
        #if os(macOS)
        nombreEquipo
        #else
        "\(modelo) de \(UsuarioActual.nombre)"
        #endif
    }

    /// Nombre legible del hardware, por ejemplo "iPad Air" o "MacBook Pro".
    static var modelo: String { modeloLegible(codigoMaquina) }

    /// Texto que se guarda en el movimiento: "iPad mostrador (iPad Air)".
    /// La primera vez también deja guardado el id de este equipo.
    static var etiqueta: String {
        _ = id
        return "\(nombre) (\(modelo))"
    }

    /// Lo que se muestra cuando el registro viejo no trae dispositivo.
    static func visible(_ guardado: String?) -> String {
        let limpio = guardado?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return limpio.isEmpty ? "—" : limpio
    }

    /// Equipos que aparecen en el historial, sin cargar cada registro. "—" son los viejos, sin dispositivo.
    static func usados(ctx: NSManagedObjectContext) -> [String] {
        let nombres = Set(distintos("dispositivo", ctx: ctx).map { visible($0) })
        return nombres.filter { $0 != "—" }.sorted() + (nombres.contains("—") ? ["—"] : [])
    }

    /// Valores distintos de un campo de la bitácora.
    static func distintos(_ campo: String, ctx: NSManagedObjectContext) -> [String?] {
        let r = NSFetchRequest<NSDictionary>(entityName: "Bitacora")
        r.resultType = .dictionaryResultType
        r.propertiesToFetch = [campo]
        r.returnsDistinctResults = true
        return ((try? ctx.fetch(r)) ?? []).map { $0[campo] as? String }
    }

    /// El filtro "Todos" deja pasar todo. Cualquier otro compara con lo visible (el viejo cuenta como "—").
    static func coincide(_ guardado: String?, filtro: String) -> Bool {
        filtro == "Todos" || visible(guardado) == filtro
    }

    /// "Registrada por Juan · iPad mostrador · 14 dic 15:42".
    static func frase(verbo: String, quien: String?, cuando: Date?, donde: String?) -> String {
        let persona = (quien?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? quien! : "—"
        let momento = cuando.map { fechaCorta($0) } ?? "—"
        if verbo.hasPrefix("Editad") {
            return "\(verbo) por \(persona) desde \(visible(donde)) · \(momento)"
        }
        return "\(verbo) por \(persona) · \(visible(donde)) · \(momento)"
    }

    private static func fechaCorta(_ fecha: Date) -> String {
        fecha.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "es_MX")))
    }

    // MARK: Código de la máquina

    private static var codigoMaquina: String {
        #if os(macOS)
        var tamano = 0
        sysctlbyname("hw.model", nil, &tamano, nil, 0)
        guard tamano > 1 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: tamano)
        sysctlbyname("hw.model", &buffer, &tamano, nil, 0)
        return String(cString: buffer)
        #else
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        #endif
    }

    #if os(macOS)
    /// Nombre que el usuario le puso a la Mac en Ajustes del Sistema. Funciona dentro del sandbox.
    private static var nombreEquipo: String {
        guard let ref = SCDynamicStoreCopyComputerName(nil, nil) else { return "Mac" }
        let nombre = ref as String
        return nombre.isEmpty ? "Mac" : nombre
    }
    #endif

    private static func modeloLegible(_ codigo: String) -> String {
        if let conocido = modelos[codigo] { return conocido }
        #if os(macOS)
        if codigo.hasPrefix("MacBookAir") { return "MacBook Air" }
        if codigo.hasPrefix("MacBookPro") { return "MacBook Pro" }
        if codigo.hasPrefix("Macmini") { return "Mac mini" }
        if codigo.hasPrefix("MacPro") { return "Mac Pro" }
        if codigo.hasPrefix("iMac") { return "iMac" }
        if codigo.hasPrefix("Mac") { return "Mac" }
        return codigo.isEmpty ? "Mac" : codigo
        #else
        // El simulador reporta arm64 o x86_64, no el modelo del teléfono.
        if codigo == "arm64" || codigo == "x86_64" || codigo == "i386" {
            return UIDevice.current.model
        }
        return UIDevice.current.model
        #endif
    }

    /// iPhone 12 en adelante, iPad de 9.ª generación en adelante, Air, mini y Pro.
    /// Si el código no está, se usa el nombre genérico del sistema.
    private static let modelos: [String: String] = [
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE (3.ª gen.)",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,5": "iPhone 16e",
        "iPad12,1": "iPad (9.ª gen.)", "iPad12,2": "iPad (9.ª gen.)",
        "iPad13,18": "iPad (10.ª gen.)", "iPad13,19": "iPad (10.ª gen.)",
        "iPad15,7": "iPad (11.ª gen.)", "iPad15,8": "iPad (11.ª gen.)",
        "iPad13,1": "iPad Air", "iPad13,2": "iPad Air",
        "iPad13,16": "iPad Air", "iPad13,17": "iPad Air",
        "iPad14,8": "iPad Air", "iPad14,9": "iPad Air",
        "iPad14,10": "iPad Air", "iPad14,11": "iPad Air",
        "iPad15,3": "iPad Air", "iPad15,4": "iPad Air",
        "iPad15,5": "iPad Air", "iPad15,6": "iPad Air",
        "iPad14,1": "iPad mini", "iPad14,2": "iPad mini",
        "iPad16,1": "iPad mini", "iPad16,2": "iPad mini",
        "iPad13,4": "iPad Pro", "iPad13,5": "iPad Pro", "iPad13,6": "iPad Pro", "iPad13,7": "iPad Pro",
        "iPad13,8": "iPad Pro", "iPad13,9": "iPad Pro", "iPad13,10": "iPad Pro", "iPad13,11": "iPad Pro",
        "iPad14,3": "iPad Pro", "iPad14,4": "iPad Pro",
        "iPad14,5": "iPad Pro", "iPad14,6": "iPad Pro",
        "iPad16,3": "iPad Pro", "iPad16,4": "iPad Pro",
        "iPad16,5": "iPad Pro", "iPad16,6": "iPad Pro",
        "iPad17,1": "iPad Pro", "iPad17,2": "iPad Pro",
        "iPad17,3": "iPad Pro", "iPad17,4": "iPad Pro",
        "MacBookAir10,1": "MacBook Air",
        "Mac14,2": "MacBook Air", "Mac14,15": "MacBook Air",
        "Mac15,12": "MacBook Air", "Mac15,13": "MacBook Air",
        "Mac16,12": "MacBook Air", "Mac16,13": "MacBook Air",
        "MacBookPro17,1": "MacBook Pro",
        "MacBookPro18,1": "MacBook Pro", "MacBookPro18,2": "MacBook Pro",
        "MacBookPro18,3": "MacBook Pro", "MacBookPro18,4": "MacBook Pro",
        "Mac14,5": "MacBook Pro", "Mac14,6": "MacBook Pro", "Mac14,7": "MacBook Pro",
        "Mac14,9": "MacBook Pro", "Mac14,10": "MacBook Pro",
        "Mac15,3": "MacBook Pro", "Mac15,6": "MacBook Pro", "Mac15,7": "MacBook Pro",
        "Mac15,8": "MacBook Pro", "Mac15,9": "MacBook Pro", "Mac15,10": "MacBook Pro", "Mac15,11": "MacBook Pro",
        "Mac16,1": "MacBook Pro", "Mac16,5": "MacBook Pro", "Mac16,6": "MacBook Pro",
        "Mac16,7": "MacBook Pro", "Mac16,8": "MacBook Pro",
        "iMac21,1": "iMac", "iMac21,2": "iMac",
        "Mac15,4": "iMac", "Mac15,5": "iMac",
        "Mac16,2": "iMac", "Mac16,3": "iMac",
        "Macmini9,1": "Mac mini",
        "Mac14,3": "Mac mini", "Mac14,12": "Mac mini",
        "Mac16,10": "Mac mini", "Mac16,11": "Mac mini",
        "Mac13,1": "Mac Studio", "Mac13,2": "Mac Studio",
        "Mac14,13": "Mac Studio", "Mac14,14": "Mac Studio",
        "Mac15,14": "Mac Studio", "Mac16,9": "Mac Studio",
        "MacPro7,1": "Mac Pro", "Mac14,8": "Mac Pro",
    ]
}

extension Venta {
    /// Se llama al crear la nota. Copia la etiqueta de este equipo.
    func marcarCreadoAqui() { creadoEnDispositivo = Dispositivo.etiqueta }
    /// Se llama al editar o cancelar.
    func marcarEditadoAqui() { modificadoEnDispositivo = Dispositivo.etiqueta }
}

extension Compra {
    func marcarCreadoAqui() { creadoEnDispositivo = Dispositivo.etiqueta }
    func marcarEditadoAqui() { modificadoEnDispositivo = Dispositivo.etiqueta }
}

extension Gasto {
    func marcarCreadoAqui() { creadoEnDispositivo = Dispositivo.etiqueta }
    func marcarEditadoAqui() { modificadoEnDispositivo = Dispositivo.etiqueta }
}

extension Abono {
    func marcarCreadoAqui() { creadoEnDispositivo = Dispositivo.etiqueta }
    func marcarEditadoAqui() { modificadoEnDispositivo = Dispositivo.etiqueta }
}

/// Campo para ponerle nombre a este equipo. El mismo dato en el primer arranque y en Ajustes.
struct CampoNombreDispositivo: View {
    @AppStorage("nombreDispositivo") private var nombre = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nombre de este dispositivo")
                .font(.subheadline.weight(.semibold))
            TextField("iPad mostrador", text: $nombre)
                .textFieldStyle(.roundedBorder)
            Text("Ejemplos: iPad mostrador, Mac oficina, iPhone papá.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                 ? "Si lo dejas vacío se usa \(Dispositivo.sugerencia)."
                 : "En los registros se verá como \(Dispositivo.etiqueta).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Ajustes → Este dispositivo. El nombre se puede cambiar cuando quieras.
struct DispositivoAjustes: View {
    var body: some View {
        Form {
            Section {
                CampoNombreDispositivo()
            }
            LabeledContent("Modelo", value: Dispositivo.modelo)
        }
        .navigationTitle("Este dispositivo")
        .tituloCompacto()
    }
}

/// Pie de un detalle: quién lo registró, desde qué equipo y cuándo. Si se editó, una segunda línea.
struct PieDispositivo: View {
    var creadoPor: String?
    var creadoEn: Date?
    var creadoEnDispositivo: String?
    var modificadoPor: String?
    var modificadoEn: Date?
    var modificadoEnDispositivo: String?
    /// "Registrada" en notas; "Registrado" en gastos y abonos.
    var femenino = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Dispositivo.frase(verbo: femenino ? "Registrada" : "Registrado",
                                   quien: creadoPor, cuando: creadoEn, donde: creadoEnDispositivo))
            if modificadoEn != nil {
                Text(Dispositivo.frase(verbo: femenino ? "Editada" : "Editado",
                                       quien: modificadoPor, cuando: modificadoEn, donde: modificadoEnDispositivo))
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
