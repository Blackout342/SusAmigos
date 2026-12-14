//
//  CierreDia.swift
//  Cierre del día: resumen de lo vendido, cobrado, gastado y lo que debería haber en caja.
//  Llega como notificación a la hora elegida (por defecto 8:00 p.m.).
//  El texto de la notificación se actualiza cada vez que se guarda algo, así llega con los números del día.
//

import Foundation
import CoreData
import UserNotifications
import Observation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct ResumenCierre {
    var dia: Date
    var vendido: Decimal = 0
    var notas = 0
    var canceladas = 0
    var kilosVendidos: Decimal = 0
    var cuartosSalieron = 0
    var cobradoEfectivo: Decimal = 0
    var cobradoOtros: Decimal = 0
    var comprado: Decimal = 0
    var cuartosEntraron = 0
    var pagadoEfectivo: Decimal = 0
    var gastosEfectivo: Decimal = 0
    var gastosTotal: Decimal = 0
    var fondo: Decimal = 0
    var existencia = 0
    /// Clientes a los que se les vendió hoy y que quedaron con saldo.
    var debiendo: [(nombre: String, hoy: Decimal, saldo: Decimal)] = []

    var cobrado: Decimal { cobradoEfectivo + cobradoOtros }
    var deberiaHaber: Decimal { fondo + cobradoEfectivo - pagadoEfectivo - gastosEfectivo }
    var aCredito: Decimal { max(vendido - cobrado, 0) }
}

enum CierreDia {
    static let claveActivo = "cierreActivo"
    static let claveHora = "cierreHora"       // minutos desde medianoche
    static let idHoy = "cierre-hoy"
    static let idDias = "cierre-dia-"

