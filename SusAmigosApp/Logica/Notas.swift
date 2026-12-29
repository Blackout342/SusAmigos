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
    /// Redondeado a centavos: el total siempre es la suma exacta de lo que se ve.
    var importe: Decimal { (kilos * precioKilo).redondeado }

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

    /// Letra de este equipo. Queda anotada en la base; si otro ya la tiene, se toma una libre.
    /// Si dos equipos eligieron la misma sin internet, al sincronizar la conserva el primero y el otro cambia solo.
    static func letraDeEsteEquipo(ctx: NSManagedObjectContext, id: UUID = Dispositivo.id,
                                  nombre: String = Dispositivo.etiqueta, preferida: String? = nil) -> String {
        let equipos = (try? ctx.fetch(Equipo.fetchRequest())) ?? []
        let otros = equipos.filter { $0.id != id }
        let ocupadas = Set(otros.compactMap(\.letra))
        if let mio = equipos.first(where: { $0.id == id }) {
            if let l = mio.letra, letras.contains(l), !otros.contains(where: { $0.letra == l && vaPrimero($0, que: mio) }) {
                return l
            }
            let nueva = libre(desde: mio.letra ?? "A", ocupadas: ocupadas, ctx: ctx)
            mio.letra = nueva
            return nueva
        }
        // Un equipo que ya venía numerando conserva su letra, si nadie más la tiene.
        let previa = preferida ?? UserDefaults.standard.string(forKey: clave)
        let elegida: String
        if let previa, letras.contains(previa), !ocupadas.contains(previa) {
            elegida = previa
        } else {
            elegida = libre(desde: sugerida(id), ocupadas: ocupadas, ctx: ctx)
        }
        let e = Equipo(context: ctx)
        PersistenceController.shared.asignar(e)
        e.id = id
        e.nombre = nombre
        e.letra = elegida
        e.creadoEn = .now
        return elegida
    }

    /// Letras que ya usan los demás equipos.
    static func ocupadas(ctx: NSManagedObjectContext) -> Set<String> {
        let equipos = (try? ctx.fetch(Equipo.fetchRequest())) ?? []
        return Set(equipos.filter { $0.id != Dispositivo.id }.compactMap(\.letra))
    }

    /// Cambia la letra desde Ajustes. No acepta una que ya tenga otro equipo.
    static func cambiar(a letra: String, ctx: NSManagedObjectContext) {
        guard letras.contains(letra), !ocupadas(ctx: ctx).contains(letra) else { return }
        _ = letraDeEsteEquipo(ctx: ctx)
        ((try? ctx.fetch(Equipo.fetchRequest())) ?? []).first { $0.id == Dispositivo.id }?.letra = letra
        Guardado.intentar(ctx)
    }

    /// El teléfono usa la inicial de la persona. iPad y Mac parten de su propio identificador,
    /// para no chocar con el teléfono de la misma persona aunque todavía no sincronicen.
    private static func sugerida(_ id: UUID) -> String {
        let inicial = String(UsuarioActual.nombre.folding(options: .diacriticInsensitive, locale: nil).uppercased().prefix(1))
        if Plataforma.esTelefono, letras.contains(inicial) { return inicial }
        let suma = id.uuidString.utf8.reduce(0) { $0 + Int($1) }
        let letra = letras[suma % letras.count]
        return letra == inicial ? letras[(suma + 1) % letras.count] : letra
    }

    /// Primera letra sin dueño y sin folios, empezando por `desde`.
    private static func libre(desde: String, ocupadas: Set<String>, ctx: NSManagedObjectContext) -> String {
        let inicio = letras.firstIndex(of: desde) ?? 0
        let orden = letras.indices.map { letras[(inicio + $0) % letras.count] }
        return orden.first { !ocupadas.contains($0) && !tieneFolios($0, ctx: ctx) }
            ?? orden.first { !ocupadas.contains($0) } ?? desde
    }

    private static func tieneFolios(_ letra: String, ctx: NSManagedObjectContext) -> Bool {
        let b = base(letra)
        return ["Venta", "Compra"].contains { entidad in
            let r = NSFetchRequest<NSManagedObject>(entityName: entidad)
            r.predicate = NSPredicate(format: "folio > %lld AND folio < %lld", b, b + bloque)
            r.fetchLimit = 1
            return ((try? ctx.count(for: r)) ?? 0) > 0
        }
    }

    private static func vaPrimero(_ a: Equipo, que b: Equipo) -> Bool {
        let fa = a.creadoEn ?? .distantPast, fb = b.creadoEn ?? .distantPast
        return fa == fb ? (a.id?.uuidString ?? "") < (b.id?.uuidString ?? "") : fa < fb
    }

    static func base(_ letra: String) -> Int64 {
        Int64((letras.firstIndex(of: letra) ?? 0) + 1) * bloque
    }

    /// Siguiente folio de ESTE equipo para ventas o compras.
    static func siguiente(_ entidad: String, ctx: NSManagedObjectContext, letra: String? = nil) -> Int64 {
        let b = base(letra ?? letraDeEsteEquipo(ctx: ctx))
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
    /// Solo los renglones vigentes de la nota.
    var lineasArray: [Linea] { Renglones.vigentes((lineas as? Set<Linea>) ?? [], revision: revision, total: total.valor) }
}

extension Compra {
    /// Solo los renglones vigentes de la nota.
    var lineasArray: [Linea] { Renglones.vigentes((lineas as? Set<Linea>) ?? [], revision: revision, total: total.valor) }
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
