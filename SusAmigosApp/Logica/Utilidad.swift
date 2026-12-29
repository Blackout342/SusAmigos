//
//  Utilidad.swift
//  Utilidad del mes con costo promedio por kilo (no se rastrea cada cuarto).
//  costo de lo vendido = kilos vendidos × costo promedio por kilo de lo comprado
//

import Foundation
import CoreData

enum GrupoCarne: String, CaseIterable {
    case res, puerco, otro
    var titulo: String {
        switch self { case .res: "Res"; case .puerco: "Puerco"; case .otro: "Otros" }
    }
    func incluye(_ p: Producto) -> Bool {
        switch self {
        case .res: p == .cuartoRes || p == .kilosRes
        case .puerco: p == .puerco
        case .otro: p == .otro
        }
    }
    static func de(_ p: Producto) -> GrupoCarne { p == .puerco ? .puerco : p == .otro ? .otro : .res }
}

struct ResumenUtilidad {
    struct PorGrupo {
        var kilosVendidos: Decimal = 0
        var ventas: Decimal = 0
        var costoKg: Decimal = 0
        var costo: Decimal { (kilosVendidos * costoKg).redondeado }
        var margen: Decimal { ventas - costo }
        var precioPromedio: Decimal { kilosVendidos > 0 ? (ventas / kilosVendidos).redondeado : 0 }
    }
    var grupos: [GrupoCarne: PorGrupo] = [:]
    var gastos: [CategoriaGasto: Decimal] = [:]
    var cuartosVendidos = 0
    var notas = 0
    var sinCosto: [GrupoCarne] = []

    var ventas: Decimal { grupos.values.reduce(Decimal(0)) { $0 + $1.ventas } }
    var costo: Decimal { grupos.values.reduce(Decimal(0)) { $0 + $1.costo } }
    var margenBruto: Decimal { ventas - costo }
    var totalGastos: Decimal { gastos.values.reduce(Decimal(0)) { $0 + $1 } }
    var utilidad: Decimal { margenBruto - totalGastos }
}

enum Calculos {
    /// Costo promedio por kilo de todo lo comprado hasta `hasta` (no canceladas).
    static func costoPromedioKg(_ grupo: GrupoCarne, hasta: Date, ctx: NSManagedObjectContext) -> Decimal {
        let r = Linea.fetchRequest()
        r.predicate = NSPredicate(format: "compra != nil AND compra.estado != 'cancelada' AND compra.fecha < %@", hasta as NSDate)
        var kilos: Decimal = 0
        var importe: Decimal = 0
        for l in (try? ctx.fetch(r)) ?? [] where grupo.incluye(l.productoTipo) && l.vigente {
            kilos += l.kilos.valor
            importe += l.importe.valor
        }
        return kilos > 0 ? (importe / kilos).redondeado : 0
    }

