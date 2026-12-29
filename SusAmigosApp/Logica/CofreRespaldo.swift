//
//  CofreRespaldo.swift
//  Cifra los respaldos con un código de recuperación largo (no con el PIN).
//  El código se guarda en el Llavero, y si la persona usa el Llavero de iCloud, también en sus otros equipos.
//  Sin el código no hay forma de abrir el archivo: por eso se activa solo después de confirmar que se anotó.
//

import CryptoKit
import Foundation
import Security

enum CofreRespaldo {
    /// Sin 0, 1, I, L ni O, para que no se confundan al escribirlo.
    static let letras = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static let largo = 24
    private static let servicio = "com.Jose.SusAmigosApp.respaldo"
    private static let cuenta = "codigo"
    private static let marca = Data("sus-amigos-respaldo|2".utf8)

    // MARK: Código

    /// 24 letras al azar: unos 118 bits, imposible de adivinar probando.
    static func nuevoCodigo() -> String {
        String((0..<largo).compactMap { _ in letras.randomElement() })
    }

    /// Quita guiones, espacios y minúsculas de lo que escribió la persona.
    static func limpiar(_ texto: String) -> String {
        String(texto.uppercased().filter { letras.contains($0) })
    }

    /// "ABCD-EFGH-…", para leerlo y anotarlo.
    static func legible(_ codigo: String) -> String {
        let c = Array(limpiar(codigo))
        return stride(from: 0, to: c.count, by: 4).map { String(c[$0..<min($0 + 4, c.count)]) }.joined(separator: "-")
    }

    // MARK: Cifrado (AES-256-GCM con la clave derivada por HKDF)

    static func nuevaSal() -> Data { SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) } }

    private static func llave(_ codigo: String, sal: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(limpiar(codigo).utf8)),
                               salt: sal, info: marca, outputByteCount: 32)
    }

    static func cerrar(_ data: Data, codigo: String, sal: Data) throws -> Data {
        guard let caja = try AES.GCM.seal(data, using: llave(codigo, sal: sal), authenticating: marca).combined else {
            throw ErrorRespaldo.danado
        }
        return caja
    }

    /// Falla si el código no es, o si al archivo le cambiaron un solo byte.
    static func abrir(_ caja: Data, codigo: String, sal: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: caja), using: llave(codigo, sal: sal), authenticating: marca)
        } catch { throw ErrorRespaldo.codigoIncorrecto }
    }

    // MARK: Llavero

    private static func consulta(enNube: Bool) -> [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: servicio, kSecAttrAccount: cuenta]
        if enNube {
            q[kSecAttrSynchronizable] = true
            q[kSecUseDataProtectionKeychain] = true
        }
        return q
    }

    /// El código de este negocio, o nil si los respaldos todavía no se protegen.
    static var codigo: String? {
        for enNube in [true, false] {
            var q = consulta(enNube: enNube)
            q[kSecReturnData] = true
            q[kSecMatchLimit] = kSecMatchLimitOne
            var salida: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &salida) == errSecSuccess, let d = salida as? Data {
                return String(decoding: d, as: UTF8.self)
            }
        }
        return nil
    }

    static func guardar(_ codigo: String) throws {
        quitar()
        // Primero con Llavero de iCloud; si el equipo no lo permite, solo en este equipo.
        var estado: OSStatus = errSecSuccess
        for enNube in [true, false] {
            var q = consulta(enNube: enNube)
            q[kSecValueData] = Data(limpiar(codigo).utf8)
            q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            estado = SecItemAdd(q as CFDictionary, nil)
            if estado == errSecSuccess { return }
        }
        throw NSError(domain: "Llavero", code: Int(estado), userInfo: [
            NSLocalizedDescriptionKey: "No se pudo guardar el código en el Llavero (\(estado))."])
    }

    /// Deja de proteger los respaldos nuevos. Los que ya están cifrados siguen pidiendo el código.
    static func quitar() {
        for enNube in [true, false] { SecItemDelete(consulta(enNube: enNube) as CFDictionary) }
    }
}

enum ErrorRespaldo: LocalizedError, Equatable {
    case noEs, danado, incompleto(String), masNuevo, necesitaCodigo, codigoIncorrecto, otroNegocio(String), demostracion, noCuadra(String), sinCarpeta

    var errorDescription: String? {
        switch self {
        case .noEs: "El archivo no es un respaldo de Sus Amigos."
        case .danado: "El respaldo está dañado. Prueba con el de otro día."
        case .incompleto(let que): "El respaldo está incompleto (\(que)). Prueba con el de otro día."
        case .masNuevo: "Este respaldo se hizo con una versión más nueva. Actualiza la app y vuelve a intentarlo."
        case .necesitaCodigo: "Este respaldo está protegido. Escribe el código de recuperación."
        case .codigoIncorrecto: "El código no abre este respaldo. Revisa que esté completo."
        case .otroNegocio(let n): "Este respaldo es de otro negocio\(n.isEmpty ? "" : " (\(n))"). No se mezcla con el que ya tienes aquí."
        case .demostracion: "Este archivo tiene datos inventados de la demostración. No se puede restaurar en tu negocio."
        case .noCuadra(let que): "Lo restaurado no cuadra con el respaldo (\(que)). No se cambió nada."
        case .sinCarpeta: "No se pudo hacer la copia previa. No se cambió nada."
        }
    }
}
