//
//  Formato.swift
//  Utilidades para dinero, fechas y estados.
//

import Foundation
import CoreData

nonisolated enum Estado {
    static let activa = "activa"
    static let editada = "editada"
    static let cancelada = "cancelada"
}

nonisolated enum TipoContacto: String, CaseIterable, Identifiable {
    case cliente, proveedor
    var id: String { rawValue }
    var titulo: String { self == .cliente ? "Cliente" : "Proveedor" }
    var plural: String { self == .cliente ? "Clientes" : "Proveedores" }
}

extension Decimal {
    nonisolated var dinero: String {
        formatted(.currency(code: "MXN").locale(Locale(identifier: "es_MX")))
    }

    /// Kilos con un decimal como máximo: "12.5 kg".
    nonisolated var kg: String { "\(formatted(.number.precision(.fractionLength(0...1)))) kg" }
}

extension Optional where Wrapped == NSDecimalNumber {
    var valor: Decimal { self?.decimalValue ?? 0 }
}

extension Date {
    var corta: String { formatted(date: .abbreviated, time: .shortened) }
}

nonisolated enum FormaPago: String, CaseIterable, Identifiable {
    case efectivo, tarjeta, transferencia, cheque, otro
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .efectivo: "Efectivo"
        case .tarjeta: "Tarjeta"
        case .transferencia: "Transferencia"
        case .cheque: "Cheque"
        case .otro: "Otro"
        }
    }
    var icono: String {
        switch self {
        case .efectivo: "banknote"
        case .tarjeta: "creditcard"
        case .transferencia: "arrow.left.arrow.right"
        case .cheque: "doc.text"
        case .otro: "ellipsis.circle"
        }
    }

    /// Un registro viejo, o uno sin valor, se lee como efectivo.
    static func leer(_ raw: String?) -> FormaPago { FormaPago(rawValue: raw ?? "") ?? .efectivo }
}

enum CategoriaGasto: String, CaseIterable, Identifiable {
    case diesel, luz, gas, comida, arreglos, otro
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .diesel: "Diésel"
        case .luz: "Luz"
        case .gas: "Gas"
        case .comida: "Comida"
        case .arreglos: "Arreglos"
        case .otro: "Otro"
        }
    }
    var icono: String {
        switch self {
        case .diesel: "fuelpump.fill"
        case .luz: "bolt.fill"
        case .gas: "flame.fill"
        case .comida: "fork.knife"
        case .arreglos: "wrench.and.screwdriver.fill"
        case .otro: "tag.fill"
        }
    }
}

extension Decimal {
    /// Para pasar a gráficas.
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}

extension Calendar {
    func inicioDeMes(_ fecha: Date) -> Date {
        date(from: dateComponents([.year, .month], from: fecha)) ?? fecha
    }
    func finDeMes(_ fecha: Date) -> Date {
        date(byAdding: .month, value: 1, to: inicioDeMes(fecha)) ?? fecha
    }
}

/// Predicados por rango de fechas (para no cargar todo el historial en memoria).
enum Rango {
    static func dia(_ d: Date, campo: String = "fecha") -> NSPredicate {
        let cal = Calendar.current
        let inicio = cal.startOfDay(for: d)
        let fin = cal.date(byAdding: .day, value: 1, to: inicio) ?? d
        return NSPredicate(format: "%K >= %@ AND %K < %@", campo, inicio as NSDate, campo, fin as NSDate)
    }
    static func desde(_ d: Date, campo: String = "fecha") -> NSPredicate {
        NSPredicate(format: "%K >= %@", campo, d as NSDate)
    }
    static func meses(_ mes: Date, anteriores: Int = 0, campo: String = "fecha") -> NSPredicate {
        let cal = Calendar.current
        let inicio = cal.date(byAdding: .month, value: -anteriores, to: cal.inicioDeMes(mes)) ?? mes
        let fin = cal.finDeMes(mes)
        return NSPredicate(format: "%K >= %@ AND %K < %@", campo, inicio as NSDate, campo, fin as NSDate)
    }

    /// Lunes a las 00:00 de la semana de `d`. La semana siempre corre de lunes a domingo.
    static func inicioLunes(_ d: Date) -> Date {
        let cal = Calendar.current
        let dia = cal.startOfDay(for: d)
        // En el calendario gregoriano el domingo es 1 y el lunes es 2.
        let weekday = cal.component(.weekday, from: dia)
        let desdeLunes = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: -desdeLunes, to: dia) ?? dia
    }

    /// De lunes 00:00 a domingo siguiente, sin incluir el lunes que sigue.
    static func semana(_ d: Date, campo: String = "fecha") -> NSPredicate {
        let cal = Calendar.current
        let inicio = inicioLunes(d)
        let fin = cal.date(byAdding: .day, value: 7, to: inicio) ?? d
        return NSPredicate(format: "%K >= %@ AND %K < %@", campo, inicio as NSDate, campo, fin as NSDate)
    }
}

extension String {
    /// "lunes, 19 de octubre" → "Lunes, 19 de octubre" (solo la primera letra; .capitalized ponía "De").
    var primeraMayuscula: String { prefix(1).uppercased() + dropFirst() }
}