    static func utilidad(mes: Date, ctx: NSManagedObjectContext) -> ResumenUtilidad {
        let cal = Calendar.current
        let inicio = cal.inicioDeMes(mes)
        let fin = cal.finDeMes(mes)
        var res = ResumenUtilidad()

        let rv = Venta.fetchRequest()
        rv.predicate = NSPredicate(format: "estado != 'cancelada' AND fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        let ventas = (try? ctx.fetch(rv)) ?? []
        res.notas = ventas.count

        for g in GrupoCarne.allCases {
            var pg = ResumenUtilidad.PorGrupo()
            pg.costoKg = costoPromedioKg(g, hasta: fin, ctx: ctx)
            res.grupos[g] = pg
        }
        for v in ventas {
            for l in v.lineasArray {
                let g = GrupoCarne.de(l.productoTipo)
                res.grupos[g]?.kilosVendidos += l.kilos.valor
                res.grupos[g]?.ventas += l.importe.valor
                if l.productoTipo == .cuartoRes { res.cuartosVendidos += Int(l.cuartos) }
            }
        }
        for g in GrupoCarne.allCases where (res.grupos[g]?.kilosVendidos ?? 0) > 0 && (res.grupos[g]?.costoKg ?? 0) == 0 {
            res.sinCosto.append(g)
        }

        let rg = Gasto.fetchRequest()
        rg.predicate = NSPredicate(format: "estado != 'cancelada' AND fecha >= %@ AND fecha < %@", inicio as NSDate, fin as NSDate)
        for gasto in (try? ctx.fetch(rg)) ?? [] {
            let c = CategoriaGasto(rawValue: gasto.categoria ?? "") ?? .otro
            res.gastos[c, default: 0] += gasto.monto.valor
        }
        return res
    }
}

extension Calculos {
    /// Cuartos en existencia = comprados − vendidos (sin canceladas).
    static func existenciaCuartos(ctx: NSManagedObjectContext) -> Int {
        let r = Linea.fetchRequest()
        r.predicate = NSPredicate(format: "producto == 'cuartoRes'")
        var total = 0
        for l in (try? ctx.fetch(r)) ?? [] where l.vigente {
            if let c = l.compra, c.estado != Estado.cancelada { total += Int(l.cuartos) }
            if let v = l.venta, v.estado != Estado.cancelada { total -= Int(l.cuartos) }
        }
        return total
    }
}

/// Contacto del desarrollador y fecha de la política.
enum ContactoLegal {
    static let correo = "jhernandezgonzalez253@gmail.com"
    static let telefono = "4444332914"
    static let desarrollador = "José Antonio Hernández González"
    /// Si cambias esta fecha o el correo, actualiza también docs/privacidad.md.
    static let actualizacion = "29 de diciembre de 2026"
}

/// Política de la app. La copia para App Store Connect está en docs/privacidad.md.
enum PoliticaApp {
    static let apartados: [(titulo: String, texto: String)] = [
        ("Qué no hace la app",
         "Sus Amigos no tiene servidores propios. No usa analíticas, publicidad ni rastreo. \(ContactoLegal.desarrollador), desarrollador de la app, no recibe los datos del negocio y no puede verlos."),
        ("Dónde viven los datos",
         "Los datos viven en el dispositivo y, cuando iCloud está activo, en el iCloud privado del Apple ID del dueño del negocio (CloudKit). Solo se comparten con las personas que el dueño invita. Apple los protege según su propia política de privacidad."),
        ("Preguntar",
         "El asistente Preguntar usa el modelo de Apple dentro de este dispositivo. Las preguntas no salen del equipo."),
        ("Siri",
         "Los atajos que leen o anotan datos del negocio solo responden con el dispositivo desbloqueado."),
        ("Permisos",
         "Face ID o Touch ID: para entrar sin volver a escribir el PIN, después de haberlo usado una vez en ese equipo. Fotos: para la foto de perfil y la foto del contacto. Notificaciones: para el aviso del cierre del día, y solo si la persona lo enciende."),
        ("PIN",
         "La app no guarda el PIN, solo una huella cifrada para comprobarlo. Esa huella no se incluye en los respaldos: al restaurar en otro equipo, cada persona crea su PIN."),
        ("Respaldos",
         "Los archivos JSON, CSV y PDF los genera quien usa la app, y esa persona decide con quién compartirlos. La copia automática se guarda en el equipo y en la carpeta que esa persona elija, por ejemplo en su iCloud Drive. Esos archivos se pueden leer sin PIN: guárdalos en un lugar de confianza o protégelos con un código en Ajustes → Respaldo."),
        ("Cómo borrar todo",
         "Borra la app. En el dispositivo del dueño, ve a Configuración → [Apple ID] → iCloud → Administrar almacenamiento → Sus Amigos → Eliminar datos. Si eres invitado, el dueño te quita el acceso en Ajustes → Usuarios → Invitaciones."),
        ("Contacto",
         "Correo: \(ContactoLegal.correo). Teléfono: \(ContactoLegal.telefono). Última actualización: \(ContactoLegal.actualizacion).")
    ]
}
