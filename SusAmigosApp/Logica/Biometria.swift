//
//  Biometria.swift
//  Entrar con Face ID / Touch ID.
//  Regla: la PRIMERA vez en este equipo cada persona entra con su PIN. Después, si tiene
//  Face ID activado en su cuenta, entra con la cara (y siempre puede usar el PIN).
//

import Foundation
import LocalAuthentication

enum Biometria {
    private static func clave(_ prefijo: String, _ u: Usuario) -> String {
        "\(prefijo)-\(u.id?.uuidString ?? "")"
    }

    /// ¿El equipo tiene Face ID / Touch ID configurado?
    static var disponible: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    static var nombre: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Face ID"
        }
    }

    static var icono: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return c.biometryType == .touchID ? "touchid" : (c.biometryType == .opticID ? "opticid" : "faceid")
    }

    /// Activado para esa cuenta en este equipo (por defecto sí).
    static func activa(_ u: Usuario) -> Bool {
        UserDefaults.standard.object(forKey: clave("biometria", u)) as? Bool ?? true
    }
    static func activar(_ on: Bool, para u: Usuario) {
        UserDefaults.standard.set(on, forKey: clave("biometria", u))
    }

    /// ¿Ya entró alguna vez con su PIN en este equipo?
    static func yaUsoPIN(_ u: Usuario) -> Bool {
        UserDefaults.standard.bool(forKey: clave("entroConPIN", u))
    }
    static func marcarPIN(_ u: Usuario) {
        UserDefaults.standard.set(true, forKey: clave("entroConPIN", u))
    }

    static func debeUsar(_ u: Usuario) -> Bool {
        !PIN.falta(u) && disponible && activa(u) && yaUsoPIN(u) && PIN.bloqueadoPor(u) == 0
    }

    /// Para "Olvidé mi PIN": pide el código, la contraseña o la huella del propio equipo.
    static func confirmarDueno(para razon: String = "Poner un PIN nuevo") async -> (ok: Bool, motivo: String?) {
        let c = LAContext()
        var error: NSError?
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return (false, "Este equipo no tiene código ni contraseña. Ponle uno en los Ajustes del sistema y vuelve a intentarlo.")
        }
        let ok = (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: razon)) ?? false
        return (ok, nil)
    }

    static func autenticar(_ u: Usuario) async -> Bool {
        let c = LAContext()
        c.localizedFallbackTitle = "Usar PIN"
        c.localizedCancelTitle = "Cancelar"
        let razon = "Entrar como \(u.nombre ?? "usuario")"
        return (try? await c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: razon)) ?? false
    }
}
