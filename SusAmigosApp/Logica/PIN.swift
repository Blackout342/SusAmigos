//
//  PIN.swift
//  PIN de 4 dígitos por perfil. Solo se guarda un hash (SHA-256 con sal), nunca el PIN.
//

import Foundation
import CoreData
import CryptoKit

enum PIN {
    static let maxIntentos = 5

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

    /// No hay PIN de fábrica. Un perfil sin PIN lo crea en la pantalla de entrada.
    static func falta(_ u: Usuario) -> Bool { u.pinHash == nil || u.pinSal == nil }

    /// Para cuando a alguien se le olvida: al entrar crea uno nuevo.
    static func quitar(_ u: Usuario) {
        u.pinHash = nil
        u.pinSal = nil
    }

    // MARK: Olvido del PIN del admin

    /// En un equipo compartido, saber el código del equipo no basta para quedarse con el perfil del admin:
    /// se pide el código de recuperación. Si se perdió, se puede después de 24 horas, y el admin lo ve al entrar.
    static let esperaDueno: TimeInterval = 24 * 3600
    private static func claveSolicitud(_ u: Usuario) -> String { "recuperarPIN-\(u.id?.uuidString ?? "")" }

    static func solicitud(_ u: Usuario) -> Date? { UserDefaults.standard.object(forKey: claveSolicitud(u)) as? Date }
    static func solicitar(_ u: Usuario) {
        if solicitud(u) == nil { UserDefaults.standard.set(Date.now, forKey: claveSolicitud(u)) }
    }
    static func retirarSolicitud(_ u: Usuario) { UserDefaults.standard.removeObject(forKey: claveSolicitud(u)) }
    static func solicitudLista(_ u: Usuario, ahora: Date = .now) -> Bool {
        solicitud(u).map { ahora.timeIntervalSince($0) >= esperaDueno } ?? false
    }

    // Intentos fallidos. Se guardan en el equipo: cerrar la app no reinicia la cuenta.
    private static let claveFallos = "pinFallos"
    private static var fallos: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: claveFallos) as? [String: [Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: claveFallos) }
    }

    /// 30 s al quinto fallo, luego 1, 2, 4… minutos, hasta 15.
    static func espera(fallos n: Int) -> TimeInterval {
        n < maxIntentos ? 0 : min(30 * pow(2, Double(min(n - maxIntentos, 5))), 900)
    }

    /// Segundos que faltan para poder volver a intentar (0 = puede intentar).
    static func bloqueadoPor(_ u: Usuario) -> Int {
        guard let id = u.id?.uuidString, let f = fallos[id], f.count == 2 else { return 0 }
        let pasaron = max(Date().timeIntervalSince1970 - f[1], 0)
        return max(Int((espera(fallos: Int(f[0])) - pasaron).rounded(.up)), 0)
    }

    static func registrarFallo(_ u: Usuario) {
        guard let id = u.id?.uuidString else { return }
        fallos[id] = [(fallos[id]?.first ?? 0) + 1, Date().timeIntervalSince1970]
    }

    static func limpiarFallos(_ u: Usuario) {
        if let id = u.id?.uuidString { fallos[id] = nil }
    }
}
