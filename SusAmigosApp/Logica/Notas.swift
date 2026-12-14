//
//  Notas.swift
//  Lógica compartida de ventas y compras (renglones, folios, totales).
//

import Foundation
import CoreData

enum Producto: String, CaseIterable, Identifiable {
    case cuartoRes, kilosRes, puerco, otro
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .cuartoRes: "Cuarto de res"
        case .kilosRes: "Res suelta (kg)"
        case .puerco: "Puerco (kg)"
        case .otro: "Otro (kg)"
        }
    }
    /// Solo los cuartos llevan conteo de cuartos.
    var usaCuartos: Bool { self == .cuartoRes }
}

/// Renglón editable en el formulario (antes de guardarse en Core Data).
struct RenglonBorrador: Identifiable, Equatable {
    var id = UUID()
    var producto: Producto = .cuartoRes
    var cuartos: Int = 1
    var kilos: Decimal = 0
    var precioKilo: Decimal = 0
    /// Para "Otro": qué se vendió (cabrito, borrego…).
    var nombreOtro: String = ""
    var importe: Decimal { kilos * precioKilo }

    var nombreMostrado: String {
        let n = nombreOtro.trimmingCharacters(in: .whitespaces)
        return producto == .otro ? (n.isEmpty ? "Otro" : n.primeraMayuscula) : producto.titulo
    }
    /// Lo que se guarda en Linea.producto ("otro:Cabrito" para lo que no es res ni puerco).
    var productoGuardado: String {
        producto == .otro ? "otro:" + nombreOtro.trimmingCharacters(in: .whitespaces) : producto.rawValue
    }

    var descripcion: String {
        let kg = kilos.formatted(.number.precision(.fractionLength(0...2)))
        if producto.usaCuartos { return "\(cuartosTexto(cuartos)) de res · \(kg) kg × \(precioKilo.dinero)" }
        if producto == .otro { return "\(nombreMostrado) · \(kg) kg × \(precioKilo.dinero)" }
        return "\(producto.titulo) · \(kg) kg × \(precioKilo.dinero)"
    }
}

extension Linea {
    var productoTipo: Producto {
        if (producto ?? "").hasPrefix("otro") { return .otro }
        return Producto(rawValue: producto ?? "") ?? .cuartoRes
    }
    /// Nombre de lo "otro" (cabrito…), vacío si es res o puerco.
    var nombreOtro: String {
        guard let p = producto, p.hasPrefix("otro:") else { return "" }
        return String(p.dropFirst(5))
    }
    var nombreProducto: String { borrador.nombreMostrado }

    var borrador: RenglonBorrador {
        RenglonBorrador(producto: productoTipo, cuartos: Int(cuartos),
                        kilos: kilos.valor, precioKilo: precioKilo.valor, nombreOtro: nombreOtro)
    }
}

/// Folios con letra por equipo (A-15, B-15): así dos teléfonos sin internet nunca sacan el mismo folio.
/// Se guarda en el mismo número: A-15 = 1,000,015 · B-15 = 2,000,015. Los folios viejos (sin letra) se ven igual que antes.
enum Folios {
    static let bloque: Int64 = 1_000_000
    static let clave = "serieFolio"
    static let letras = (65...90).map { String(UnicodeScalar(UInt8($0))) }   // A…Z

    /// Letra de este equipo. La primera vez se toma la inicial del usuario (se cambia en Ajustes).
    static var serie: String {
        get {
            if let s = UserDefaults.standard.string(forKey: clave), letras.contains(s) { return s }
            let inicial = String(UsuarioActual.nombre.folding(options: .diacriticInsensitive, locale: nil).uppercased().prefix(1))
            let s = letras.contains(inicial) ? inicial : "A"
            UserDefaults.standard.set(s, forKey: clave)
            return s
        }
        set { UserDefaults.standard.set(newValue, forKey: clave) }
    }

    static func base(_ letra: String) -> Int64 {
        Int64((letras.firstIndex(of: letra) ?? 0) + 1) * bloque
    }

    /// Siguiente folio de ESTE equipo para ventas o compras.
    static func siguiente(_ entidad: String, ctx: NSManagedObjectContext, letra: String? = nil) -> Int64 {
        let b = base(letra ?? serie)
        let r = NSFetchRequest<NSDictionary>(entityName: entidad)
        r.resultType = .dictionaryResultType
        r.predicate = NSPredicate(format: "folio > %lld AND folio < %lld", b, b + bloque)
        let exp = NSExpressionDescription()
        exp.name = "max"
        exp.expression = NSExpression(forFunction: "max:", arguments: [NSExpression(forKeyPath: "folio")])
        exp.expressionResultType = .integer64AttributeType
        r.propertiesToFetch = [exp]
        let resultado = try? ctx.fetch(r).first
        let maximo = (resultado?["max"] as? NSNumber)?.int64Value ?? 0
        return max(maximo, b) + 1
    }

    /// 1000015 → "A-15"; 15 → "15".
    static func texto(_ folio: Int64) -> String {
        guard folio > bloque else { return "\(folio)" }
        let i = Int(folio / bloque) - 1
        guard letras.indices.contains(i) else { return "\(folio)" }
        return "\(letras[i])-\(folio % bloque)"
    }

    /// Todos los números que pueden corresponder a lo que escribe la persona ("15", "a-15", "A15").
    static func candidatos(_ texto: String) -> [Int64] {
        let t = texto.uppercased().filter { $0.isLetter || $0.isNumber }
        let num = Int64(t.filter(\.isNumber)) ?? 0
        guard num > 0 else { return [] }
        if let l = t.first(where: \.isLetter), letras.contains(String(l)) { return [base(String(l)) + num] }
        return [num] + letras.map { base($0) + num }
    }
}

extension Venta { var folioTexto: String { Folios.texto(folio) } }
extension Compra { var folioTexto: String { Folios.texto(folio) } }
extension Bitacora { var folioTexto: String { Folios.texto(folio) } }

func resumenRenglones(_ r: [RenglonBorrador]) -> String {
    r.map(\.descripcion).joined(separator: "; ")
}

// MARK: - Sumas simples (con ciclos para que el compilador no se trabe)

extension Array where Element == Linea {
    var cuartosRes: Int {
        var t = 0
        for l in self where l.productoTipo == .cuartoRes { t += Int(l.cuartos) }
        return t
    }
    var kilosTotal: Decimal {
        var t: Decimal = 0
        for l in self { t += l.kilos.valor }
        return t
    }
}

extension Venta {
    var lineasArray: [Linea] { Array((lineas as? Set<Linea>) ?? []) }
}

extension Compra {
    var lineasArray: [Linea] { Array((lineas as? Set<Linea>) ?? []) }
}

extension Contacto {
    /// Último precio por kilo que se le manejó a este cliente/proveedor para ese producto.
    func ultimoPrecio(_ p: Producto) -> Decimal? {
        var mejor: (Date, Decimal)?
        func revisar(_ fecha: Date?, _ estado: String?, _ lineas: [Linea]) {
            guard estado != Estado.cancelada, let f = fecha else { return }
            if let m = mejor, m.0 >= f { return }
            if let l = lineas.first(where: { $0.productoTipo == p && $0.precioKilo.valor > 0 }) {
                mejor = (f, l.precioKilo.valor)
            }
        }
        for v in (ventas as? Set<Venta>) ?? [] { revisar(v.fecha, v.estado, v.lineasArray) }
        for c in (compras as? Set<Compra>) ?? [] { revisar(c.fecha, c.estado, c.lineasArray) }
        return mejor?.1
    }
}