    static var activo: Bool {
        get { UserDefaults.standard.object(forKey: claveActivo) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: claveActivo) }
    }
    static var minutos: Int {
        get { UserDefaults.standard.object(forKey: claveHora) as? Int ?? 20 * 60 }
        set { UserDefaults.standard.set(newValue, forKey: claveHora) }
    }

    // MARK: Cálculo

    static func calcular(_ dia: Date, ctx: NSManagedObjectContext) -> ResumenCierre {
        let cal = Calendar.current
        var r = ResumenCierre(dia: cal.startOfDay(for: dia))
        let rango = Rango.dia(dia)
        let activa = NSPredicate(format: "estado != 'cancelada'")

        let rv = Venta.fetchRequest(); rv.predicate = rango
        var porCliente: [NSManagedObjectID: (Contacto, Decimal)] = [:]
        for v in (try? ctx.fetch(rv)) ?? [] {
            if v.estado == Estado.cancelada { r.canceladas += 1; continue }
            r.notas += 1
            r.vendido += v.total.valor
            r.kilosVendidos += v.lineasArray.kilosTotal
            r.cuartosSalieron += v.lineasArray.cuartosRes
            if let c = v.cliente {
                let previo = porCliente[c.objectID]?.1 ?? 0
                porCliente[c.objectID] = (c, previo + v.total.valor)
            }
        }
        for (c, hoy) in porCliente.values where c.saldo > 0 {
            r.debiendo.append((c.nombre ?? "—", hoy, c.saldo))
        }
        r.debiendo.sort { $0.saldo > $1.saldo }

        let rc = Compra.fetchRequest()
        rc.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, activa])
        for c in (try? ctx.fetch(rc)) ?? [] {
            r.comprado += c.total.valor
            r.cuartosEntraron += c.lineasArray.cuartosRes
        }

        let ra = Abono.fetchRequest()
        ra.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, activa])
        for a in (try? ctx.fetch(ra)) ?? [] {
            let efectivo = (a.formaPago ?? "efectivo") == "efectivo"
            if a.direccion == "pago" {
                if efectivo { r.pagadoEfectivo += a.monto.valor }
            } else if efectivo {
                r.cobradoEfectivo += a.monto.valor
            } else {
                r.cobradoOtros += a.monto.valor
            }
        }

        let rg = Gasto.fetchRequest()
        rg.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [rango, activa])
        for g in (try? ctx.fetch(rg)) ?? [] {
            r.gastosTotal += g.monto.valor
            if (g.formaPago ?? "efectivo") == "efectivo" { r.gastosEfectivo += g.monto.valor }
        }

        r.fondo = CajaView.fondoGuardado(dia)
        r.existencia = Calculos.existenciaCuartos(ctx: ctx)
        return r
    }

    /// Texto corto para la notificación.
    static func textoNotificacion(_ r: ResumenCierre) -> String {
        guard r.notas > 0 || r.cobrado > 0 || r.gastosTotal > 0 || r.comprado > 0 else {
            return "Hoy no se registraron movimientos."
        }
        var t = "Vendido \(r.vendido.dinero) (\(r.notas) notas) · Cobrado \(r.cobrado.dinero)"
        t += "\nDebería haber en caja: \(r.deberiaHaber.dinero)"
        if r.gastosTotal > 0 || r.comprado > 0 {
            t += "\nGastos \(r.gastosTotal.dinero) · Compras \(r.comprado.dinero)"
        }
        if let top = r.debiendo.first {
            t += "\nQuedaron debiendo \(r.debiendo.count): \(top.nombre) \(top.saldo.dinero)"
            if r.debiendo.count > 1 { t += " y \(r.debiendo.count - 1) más" }
        }
        return t
    }

    /// Para imprimir o compartir.
    static func reporte(_ r: ResumenCierre) -> Reporte {
        var rep = Reporte(titulo: "Cierre del día")
        rep.subtitulo = r.dia.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).primeraMayuscula
        rep.archivo = "Cierre \(r.dia.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits)))"
        rep.datos = [("Notas", "\(r.notas)\(r.canceladas > 0 ? " (\(r.canceladas) canceladas)" : "")"),
                     ("Kilos vendidos", r.kilosVendidos.kg),
                     ("Cuartos", "salieron \(r.cuartosSalieron) · entraron \(r.cuartosEntraron)"),
                     ("En existencia", Canales.texto(r.existencia))]
        rep.columnas = [ColumnaReporte(titulo: "Concepto", peso: 2.4),
                        ColumnaReporte(titulo: "Importe", peso: 1.4, derecha: true)]
        rep.filas = [
            FilaReporte(celdas: ["VENTAS", ""], estilo: .seccion),
            FilaReporte(celdas: ["Vendido", r.vendido.dinero]),
            FilaReporte(celdas: ["Cobrado en efectivo", r.cobradoEfectivo.dinero]),
            FilaReporte(celdas: ["Cobrado transferencia/cheque", r.cobradoOtros.dinero]),
            FilaReporte(celdas: ["Quedó a crédito", r.aCredito.dinero]),
            FilaReporte(celdas: ["SALIDAS", ""], estilo: .seccion),
            FilaReporte(celdas: ["Compras", r.comprado.dinero]),
            FilaReporte(celdas: ["Pagado a proveedores (efectivo)", r.pagadoEfectivo.dinero]),
            FilaReporte(celdas: ["Gastos", r.gastosTotal.dinero]),
            FilaReporte(celdas: ["CAJA", ""], estilo: .seccion),
            FilaReporte(celdas: ["Con cuánto se abrió", r.fondo.dinero]),
            FilaReporte(celdas: ["+ Cobros en efectivo", r.cobradoEfectivo.dinero]),
            FilaReporte(celdas: ["− Pagos en efectivo", r.pagadoEfectivo.dinero]),
            FilaReporte(celdas: ["− Gastos en efectivo", r.gastosEfectivo.dinero]),
            FilaReporte(celdas: ["Debería haber", r.deberiaHaber.dinero], estilo: .negrita),
        ]
        if !r.debiendo.isEmpty {
            rep.filas.append(FilaReporte(celdas: ["QUEDARON DEBIENDO", ""], estilo: .seccion))
            for d in r.debiendo { rep.filas.append(FilaReporte(celdas: [d.nombre, d.saldo.dinero])) }
        }
        rep.totales = [("Vendido", r.vendido.dinero), ("Debería haber en caja", r.deberiaHaber.dinero)]
        return rep
    }

    // MARK: Notificaciones

    static func pedirPermiso() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Vuelve a programar: hoy con los números actuales, y los próximos 7 días con aviso genérico
    /// (que se actualiza en cuanto se abre la app ese día).
    static func programar() async {
        let centro = UNUserNotificationCenter.current()
        let ids = [idHoy] + (1...7).map { idDias + "\($0)" }
        centro.removePendingNotificationRequests(withIdentifiers: ids)
        guard activo else { return }
        // No se pide permiso aquí: solo cuando el usuario activa el aviso en Ajustes.
        let ajustes = await centro.notificationSettings()
        guard ajustes.authorizationStatus == .authorized || ajustes.authorizationStatus == .provisional else { return }

        let cal = Calendar.current
        let hoy = cal.startOfDay(for: .now)
        let resumen = calcular(.now, ctx: PersistenceController.shared.container.viewContext)
        for i in 0...7 {
            guard let dia = cal.date(byAdding: .day, value: i, to: hoy),
                  let fecha = cal.date(byAdding: .minute, value: minutos, to: dia),
                  fecha > .now else { continue }
            let c = UNMutableNotificationContent()
            c.title = "Cierre del día · \(PersistenceController.shared.nombreVisible)"
            c.body = i == 0 ? textoNotificacion(resumen) : "Toca para ver el resumen del día."
            c.sound = .default
            c.userInfo = ["cierre": true]
            let comp = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fecha)
            let req = UNNotificationRequest(identifier: i == 0 ? idHoy : idDias + "\(i)", content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comp, repeats: false))
            try? await centro.add(req)
        }
    }

    #if DEBUG
    /// Solo en depuración: manda el cierre en 5 segundos.
    static func probar() async {
        guard await pedirPermiso() else { return }
        let c = UNMutableNotificationContent()
        c.title = "Cierre del día (prueba)"
        c.body = textoNotificacion(calcular(.now, ctx: PersistenceController.shared.container.viewContext))
        c.sound = .default
        c.userInfo = ["cierre": true]
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "cierre-prueba", content: c,
                                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
    }
    #endif

    /// Abre la pantalla del sistema donde se activan las notificaciones de la app.
    static func abrirConfiguracion() {
        #if os(iOS)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

/// Mantiene la notificación al día y abre el cierre al tocarla.
final class AvisoCierre: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AvisoCierre()
    private var observador: NSObjectProtocol?
    private var pendiente: Task<Void, Never>?

    func iniciar() {
        UNUserNotificationCenter.current().delegate = self
        guard observador == nil else { return }
        observador = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reprogramar() }
        }
        reprogramar()
    }

    /// Espera unos segundos (por si se guardan varias cosas seguidas).
    func reprogramar() {
        pendiente?.cancel()
        pendiente = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await CierreDia.programar()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.content.userInfo["cierre"] != nil else { return }
        await MainActor.run {
            Navegacion.shared.seccion = .caja
            Navegacion.shared.mostrarCierre = true
        }
    }
}
