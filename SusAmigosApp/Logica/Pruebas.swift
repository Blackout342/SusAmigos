//
//  Pruebas.swift
//  Pruebas del negocio sobre una base en memoria: nunca tocan los datos reales.
//  Corren solas al abrir en Debug (salen en la consola) y desde Ajustes → Pruebas.
//

#if DEBUG
import CoreData
import Foundation

/// Contexto que rechaza guardar, para probar qué pasa cuando falla el disco.
private final class ContextoQueFalla: NSManagedObjectContext, @unchecked Sendable {
    var fallar = false
    override func save() throws {
        if fallar { throw NSError(domain: "Prueba", code: 28, userInfo: [NSLocalizedDescriptionKey: "Sin espacio"]) }
        try super.save()
    }
}

enum Pruebas {
    struct Resultado: Identifiable {
        let id = UUID()
        let nombre: String
        let fallas: [String]
        var paso: Bool { fallas.isEmpty }
    }

    private static var fallas: [String] = []
    private static var yaCorrio = false
    /// Tiempos medidos, no estimados.
    private static var medidas: [String] = []

    static func correrAlAbrir() {
        guard !yaCorrio else { return }
        yaCorrio = true
        let r = correr()
        for p in r where !p.paso { print("PRUEBA FALLÓ · \(p.nombre): \(p.fallas.joined(separator: " | "))") }
        print("PRUEBAS: \(r.filter(\.paso).count) de \(r.count) pasaron")
        // Otra vez al final: Core Data escribe mucho al abrir y tapa el resultado.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(15))
            for p in r where !p.paso { print("FALLÓ · \(p.nombre): \(p.fallas.joined(separator: " | "))") }
            print(medidas.joined(separator: "\n"))
            print("RESULTADO FINAL: \(r.filter(\.paso).count) de \(r.count) pasaron")
        }
    }

    static func correr() -> [Resultado] {
        let lista = [
            caso("Venta con transferencia no entra a la caja") { try ventaTransferencia() },
            caso("Venta en efectivo sí entra a la caja") { try ventaEfectivo() },
            caso("Editar el pago cambia el saldo") { try editarPago() },
            caso("Cambiar el cliente mueve su pago") { try cambiarCliente() },
            caso("Editar sin tocar el pago conserva pagos mixtos") { try pagosMixtos() },
            caso("Cancelar venta cancela su pago aunque cambien el comentario") { try cancelarVenta() },
            caso("Cancelar no toca pagos de otra nota con el mismo folio") { try foliosIguales() },
            caso("Compra con cheque no resta de la caja") { try compraCheque() },
            caso("Si falla al guardar no queda nada a medias") { try fallaAlGuardar() },
            caso("Centavos: el total es la suma de los renglones") { try centavos() },
            caso("Fondo de caja: un solo valor para todos") { try fondoDeCaja() },
            caso("Fondo de caja: vale el más reciente") { try fondoReciente() },
            caso("Fondo de caja: en la tarde sigue siendo el mismo día") { try fondoEnLaTarde() },
            caso("Datos del ticket salen de la base") { try datosDelTicket() },
            caso("Dos equipos de la misma persona tienen letra distinta") { try letrasDistintas() },
            caso("Si dos equipos chocan, solo uno cambia de letra") { try choqueDeLetras() },
            caso("Folios seguidos y sin repetir entre equipos") { try foliosSinRepetir() },
            caso("Respaldo y restauración dejan todo igual") { try respaldoCompleto() },
            caso("Un respaldo dañado no deja nada a medias") { try respaldoDanado() },
            caso("Copia externa: un archivo por equipo y no borra lo ajeno") { try copiaExterna() },
            caso("Un negocio vacío creado por error se une") { try empresasRepetidas() },
            caso("Dos negocios con datos no se mezclan solos") { try dosNegocios() },
            caso("PIN: el nuevo sirve y el viejo ya no") { try pinNuevo() },
            caso("5,000 ventas: caja y saldo rápidos") { try volumen() },
            caso("Solo el admin administra, y siempre queda uno") { try permisosDueno() },
            caso("La base versión 8 pasa a la actual sin perder datos") { try migracion(desde: 8) },
            caso("La base versión 7 pasa a la actual sin perder datos") { try migracion(desde: 7) },
            caso("La base versión 6 pasa a la actual sin perder datos") { try migracion(desde: 6) },
            caso("La base versión 5 pasa a la actual sin perder datos") { try migracion(desde: 5) },
            caso("Una base vacía no pisa el respaldo bueno") { try respaldoNoSePisa() },
            caso("Al cancelar, las pantallas abiertas se enteran del saldo nuevo") { try saldoEnPantalla() },
            caso("Caja separa efectivo, transferencia, cheque y tarjeta") { try cajaPorForma() },
            caso("Lo cobrado de deudas viejas no baja lo vendido a crédito") { try creditoDelDia() },
            caso("El ticket con pago cuadra a la vista") { try ticketCuadra() },
            caso("Preguntar reconoce tarjeta y el lado del pago") { try preguntarPagos() },
            caso("El respaldo no lleva los PIN") { try respaldoSinPIN() },
            caso("Un respaldo de una versión más nueva se rechaza") { try respaldoMasNuevo() },
            caso("Cerrar la app no reinicia los intentos del PIN") { try intentosPIN() },
            caso("Respaldo cifrado: abre con su código y con ningún otro") { try respaldoCifrado() },
            caso("Un respaldo antiguo (versión 1) todavía sirve") { try respaldoAntiguo() },
            caso("Un respaldo de otro negocio o de demostración no entra") { try respaldoAjeno() },
            caso("Un respaldo al que le falta algo no entra") { try respaldoIncompleto() },
            caso("Dos equipos editan la misma nota: no se duplica nada") { try edicionSimultanea() },
            caso("Guardar sobre una nota que otro cambió avisa") { try edicionVieja() },
            caso("Una nota cancelada no revive") { try canceladaNoRevive() },
            caso("El mismo registro restaurado en dos equipos queda una vez") { try registrosRepetidos() },
            caso("Cliente y proveedor: 10,000 menos 4,000 son 6,000") { try saldoAmbos() },
            caso("Abono de más, gasto e inventario") { try restoDelDia() },
            caso("Medir respaldo y restauración de 2,000 ventas") { try medirRespaldo() }
        ]
        return lista.map { c in
            fallas = []
            do { try c.prueba() } catch { fallas.append("error: \(error.localizedDescription)") }
            return Resultado(nombre: c.nombre, fallas: fallas)
        }
    }

    private struct Caso {
        let nombre: String
        let prueba: @MainActor () throws -> Void
    }
    private static func caso(_ nombre: String, _ prueba: @escaping @MainActor () throws -> Void) -> Caso { Caso(nombre: nombre, prueba: prueba) }

    // MARK: - Base de prueba

    private static func revisar(_ ok: Bool, _ que: String) { if !ok { fallas.append(que) } }

    private struct Base {
        let contenedor: NSPersistentContainer
        let ctx: ContextoQueFalla
        var repo: CoreDataRepositorio { CoreDataRepositorio(contextoFijo: ctx) }
    }

    private static func base() throws -> Base {
        let c = NSPersistentContainer(name: "Prueba", managedObjectModel: PersistenceController.modelo)
        let d = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))
        d.shouldAddStoreAsynchronously = false
        c.persistentStoreDescriptions = [d]
        var error: Error?
        c.loadPersistentStores { _, e in error = e }
        if let error { throw error }
        let ctx = ContextoQueFalla(concurrencyType: .mainQueueConcurrencyType)
        ctx.persistentStoreCoordinator = c.persistentStoreCoordinator
        return Base(contenedor: c, ctx: ctx)
    }

    private static func contacto(_ b: Base, _ nombre: String, _ tipo: TipoContacto = .cliente) -> Contacto {
        let c = Contacto(context: b.ctx)
        c.id = UUID(); c.nombre = nombre; c.tipo = tipo.rawValue; c.activo = true; c.creadoEn = .now
        return c
    }

    private static func datos(_ c: Contacto, kilos: Decimal = 10, precio: Decimal = 100, pago: Decimal, _ forma: FormaPago) -> DatosNota {
        DatosNota(contacto: c, fecha: .now,
                  renglones: [RenglonBorrador(producto: .cuartoRes, cuartos: 1, kilos: kilos, precioKilo: precio)],
                  notas: "", pago: pago, forma: forma)
    }

    private static func contar(_ entidad: String, _ b: Base) -> Int {
        (try? b.ctx.count(for: NSFetchRequest<NSManagedObject>(entityName: entidad))) ?? -1
    }

    // MARK: - Pagos

    private static func ventaTransferencia() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 1000, .transferencia), repo: b.repo)
        let r = CierreDia.calcular(.now, ctx: b.ctx)
        revisar(r.deberiaHaber == 0, "caja \(r.deberiaHaber)")
        revisar(r.cobradoOtros == 1000, "otros \(r.cobradoOtros)")
        revisar(c.saldo == 0, "saldo \(c.saldo)")
        revisar(v.formaPago == "transferencia" && PagosNota.activos(v).first?.formaPago == "transferencia", "forma de pago")
    }

    private static func ventaEfectivo() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        revisar(CierreDia.calcular(.now, ctx: b.ctx).deberiaHaber == 400, "caja")
        revisar(c.saldo == 600, "saldo \(c.saldo)")
    }

    private static func editarPago() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 1000, .efectivo), repo: b.repo)
        try OperacionesNota.guardar(venta: v, datos(c, pago: 400, .tarjeta), repo: b.repo)
        revisar(c.saldo == 600, "saldo \(c.saldo)")
        revisar(PagosNota.activos(v).count == 1, "pagos \(PagosNota.activos(v).count)")
        revisar(CierreDia.calcular(.now, ctx: b.ctx).deberiaHaber == 0, "sigue en efectivo")
        try OperacionesNota.guardar(venta: v, datos(c, pago: 0, .tarjeta), repo: b.repo)
        revisar(c.saldo == 1000, "saldo sin pago \(c.saldo)")
        revisar(contar("Linea", b) == 1, "renglones \(contar("Linea", b))")
    }

    private static func cambiarCliente() throws {
        let b = try base(); let a = contacto(b, "Ana"), l = contacto(b, "Luis")
        let v = try OperacionesNota.guardar(venta: nil, datos(a, pago: 700, .efectivo), repo: b.repo)
        try OperacionesNota.guardar(venta: v, datos(l, pago: 700, .efectivo), repo: b.repo)
        revisar(a.saldo == 0, "Ana \(a.saldo)")
        revisar(l.saldo == 300, "Luis \(l.saldo)")
    }

    private static func pagosMixtos() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 500, .efectivo), repo: b.repo)
        let extra = b.repo.nuevoAbono()
        extra.id = UUID(); extra.contacto = c; extra.venta = v; extra.monto = 200; extra.direccion = "cobro"
        extra.formaPago = "cheque"; extra.estado = Estado.activa; extra.fecha = .now.addingTimeInterval(60)
        try b.repo.guardar()
        try OperacionesNota.guardar(venta: v, datos(c, pago: 700, .cheque), repo: b.repo)
        revisar(PagosNota.activos(v).count == 2, "pagos \(PagosNota.activos(v).count)")
        revisar(c.saldo == 300, "saldo \(c.saldo)")
    }

    private static func cancelarVenta() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 1000, .efectivo), repo: b.repo)
        PagosNota.activos(v).first?.notas = "pagó su hijo"
        try OperacionesNota.cancelar(venta: v, repo: b.repo)
        revisar(c.saldo == 0, "saldo \(c.saldo)")
        revisar(CierreDia.calcular(.now, ctx: b.ctx).deberiaHaber == 0, "el pago sigue en caja")
    }

    private static func foliosIguales() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v1 = try OperacionesNota.guardar(venta: nil, datos(c, pago: 300, .efectivo), repo: b.repo)
        let v2 = try OperacionesNota.guardar(venta: nil, datos(c, pago: 500, .efectivo), repo: b.repo)
        v2.folio = v1.folio
        PagosNota.activos(v2).forEach { $0.notas = PagosNota.activos(v1).first?.notas }
        try b.repo.guardar()
        try OperacionesNota.cancelar(venta: v1, repo: b.repo)
        revisar(c.saldo == 500, "saldo \(c.saldo)")
        revisar(PagosNota.suma(PagosNota.activos(v2)) == 500, "se canceló el pago de la otra nota")
    }

    private static func compraCheque() throws {
        let b = try base(); let p = contacto(b, "Rancho", .proveedor)
        let c = try OperacionesNota.guardar(compra: nil, datos(p, pago: 600, .cheque), repo: b.repo)
        revisar(CierreDia.calcular(.now, ctx: b.ctx).deberiaHaber == 0, "restó de la caja")
        revisar(p.saldo == 400, "saldo \(p.saldo)")
        try OperacionesNota.guardar(compra: c, datos(p, pago: 600, .efectivo), repo: b.repo)
        revisar(CierreDia.calcular(.now, ctx: b.ctx).deberiaHaber == -600, "no restó en efectivo")
        try OperacionesNota.cancelar(compra: c, repo: b.repo)
        revisar(p.saldo == 0, "saldo tras cancelar \(p.saldo)")
    }

    private static func fallaAlGuardar() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try b.repo.guardar()
        b.ctx.fallar = true
        var aviso = false
        do { try OperacionesNota.guardar(venta: nil, datos(c, pago: 100, .efectivo), repo: b.repo) } catch { aviso = true }
        revisar(aviso, "no avisó")
        revisar(!b.ctx.hasChanges, "quedó a medias")
        b.ctx.fallar = false
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 100, .efectivo), repo: b.repo)
        revisar(contar("Venta", b) == 1 && contar("Abono", b) == 1, "duplicó al reintentar")
    }

    private static func centavos() throws {
        let b = try base(); let c = contacto(b, "Ana")
        var d = datos(c, kilos: Decimal(string: "33.335")!, precio: Decimal(string: "105.55")!, pago: 0, .efectivo)
        d.renglones += d.renglones
        let v = try OperacionesNota.guardar(venta: nil, d, repo: b.repo)
        let suma = v.lineasArray.reduce(Decimal(0)) { $0 + $1.importe.valor }
        revisar(v.total.valor == suma, "total \(v.total.valor) vs \(suma)")
        revisar(v.total.valor == v.total.valor.redondeado, "más de 2 decimales")
    }

    // MARK: - Caja y ticket

    private static func fondoDeCaja() throws {
        let b = try base()
        try Caja.guardarFondo(500, dia: .now, repo: b.repo)
        try Caja.guardarFondo(500, dia: .now, repo: b.repo)
        // Otro equipo es otro contexto sobre la misma base.
        let otro = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        otro.persistentStoreCoordinator = b.contenedor.persistentStoreCoordinator
        revisar(Caja.fondo(.now, ctx: otro) == 500, "el otro ve \(Caja.fondo(.now, ctx: otro))")
        revisar(CierreDia.calcular(.now, ctx: otro).fondo == 500, "cierre del día")
        revisar(contar("FondoCaja", b) == 1 && contar("Bitacora", b) == 1, "guardó de más")
        let ayer = Date.now.addingTimeInterval(-86_400)
        revisar(Caja.fondo(ayer, ctx: otro) == 0, "se pasó a otro día")
    }

    private static func fondoReciente() throws {
        let b = try base()
        for (monto, hace) in [(300, 60.0), (800, 10.0), (100, 120.0)] {
            let f = FondoCaja(context: b.ctx)
            f.id = UUID(); f.dia = Date.now.claveDia; f.monto = NSDecimalNumber(value: monto)
            f.modificadoEn = .now.addingTimeInterval(-hace)
        }
        try b.repo.guardar()
        revisar(Caja.fondo(.now, ctx: b.ctx) == 800, "\(Caja.fondo(.now, ctx: b.ctx))")
    }

    private static func fondoEnLaTarde() throws {
        let b = try base(); let cal = Calendar.current
        let manana = cal.date(bySettingHour: 8, minute: 0, second: 0, of: .now)!
        let noche = cal.date(bySettingHour: 21, minute: 30, second: 0, of: .now)!
        try Caja.guardarFondo(500, dia: manana, repo: b.repo)
        revisar(Caja.fondo(noche, ctx: b.ctx) == 500, "a las 9:30 pm ve \(Caja.fondo(noche, ctx: b.ctx))")
    }

    private static func datosDelTicket() throws {
        let b = try base(); let e = Empresa(context: b.ctx)
        e.id = UUID(); e.nombre = "Obrador"
        revisar(DatosTicket.mensaje(e) == DatosTicket.mensajeInicial, "mensaje inicial")
        e.direccionTicket = "Calle 1"; e.telefonoTicket = "81"; e.mensajeTicket = ""
        revisar(DatosTicket.encabezado(e) == "Calle 1 · Tel. 81", DatosTicket.encabezado(e))
        revisar(DatosTicket.mensaje(e).isEmpty, "mensaje borrado regresó")
    }

    // MARK: - Folios

    private static func letrasDistintas() throws {
        let b = try base()
        // Los dos piden la misma letra, como pasaba con la inicial del nombre.
        let uno = Folios.letraDeEsteEquipo(ctx: b.ctx, id: UUID(), nombre: "iPhone", preferida: "J")
        let dos = Folios.letraDeEsteEquipo(ctx: b.ctx, id: UUID(), nombre: "Mac", preferida: "J")
        revisar(uno == "J" && dos != "J", "\(uno) y \(dos)")
        var letras = Set([uno, dos])
        for _ in 0..<8 { letras.insert(Folios.letraDeEsteEquipo(ctx: b.ctx, id: UUID(), nombre: "x", preferida: "J")) }
        revisar(letras.count == 10, "10 equipos, \(letras.count) letras")
    }

    private static func choqueDeLetras() throws {
        let b = try base(); let a = UUID(), c = UUID()
        for (id, hace) in [(a, 100.0), (c, 50.0)] {
            let e = Equipo(context: b.ctx)
            e.id = id; e.letra = "J"; e.creadoEn = .now.addingTimeInterval(-hace)
        }
        let nuevaC = Folios.letraDeEsteEquipo(ctx: b.ctx, id: c, nombre: "Mac")
        let nuevaA = Folios.letraDeEsteEquipo(ctx: b.ctx, id: a, nombre: "iPhone")
        revisar(nuevaA == "J", "el primero cambió a \(nuevaA)")
        revisar(nuevaC != "J", "el segundo no cambió")
    }

    private static func foliosSinRepetir() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v1 = try OperacionesNota.guardar(venta: nil, datos(c, pago: 0, .efectivo), repo: b.repo)
        let v2 = try OperacionesNota.guardar(venta: nil, datos(c, pago: 0, .efectivo), repo: b.repo)
        revisar(v2.folio == v1.folio + 1, "\(v1.folioTexto) y \(v2.folioTexto)")
        let otra = Folios.letraDeEsteEquipo(ctx: b.ctx, id: UUID(), nombre: "Mac")
        let ajeno = Folios.siguiente("Venta", ctx: b.ctx, letra: otra)
        revisar(ajeno != v1.folio && ajeno != v2.folio, "folio repetido")
    }

    // MARK: - Respaldo y migración

    private static func respaldoCompleto() throws {
        let b = try base(); let c = contacto(b, "Ana"), p = contacto(b, "Rancho", .proveedor)
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .cheque), repo: b.repo)
        try OperacionesNota.guardar(compra: nil, datos(p, pago: 100, .efectivo), repo: b.repo)
        try Caja.guardarFondo(750, dia: .now, repo: b.repo)
        let archivo = try Respaldo.exportar(ctx: b.ctx, codigo: nil)
        let n = try base()
        _ = try Respaldo.restaurar(archivo, codigo: nil, ctx: n.ctx)
        let otraVez = try Respaldo.restaurar(archivo, codigo: nil, ctx: n.ctx)
        // Todo igual: identificadores, fechas, importes, versiones y a quién pertenece cada cosa.
        let antes = try Respaldo.contenido(ctx: b.ctx), despues = try Respaldo.contenido(ctx: n.ctx)
        for e in Respaldo.entidades { revisar(ordenado(antes[e]) == ordenado(despues[e]), "\(e) cambió") }
        revisar(antes["control"] as? [String: String] == despues["control"] as? [String: String], "importes")
        revisar(otraVez.nuevos == 0, "duplicó \(otraVez.nuevos)")
        for e in Respaldo.entidades { revisar(contar(e, b) == contar(e, n), "\(e): \(contar(e, b)) vs \(contar(e, n))") }
        let nuevos = try n.ctx.fetch(Contacto.fetchRequest())
        revisar(nuevos.first { $0.nombre == "Ana" }?.saldo == 600, "saldo de Ana")
        revisar(nuevos.first { $0.nombre == "Rancho" }?.saldo == 900, "saldo de Rancho")
        revisar(Caja.fondo(.now, ctx: n.ctx) == 750, "fondo")
        let restaurada = try n.ctx.fetch(Venta.fetchRequest()).first
        revisar(restaurada?.folio == v.folio, "folio")
        revisar(restaurada.map { PagosNota.suma(PagosNota.activos($0)) } == 400, "pago sin ligar")
    }

    private static func ordenado(_ lista: Any?) -> NSArray {
        ((lista as? [[String: Any]]) ?? []).sorted { ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") } as NSArray
    }

    private static func empaquetar(_ raiz: [String: Any]) throws -> Data {
        try Respaldo.envolver(JSONSerialization.data(withJSONObject: raiz), codigo: nil)
    }

    private static func respaldoDanado() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        var raiz = try Respaldo.contenido(ctx: b.ctx)
        var abonos = raiz["Abono"] as? [[String: Any]] ?? []
        abonos[0]["monto"] = "x"
        raiz["Abono"] = abonos; raiz["control"] = nil
        let malo = try empaquetar(raiz)
        let n = try base()
        var aviso = false
        do { _ = try Respaldo.restaurar(malo, codigo: nil, ctx: n.ctx) } catch { aviso = true }
        revisar(aviso, "no avisó")
        revisar(contar("Venta", n) == 0 && !n.ctx.hasChanges, "dejó datos a medias")
        revisar((try? Respaldo.validar(Data("{".utf8))) == nil, "aceptó un archivo cortado")
        // Un solo carácter distinto dentro del archivo.
        var sobre = try JSONSerialization.jsonObject(with: malo) as? [String: Any] ?? [:]
        sobre["sha256"] = "0"
        revisar((try? Respaldo.leer(JSONSerialization.data(withJSONObject: sobre), codigo: nil)) == nil, "no vio que lo cambiaron")
    }

    private static func copiaExterna() throws {
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent("copia-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        try Data("mio".utf8).write(to: carpeta.appendingPathComponent("Otro archivo.json"))
        for i in 0..<35 {
            try RespaldoAutomatico.copiar(Data("{}".utf8), a: carpeta, equipo: "Mac/mostrador", dia: .now.addingTimeInterval(Double(-i) * 86_400))
        }
        try RespaldoAutomatico.copiar(Data("{}".utf8), a: carpeta, equipo: "iPhone")
        let nombres = try FileManager.default.contentsOfDirectory(atPath: carpeta.path)
        revisar(nombres.contains("Otro archivo.json"), "borró un archivo ajeno")
        revisar(nombres.count == 32, "quedaron \(nombres.count)")
        revisar(nombres.contains("Sus Amigos Mac-mostrador \(Date.now.claveDia).json"), "falta el de hoy")
    }

    private static func empresasRepetidas() throws {
        let b = try base()
        let a = Empresa(context: b.ctx), r = Empresa(context: b.ctx)
        a.nombre = "Obrador"; a.creadoEn = .now.addingTimeInterval(-100); a.telefonoTicket = "81"
        r.nombre = "Obrador"; r.creadoEn = .now
        let c1 = contacto(b, "Ana"), c2 = contacto(b, "Luis")
        c1.empresa = r; c2.empresa = r
        try b.repo.guardar()
        revisar(PersistenceController.detectarNegocios(ctx: b.ctx, en: nil).isEmpty, "vio dos negocios")
        revisar(PersistenceController.unificarEmpresas(ctx: b.ctx, en: nil), "no unificó")
        try b.repo.guardar()
        revisar(contar("Empresa", b) == 1 && contar("Contacto", b) == 2, "conteo")
        revisar(c1.empresa == r && r.telefonoTicket == "81", "no pasó los datos")
    }

    private static func dosNegocios() throws {
        let b = try base()
        let real = Empresa(context: b.ctx), prueba = Empresa(context: b.ctx)
        real.nombre = "Real"; real.creadoEn = .now; prueba.nombre = "Prueba"; prueba.creadoEn = .now.addingTimeInterval(-900)
        for (e, n) in [(real, "Ana"), (prueba, "Ejemplo")] {
            let c = contacto(b, n)
            let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
            c.empresa = e; v.empresa = e
            for a in PagosNota.activos(v) { a.empresa = e }
        }
        let bitacoras = try b.ctx.fetch(Bitacora.fetchRequest())
        for x in bitacoras { x.empresa = real }
        try b.repo.guardar()
        revisar(!PersistenceController.unificarEmpresas(ctx: b.ctx, en: nil), "los mezcló")
        revisar(PersistenceController.detectarNegocios(ctx: b.ctx, en: nil).count == 2, "no los detectó")
        var copia: Data?
        // Si la copia falla no se quita nada.
        do {
            try PersistenceController.dejarSolo(real, ctx: b.ctx, en: nil) { _ in throw ErrorRespaldo.sinCarpeta }
            revisar(false, "siguió sin copia")
        } catch { revisar(contar("Venta", b) == 2, "quitó datos sin copia") }
        try PersistenceController.dejarSolo(real, ctx: b.ctx, en: nil) {
            copia = try Respaldo.exportar(ctx: b.ctx, soloDe: $0, codigo: nil)
        }
        revisar(contar("Empresa", b) == 1 && contar("Venta", b) == 1 && contar("Linea", b) == 1, "no quedó solo el real")
        revisar(try b.ctx.fetch(Contacto.fetchRequest()).first?.nombre == "Ana", "quitó el equivocado")
        let n = try base()
        if let copia { _ = try Respaldo.restaurar(copia, codigo: nil, ctx: n.ctx) }
        revisar(try n.ctx.fetch(Contacto.fetchRequest()).map(\.nombre) == ["Ejemplo"] && contar("Linea", n) == 1, "la copia apartada no sirve")
    }

    private static func pinNuevo() throws {
        let b = try base(); let u = Usuario(context: b.ctx)
        u.id = UUID()
        PIN.asignar("1111", a: u); PIN.asignar("2580", a: u)
        revisar(PIN.verificar("2580", de: u) && !PIN.verificar("1111", de: u), "PIN")
        PIN.quitar(u)
        revisar(PIN.falta(u) && !PIN.verificar("2580", de: u), "el PIN restablecido sigue sirviendo")
        revisar(!Biometria.debeUsar(u), "deja entrar con la cara sin haber creado PIN")
    }

    private static func volumen() throws {
        let b = try base()
        let clientes = (0..<50).map { contacto(b, "C\($0)") }
        for i in 0..<5000 {
            let v = b.repo.nuevaVenta()
            v.id = UUID(); v.folio = 1_000_000 + Int64(i) + 1; v.estado = Estado.activa
            v.fecha = .now.addingTimeInterval(Double(-i) * 1800); v.total = 100; v.cliente = clientes[i % 50]
        }
        try b.repo.guardar()
        b.ctx.reset()
        let inicio = Date()
        _ = CierreDia.calcular(.now, ctx: b.ctx)
        let total = try b.ctx.fetch(Contacto.fetchRequest()).reduce(Decimal(0)) { $0 + $1.saldo }
        let tardo = Date().timeIntervalSince(inicio)
        revisar(total == 500_000, "total \(total)")
        revisar(tardo < 1.5, String(format: "tardó %.1f s", tardo))
    }

    private static func cajaPorForma() throws {
        let b = try base(); let c = contacto(b, "Ana"), p = contacto(b, "Rancho", .proveedor)
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 1000, .transferencia), repo: b.repo)
        let cancelada = try OperacionesNota.guardar(venta: nil, datos(c, pago: 700, .tarjeta), repo: b.repo)
        try OperacionesNota.cancelar(venta: cancelada, repo: b.repo)
        try OperacionesNota.guardar(compra: nil, datos(p, pago: 800, .cheque), repo: b.repo)
        let g = Gasto(context: b.ctx)
        g.id = UUID(); g.fecha = .now; g.estado = Estado.activa
        g.monto = 100; g.formaPago = FormaPago.transferencia.rawValue
        try b.repo.guardar()
        let r = CierreDia.calcular(.now, ctx: b.ctx)
        func ver(_ f: FormaPago, _ entro: Decimal, _ salio: Decimal) {
            let x = r.porForma.first { $0.forma == f }
            revisar(x?.entro == entro && x?.salio == salio, "\(f.titulo): \(x?.entro ?? -1) / \(x?.salio ?? -1)")
        }
        ver(.efectivo, 400, 0); ver(.transferencia, 1000, 100); ver(.cheque, 0, 800); ver(.tarjeta, 0, 0)
        revisar(r.deberiaHaber == 400, "el cajón cambió: \(r.deberiaHaber)")
        revisar(r.porForma.reduce(Decimal(0)) { $0 + $1.entro } == r.cobrado, "no suma lo cobrado")
    }

    /// Escucha como lo hace una lista abierta.
    private final class Oyente: NSObject, NSFetchedResultsControllerDelegate {
        var avisos = 0
        func controllerDidChangeContent(_ controller: NSFetchedResultsController<any NSFetchRequestResult>) { avisos += 1 }
    }

    private static func saldoEnPantalla() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        let pedido = Contacto.fetchRequest()
        pedido.sortDescriptors = [NSSortDescriptor(key: "nombre", ascending: true)]
        let lista = NSFetchedResultsController(fetchRequest: pedido, managedObjectContext: b.ctx,
                                               sectionNameKeyPath: nil, cacheName: nil)
        let oyente = Oyente()
        lista.delegate = oyente
        try lista.performFetch()
        try OperacionesNota.cancelar(venta: v, repo: b.repo)
        b.ctx.processPendingChanges()
        print("Sin refresco, la lista de clientes recibió \(oyente.avisos) avisos al cancelar")
        oyente.avisos = 0
        RefrescoSaldos.refrescar([v.objectID], ctx: b.ctx)
        revisar(oyente.avisos > 0, "la lista de clientes no se enteró")
        revisar(c.saldo == 0, "saldo \(c.saldo)")
        revisar(!b.ctx.hasChanges, "el refresco dejó cambios sin guardar")
    }

    private static func creditoDelDia() throws {
        let b = try base(); let c = contacto(b, "Ana"), viejo = contacto(b, "Beto")
        try OperacionesNota.guardar(venta: nil, datos(c, kilos: 100, pago: 0, .efectivo), repo: b.repo)
        let a = Abono(context: b.ctx)
        a.id = UUID(); a.contacto = viejo; a.monto = 8000; a.direccion = "cobro"
        a.formaPago = "efectivo"; a.fecha = .now; a.estado = Estado.activa
        try b.repo.guardar()
        revisar(CierreDia.calcular(.now, ctx: b.ctx).aCredito == 10_000, "a crédito \(CierreDia.calcular(.now, ctx: b.ctx).aCredito)")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .cheque), repo: b.repo)
        revisar(CierreDia.calcular(.now, ctx: b.ctx).aCredito == 10_600, "con pago parcial")
    }

    private static func ticketCuadra() throws {
        let b = try base(); let c = contacto(b, "Ana")
        var d = datos(c, kilos: 50, pago: 0, .efectivo)
        d.fecha = Date.now.addingTimeInterval(-86_400)
        try OperacionesNota.guardar(venta: nil, d, repo: b.repo)
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        func ver(_ t: String) -> String? { Reportes.ticket(v).totales.first { $0.0 == t }?.1 }
        revisar(ver("Saldo anterior") == Decimal(5000).dinero, "anterior \(ver("Saldo anterior") ?? "falta")")
        revisar(ver("Pagó") == Decimal(-400).dinero, "pagó \(ver("Pagó") ?? "falta")")
        revisar(ver("Saldo actual") == Decimal(5600).dinero, "actual \(ver("Saldo actual") ?? "falta")")
        revisar(ver("Otros movimientos") == nil, "sobra una línea")
    }

    private static func preguntarPagos() throws {
        revisar(AccionesChat.forma("Pablo abonó 500 con tarjeta") == .tarjeta, "tarjeta")
        revisar(AccionesChat.forma("Pablo abonó 500") == .efectivo, "sin decir forma")
        revisar(AccionesChat.formaMencionada("500 por transferencia") == .transferencia, "transferencia")
        let b = try base(); let c = contacto(b, "Rancho")
        c.tipo = Contacto.ambos
        revisar(AccionesChat.lado(c, aProveedor: true) == .proveedor, "pago a quien es ambos")
        revisar(AccionesChat.lado(c, aProveedor: false) == .cliente, "cobro a quien es ambos")
        revisar(MensajeCobro.whatsapp("8112345678", "R&B + 1")?.absoluteString.contains("R%26B%20%2B%201") == true, "WhatsApp corta el texto")
    }

    private static func respaldoSinPIN() throws {
        let b = try base(); let u = Usuario(context: b.ctx)
        u.id = UUID(); u.nombre = "Memo"; PIN.asignar("2580", a: u)
        try b.repo.guardar()
        let archivo = try Respaldo.exportar(ctx: b.ctx, codigo: nil)
        let texto = String(decoding: try JSONSerialization.data(withJSONObject: Respaldo.contenido(ctx: b.ctx)), as: UTF8.self)
        revisar(texto.contains("Memo") && !texto.contains("pinHash") && !texto.contains("pinSal"), "trae datos del PIN")
        let n = try base()
        _ = try Respaldo.restaurar(archivo, codigo: nil, ctx: n.ctx)
        let memo = try n.ctx.fetch(Usuario.fetchRequest()).first
        revisar(memo?.nombre == "Memo" && memo.map { PIN.falta($0) } == true, "no pide crear el PIN")
        revisar(PIN.verificar("2580", de: u), "exportar tocó el PIN de este equipo")
    }

    private static func respaldoMasNuevo() throws {
        let b = try base()
        let archivo = Data(#"{"version":1,"Contacto":[],"Mermas":[{"id":"1"}]}"#.utf8)
        do { _ = try Respaldo.revisar(archivo, ctx: b.ctx); revisar(false, "lo aceptó") } catch {}
    }

    private static func permisosDueno() throws {
        let b = try base()
        func persona(_ n: String) -> Usuario { let u = Perfiles.crear(nombre: n, ctx: b.ctx); PIN.asignar("2580", a: u); return u }
        let papa = persona("Papá"), primo = persona("Primo")
        try b.repo.guardar()
        revisar(Perfiles.puede(primo, ctx: b.ctx), "sin admin, alguien quedó bloqueado")
        try Perfiles.hacerDueno(papa, true, por: papa, ctx: b.ctx)
        revisar(Perfiles.puede(papa, ctx: b.ctx) && !Perfiles.puede(primo, ctx: b.ctx) && !Perfiles.puede(nil, ctx: b.ctx), "permisos")
        func niega(_ que: String, _ accion: () throws -> Void) {
            do { try accion(); revisar(false, "dejó: \(que)") } catch { revisar(error is Perfiles.ErrorPermiso, "\(error)") }
        }
        niega("restablecer") { try Perfiles.restablecerPIN(papa, por: primo, ctx: b.ctx) }
        niega("desactivar") { try Perfiles.desactivar(papa, por: primo, ctx: b.ctx) }
        niega("nombrarse admin") { try Perfiles.hacerDueno(primo, true, por: primo, ctx: b.ctx) }
        niega("quedarse sin admin") { try Perfiles.hacerDueno(papa, false, por: papa, ctx: b.ctx) }
        revisar(PIN.verificar("2580", de: papa) && papa.activo && !b.ctx.hasChanges, "cambió algo")
        try Perfiles.restablecerPIN(primo, por: papa, ctx: b.ctx)
        revisar(PIN.falta(primo), "el admin no pudo restablecer")
        try Perfiles.hacerDueno(primo, true, por: papa, ctx: b.ctx)
        try Perfiles.hacerDueno(papa, false, por: primo, ctx: b.ctx)
        revisar(Perfiles.duenos(ctx: b.ctx) == [primo], "relevo")
        let n = try base()
        _ = try Respaldo.restaurar(Respaldo.exportar(ctx: b.ctx, codigo: nil), codigo: nil, ctx: n.ctx)
        revisar(Perfiles.duenos(ctx: n.ctx).map(\.nombre) == ["Primo"], "el respaldo perdió al admin")
        // Olvido del PIN del admin sin el código.
        defer { PIN.retirarSolicitud(primo) }
        revisar(!PIN.solicitudLista(primo), "sin pedirlo")
        PIN.solicitar(primo)
        revisar(!PIN.solicitudLista(primo) && PIN.solicitudLista(primo, ahora: .now.addingTimeInterval(86_401)), "la espera de 24 horas")
    }

    private static func intentosPIN() throws {
        let b = try base(); let u = Usuario(context: b.ctx)
        u.id = UUID()
        defer { PIN.limpiarFallos(u) }
        for _ in 1...4 { PIN.registrarFallo(u) }
        revisar(PIN.bloqueadoPor(u) == 0, "bloqueó antes de cinco")
        PIN.registrarFallo(u)
        revisar((25...30).contains(PIN.bloqueadoPor(u)), "espera \(PIN.bloqueadoPor(u))")
        revisar(UserDefaults.standard.dictionary(forKey: "pinFallos")?[u.id?.uuidString ?? ""] != nil, "no quedó guardado")
        revisar(PIN.espera(fallos: 6) == 60 && PIN.espera(fallos: 99) == 900, "la espera no crece")
        PIN.limpiarFallos(u)
        revisar(PIN.bloqueadoPor(u) == 0, "no se limpia")
    }

    private static func respaldoCifrado() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        let codigo = CofreRespaldo.nuevoCodigo()
        revisar(codigo.count == CofreRespaldo.largo && codigo != CofreRespaldo.nuevoCodigo(), "código débil")
        let archivo = try Respaldo.exportar(ctx: b.ctx, codigo: codigo)
        revisar(!String(decoding: archivo, as: UTF8.self).contains("Ana"), "se lee sin código")
        let n = try base()
        func falla(_ codigo: String?, _ data: Data, _ esperado: ErrorRespaldo) {
            do { _ = try Respaldo.restaurar(data, codigo: codigo, ctx: n.ctx); revisar(false, "entró: \(esperado)") }
            catch { revisar(error as? ErrorRespaldo == esperado, "\(error)") }
        }
        falla(nil, archivo, .necesitaCodigo)
        falla(CofreRespaldo.nuevoCodigo(), archivo, .codigoIncorrecto)
        var sobre = try JSONSerialization.jsonObject(with: archivo) as? [String: Any] ?? [:]
        var caja = Data(base64Encoded: sobre["contenido"] as? String ?? "") ?? Data()
        caja[caja.count / 2] ^= 1
        sobre["contenido"] = caja.base64EncodedString()
        falla(codigo, try JSONSerialization.data(withJSONObject: sobre), .codigoIncorrecto)
        // Escrito a mano: con guiones y en minúsculas.
        _ = try Respaldo.restaurar(archivo, codigo: CofreRespaldo.legible(codigo).lowercased(), ctx: n.ctx)
        revisar(try n.ctx.fetch(Contacto.fetchRequest()).first?.saldo == 600, "saldo")
    }

    private static func respaldoAntiguo() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        var raiz = try Respaldo.contenido(ctx: b.ctx)
        for k in ["esquema", "app", "negocioID", "demo", "parcial", "conteos", "control"] { raiz[k] = nil }
        raiz["version"] = 1
        for e in Respaldo.entidades {
            raiz[e] = (raiz[e] as? [[String: Any]] ?? []).map { $0.filter { !["versionRegistro", "revision", "modificadoEn"].contains($0.key) } }
        }
        let n = try base()
        _ = try Respaldo.restaurar(JSONSerialization.data(withJSONObject: raiz), codigo: nil, ctx: n.ctx)
        revisar(try n.ctx.fetch(Contacto.fetchRequest()).first?.saldo == 600, "saldo")
        revisar(try n.ctx.fetch(Venta.fetchRequest()).first?.lineasArray.count == 1, "renglones")
    }

    private static func respaldoAjeno() throws {
        let b = try base(), n = try base()
        for (x, nombre) in [(b, "Uno"), (n, "Dos")] {
            let e = Empresa(context: x.ctx); e.id = UUID(); e.nombre = nombre; e.creadoEn = .now
            contacto(x, "Ana de \(nombre)").empresa = e
            try x.repo.guardar()
        }
        let archivo = try Respaldo.exportar(ctx: b.ctx, codigo: nil)
        do { _ = try Respaldo.restaurar(archivo, codigo: nil, ctx: n.ctx); revisar(false, "mezcló dos negocios") }
        catch { revisar(error as? ErrorRespaldo == .otroNegocio("Uno"), "\(error)") }
        revisar(contar("Contacto", n) == 1, "entró algo")
        // Un equipo recién creado, todavía vacío, sí toma la identidad del negocio.
        let v = try base()
        let e = Empresa(context: v.ctx); e.id = UUID(); e.nombre = "Nuevo"; e.creadoEn = .now
        try v.repo.guardar()
        _ = try Respaldo.restaurar(archivo, codigo: nil, ctx: v.ctx)
        revisar(e.id == (try b.ctx.fetch(Empresa.fetchRequest()).first?.id) && e.nombre == "Uno", "no tomó la identidad")
        var raiz = try Respaldo.contenido(ctx: b.ctx)
        raiz["demo"] = true
        let vacia = try base()
        do { _ = try Respaldo.restaurar(empaquetar(raiz), codigo: nil, ctx: vacia.ctx); revisar(false, "aceptó la demostración") }
        catch { revisar(error as? ErrorRespaldo == .demostracion || PersistenceController.shared.enDemo, "\(error)") }
    }

    private static func respaldoIncompleto() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        let completo = try Respaldo.contenido(ctx: b.ctx)
        func probar(_ que: String, _ cambio: (inout [String: Any]) -> Void) throws {
            var raiz = completo
            cambio(&raiz)
            let n = try base()
            do { _ = try Respaldo.restaurar(empaquetar(raiz), codigo: nil, ctx: n.ctx); revisar(false, "aceptó: \(que)") } catch {}
            revisar(contar("Contacto", n) == 0 && !n.ctx.hasChanges, "dejó algo: \(que)")
        }
        try probar("faltan ventas") { $0["Venta"] = [] }
        try probar("falta el cliente, sin conteos") { $0["Contacto"] = []; $0["conteos"] = nil }
        try probar("un importe cambiado") {
            var v = $0["Venta"] as? [[String: Any]] ?? []
            v[0]["total"] = "999"
            $0["Venta"] = v
        }
    }

    /// Lo que deja la sincronización cuando dos equipos editan sin internet: los renglones de ambos.
    private static func edicionSimultanea() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, kilos: 15, pago: 0, .efectivo), repo: b.repo)
        let otra = Linea(context: b.ctx)
        otra.id = UUID(); otra.producto = "cuartoRes"; otra.cuartos = 1; otra.kilos = 12; otra.precioKilo = 100; otra.importe = 1200
        otra.revision = UUID(); otra.venta = v
        try b.repo.guardar()
        revisar(v.lineasArray.count == 1 && v.lineasArray.first?.importe == 1500, "contó los dos renglones")
        revisar(Calculos.existenciaCuartos(ctx: b.ctx) == -1, "inventario \(Calculos.existenciaCuartos(ctx: b.ctx))")
        revisar(Calculos.utilidad(mes: .now, ctx: b.ctx).ventas == 1500, "utilidad")
        revisar(Integridad.notasPorRevisar(desde: .distantPast, ctx: b.ctx).count == 1, "no avisó")
        // Al abrirla y guardarla queda resuelta.
        try OperacionesNota.guardar(venta: v, datos(c, kilos: 15, pago: 0, .efectivo), repo: b.repo)
        revisar(contar("Linea", b) == 1 && Integridad.notasPorRevisar(desde: .distantPast, ctx: b.ctx).isEmpty, "no se resolvió")
    }

    private static func edicionVieja() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 0, .efectivo), repo: b.repo)
        let leida = v.versionRegistro
        try OperacionesNota.guardar(venta: v, datos(c, kilos: 12, pago: 0, .efectivo), repo: b.repo)
        revisar(v.versionRegistro > leida, "la versión no subió")
        var d = datos(c, kilos: 20, pago: 0, .efectivo)
        d.versionLeida = leida
        do { try OperacionesNota.guardar(venta: v, d, repo: b.repo); revisar(false, "la encimó") } catch {}
        revisar(v.total == 1200 && contar("Linea", b) == 1, "cambió algo")
        let vc = c.versionRegistro
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 0, .efectivo), repo: b.repo)
        revisar(c.versionRegistro == vc, "una venta nueva cambió la versión del cliente")
    }

    private static func canceladaNoRevive() throws {
        let b = try base(); let c = contacto(b, "Ana")
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 1000, .efectivo), repo: b.repo)
        let antes = try Respaldo.exportar(ctx: b.ctx, codigo: nil)
        try OperacionesNota.cancelar(venta: v, repo: b.repo)
        do { try OperacionesNota.guardar(venta: v, datos(c, pago: 0, .efectivo), repo: b.repo); revisar(false, "dejó editar una cancelada") } catch {}
        // Llega de otro equipo una edición hecha antes de saber que se canceló.
        v.estado = Estado.editada
        try b.repo.guardar()
        revisar(Integridad.reaplicarCancelaciones(ctx: b.ctx) == 1 && v.estado == Estado.cancelada, "revivió")
        try b.repo.guardar()
        revisar(c.saldo == 0, "saldo \(c.saldo)")
        // Un respaldo de cuando estaba activa tampoco la revive.
        _ = try Respaldo.restaurar(antes, codigo: nil, ctx: b.ctx)
        revisar(v.estado == Estado.cancelada && c.saldo == 0 && contar("Venta", b) == 1, "la revivió el respaldo")
        // Y al revés: el respaldo sabe que se canceló y este equipo no.
        let n = try base()
        _ = try Respaldo.restaurar(antes, codigo: nil, ctx: n.ctx)
        _ = try Respaldo.restaurar(Respaldo.exportar(ctx: b.ctx, codigo: nil), codigo: nil, ctx: n.ctx)
        revisar(try n.ctx.fetch(Venta.fetchRequest()).first?.estado == Estado.cancelada, "no aplicó la cancelación")
        revisar(try n.ctx.fetch(Contacto.fetchRequest()).first?.saldo == 0, "el pago cancelado sigue contando")
    }

    private static func registrosRepetidos() throws {
        let b = try base(); let c = contacto(b, "Ana")
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 400, .efectivo), repo: b.repo)
        // Todo otra vez, con los mismos identificadores: lo que pasaría al sincronizar dos restauraciones.
        for nombre in Respaldo.entidades {
            for o in try b.ctx.fetch(NSFetchRequest<NSManagedObject>(entityName: nombre)) {
                let doble = NSManagedObject(entity: o.entity, insertInto: b.ctx)
                for campo in o.entity.attributesByName.keys where campo != "copia" { doble.setValue(o.value(forKey: campo), forKey: campo) }
                for (campo, rel) in o.entity.relationshipsByName where !rel.isToMany { doble.setValue(o.value(forKey: campo), forKey: campo) }
            }
        }
        try b.repo.guardar()
        revisar(contar("Venta", b) == 2 && contar("Linea", b) == 2, "no se armó la prueba")
        Integridad.unirRepetidos(ctx: b.ctx)
        try b.repo.guardar()
        for e in ["Contacto", "Venta", "Linea", "Abono"] { revisar(contar(e, b) == 1, "\(e): \(contar(e, b))") }
        let queda = try b.ctx.fetch(Contacto.fetchRequest()).first
        revisar(queda?.saldo == 600, "saldo \(queda?.saldo ?? -1)")
        revisar(try b.ctx.fetch(Venta.fetchRequest()).first?.lineasArray.count == 1, "la nota perdió su renglón")
        revisar(Integridad.unirRepetidos(ctx: b.ctx) == 0, "no es repetible")
    }

    private static func saldoAmbos() throws {
        let b = try base(); let c = contacto(b, "Rancho")
        c.tipo = Contacto.ambos
        try OperacionesNota.guardar(venta: nil, datos(c, kilos: 100, pago: 0, .efectivo), repo: b.repo)
        try OperacionesNota.guardar(compra: nil, datos(c, kilos: 40, pago: 0, .efectivo), repo: b.repo)
        revisar(c.saldo == 6000 && c.saldoEn(.cliente) == 6000 && c.saldoEn(.proveedor) == -6000, "neto \(c.saldo)")
        revisar(c.saldoComo(.cliente) == 10_000 && c.saldoComo(.proveedor) == 4000, "por lado")
        revisar(Consultas.saldoDe(c).contains("te debe \(Decimal(6000).dinero)"), Consultas.saldoDe(c))
        let p = contacto(b, "Ganadera", .proveedor)
        try OperacionesNota.guardar(compra: nil, datos(p, kilos: 50, pago: 0, .efectivo), repo: b.repo)
        revisar(Consultas.saldoDe(p).hasPrefix("Le debemos"), Consultas.saldoDe(p))
    }

    private static func restoDelDia() throws {
        let b = try base(); let c = contacto(b, "Ana"), p = contacto(b, "Rancho", .proveedor)
        try OperacionesNota.guardar(compra: nil, datos(p, pago: 0, .efectivo), repo: b.repo)
        try OperacionesNota.guardar(venta: nil, datos(c, pago: 1200, .efectivo), repo: b.repo)
        let g = b.repo.nuevoGasto()
        g.id = UUID(); g.fecha = .now; g.estado = Estado.activa; g.monto = 100.10; g.formaPago = "efectivo"
        try b.repo.guardar()
        let r = CierreDia.calcular(.now, ctx: b.ctx)
        revisar(c.saldo == -200, "abono de más: \(c.saldo)")
        revisar(r.aCredito == 0 && r.pagadoAlMomento == 1200 && r.cobradoDeAntes == 0, "crédito \(r.aCredito)")
        revisar(r.deberiaHaber == Decimal(string: "1099.9"), "caja \(r.deberiaHaber)")
        revisar(Calculos.existenciaCuartos(ctx: b.ctx) == 0, "inventario")
        // Un cierre viejo no cambia porque paguen después.
        let v = try OperacionesNota.guardar(venta: nil, datos(c, pago: 0, .efectivo), repo: b.repo)
        let a = b.repo.nuevoAbono()
        a.id = UUID(); a.contacto = c; a.monto = 1000; a.direccion = "cobro"; a.estado = Estado.activa
        a.fecha = .now.addingTimeInterval(86_400 * 2); a.venta = v
        try b.repo.guardar()
        revisar(CierreDia.calcular(.now, ctx: b.ctx).aCredito == 1000, "un pago de otro día cambió el cierre")
    }

    private static func medirRespaldo() throws {
        let b = try base()
        let clientes = (0..<40).map { contacto(b, "C\($0)") }
        for i in 0..<2000 {
            let v = b.repo.nuevaVenta()
            v.id = UUID(); v.folio = 1_000_000 + Int64(i) + 1; v.estado = Estado.activa; v.revision = UUID()
            v.fecha = .now.addingTimeInterval(Double(-i) * 1800); v.total = 200; v.cliente = clientes[i % 40]
            for k in 0..<2 {
                let l = b.repo.nuevaLinea()
                l.id = UUID(); l.producto = "puerco"; l.orden = Int16(k); l.kilos = 1; l.precioKilo = 100; l.importe = 100
                l.revision = v.revision; l.venta = v
            }
            Registro.anotar(b.ctx, accion: "creó", entidad: "Venta", referencia: v.id, folio: v.folio, detalle: "Venta de prueba")
        }
        try b.repo.guardar()
        b.ctx.reset()
        var t = Date()
        let archivo = try Respaldo.exportar(ctx: b.ctx, codigo: nil)
        let exportar = Date().timeIntervalSince(t)
        let n = try base()
        t = Date()
        _ = try Respaldo.restaurar(archivo, codigo: nil, ctx: n.ctx)
        medidas.append(String(format: "MEDIDO: 8,040 registros · exportar %.2f s · restaurar %.2f s · %.1f MB",
                              exportar, Date().timeIntervalSince(t), Double(archivo.count) / 1_048_576))
        revisar(contar("Linea", n) == 4000, "faltan renglones")
    }

    private static func respaldoNoSePisa() throws {
        revisar(RespaldoAutomatico.sospechoso(antes: 12, ahora: 1), "pisaría una copia buena")
        revisar(!RespaldoAutomatico.sospechoso(antes: 12, ahora: 13), "bloqueó una copia normal")
        revisar(!RespaldoAutomatico.sospechoso(antes: 0, ahora: 1), "bloqueó un negocio nuevo")
    }

    private static func migracion(desde version: Int) throws {
        guard let momd = Bundle.main.url(forResource: "Negocio", withExtension: "momd"),
              let viejo = NSManagedObjectModel(contentsOf: momd.appendingPathComponent("Negocio \(version).mom"))?.copy() as? NSManagedObjectModel
        else { fallas.append("no está la versión \(version)"); return }
        // Sin clases propias, para no confundir a Core Data con las de la versión actual.
        for e in viejo.entities { e.managedObjectClassName = "NSManagedObject" }
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent("prueba-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let url = carpeta.appendingPathComponent("vieja.sqlite")
        do {
            let co = NSPersistentStoreCoordinator(managedObjectModel: viejo)
            let store = try co.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url)
            let ctx = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
            ctx.persistentStoreCoordinator = co
            let c = NSEntityDescription.insertNewObject(forEntityName: "Contacto", into: ctx)
            c.setValue("Ana", forKey: "nombre"); c.setValue("cliente", forKey: "tipo")
            let v = NSEntityDescription.insertNewObject(forEntityName: "Venta", into: ctx)
            v.setValue(NSDecimalNumber(value: 1234), forKey: "total"); v.setValue(c, forKey: "cliente")
            v.setValue("activa", forKey: "estado"); v.setValue(1_000_001, forKey: "folio")
            try ctx.save()
            try co.remove(store)
        }
        let co = NSPersistentStoreCoordinator(managedObjectModel: PersistenceController.modelo)
        let store = try co.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: [
            NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true
        ])
        let ctx = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        ctx.persistentStoreCoordinator = co
        let ventas = try ctx.fetch(Venta.fetchRequest())
        revisar(ventas.count == 1 && ventas.first?.cliente?.nombre == "Ana", "se perdió la venta")
        revisar(ventas.first?.cliente?.saldo == 1234, "saldo")
        try co.remove(store)
    }
}
#endif
