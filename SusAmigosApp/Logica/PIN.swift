//
//  PIN.swift
//  PIN de 4 dígitos por perfil. Solo se guarda un hash (SHA-256 con sal), nunca el PIN.
//

import Foundation
import CoreData
import CryptoKit

enum PIN {
    static let porDefecto = "3430"
    static let maxIntentos = 5
    static let espera: TimeInterval = 30

    static func hash(_ pin: String, sal: String) -> String {
        let datos = Data((sal + pin).utf8)
        return SHA256.hash(data: datos).map { String(format: "%02x", $0) }.joined()
    }

    static func asignar(_ pin: String, a u: Usuario) {
        let sal = UUID().uuidString
        u.pinSal = sal
        u.pinHash = hash(pin, sal: sal)
    }

    static func verificar(_ pin: String, de u: Usuario) -> Bool {
        guard let h = u.pinHash, let sal = u.pinSal else { return false }
        return hash(pin, sal: sal) == h
    }

    static func valido(_ pin: String) -> Bool {
        pin.count == 4 && pin.allSatisfy(\.isNumber)
    }

    /// Perfiles que existían antes del PIN quedan con 3430 (se cambia en Ajustes).
    static func asignarPorDefecto(ctx: NSManagedObjectContext) {
        let r = Usuario.fetchRequest()
        r.predicate = NSPredicate(format: "pinHash == nil")
        let sinPIN = (try? ctx.fetch(r)) ?? []
        guard !sinPIN.isEmpty else { return }
        for u in sinPIN { asignar(porDefecto, a: u) }
        try? ctx.save()
    }

    // Intentos fallidos (por dispositivo)
    private static var fallos: [UUID: (Int, Date)] = [:]

    /// Segundos que faltan para poder volver a intentar (0 = puede intentar).
    static func bloqueadoPor(_ u: Usuario) -> Int {
        guard let id = u.id, let (n, cuando) = fallos[id], n >= maxIntentos else { return 0 }
        let resta = espera - Date().timeIntervalSince(cuando)
        if resta <= 0 { fallos[id] = nil; return 0 }
        return Int(resta.rounded(.up))
    }

    static func registrarFallo(_ u: Usuario) {
        guard let id = u.id else { return }
        let n = (fallos[id]?.0 ?? 0) + 1
        fallos[id] = (n, Date())
    }

    static func limpiarFallos(_ u: Usuario) {
        if let id = u.id { fallos[id] = nil }
    }
}
