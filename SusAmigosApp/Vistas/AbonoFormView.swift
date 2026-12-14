//
//  AbonoFormView.swift
//  Registrar un abono: cliente que nos paga (cobro) o pago a un proveedor.
//  Los abonos se aplican a la deuda total, no a una nota.
//

import SwiftUI
import CoreData

struct AbonoFormView: View {
    let tipo: TipoContacto
    var contactoInicial: Contacto? = nil
    var abono: Abono? = nil
    /// Monto y forma ya llenados (por ejemplo, los que preparó el asistente).
    var montoInicial: Decimal = 0
    var formaInicial: FormaPago = .efectivo

    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var contacto: Contacto?
    @State private var monto: Decimal = 0
    @State private var forma: FormaPago = .efectivo
    @State private var fecha = Date()
    @State private var notas = ""
    @State private var elegir = false
    @FocusState private var enfocado: Bool

    private var esCobro: Bool { tipo == .cliente }
    /// Saldo sin contar este abono (si se está editando).
    private var saldoBase: Decimal {
        guard let c = contacto else { return 0 }
        var s = c.saldoEn(tipo)
        if let a = abono, a.contacto == c, a.estado != Estado.cancelada { s += a.monto.valor }
        return s
    }
    private var saldoDespues: Decimal { saldoBase - monto }
    private var valido: Bool { contacto != nil && monto > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 14) {
                selectorContacto

                VStack(spacing: 6) {
                    Text(esCobro ? "¿Cuánto pagó?" : "¿Cuánto le pagamos?")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text("$").font(.system(size: 34, weight: .semibold)).foregroundStyle(.secondary)
                        CampoDecimal(valor: $monto)
                            .textFieldStyle(.plain)
                            .font(.system(size: 40, weight: .bold).monospacedDigit())
                            .multilineTextAlignment(.center)
                            .focused($enfocado)
                            .frame(maxWidth: 260)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                    }
                    if contacto != nil && saldoBase > 0 {
                        HStack(spacing: 8) {
                            Button("Todo (\(saldoBase.dinero))") { monto = saldoBase }
                            Button("La mitad") { monto = (saldoBase / 2).redondeado }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.06)))

                Picker("Forma de pago", selection: $forma) {
                    ForEach(FormaPago.allCases) { Text($0 == .transferencia ? "Transf." : $0.titulo).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                HStack {
                    BotonFecha(fecha: $fecha, conHora: true)
                    TextField("Notas (opcional)", text: $notas).textFieldStyle(.roundedBorder)
                }

                if contacto != nil {
                    HStack(spacing: 10) {
                        Resumen(titulo: esCobro ? "Debía" : "Le debíamos", valor: saldoBase.dinero)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Resumen(titulo: "Queda", valor: saldoDespues.dinero,
                                color: saldoDespues > 0 ? .red : (saldoDespues < 0 ? .orange : .green))
                    }
                    if saldoDespues < 0 {
                        Label(esCobro ? "Queda saldo a favor del cliente" : "Queda saldo a nuestro favor",
                              systemImage: "info.circle").font(.caption).foregroundStyle(.orange)
                    }
                }
                }
                .padding(14)
            }
            .navigationTitle(abono == nil ? (esCobro ? "Registrar cobro" : "Registrar pago") : "Editar abono")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar).disabled(!valido)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .sheet(isPresented: $elegir) { SelectorContacto(tipo: tipo, seleccion: $contacto) }
            .onAppear(perform: cargar)
        }
        .formularioCentrado()
        .tamanoMac(460, 470)
    }

    private var selectorContacto: some View {
        Button { elegir = true } label: {
            HStack(spacing: 10) {
                if let c = contacto {
                    Avatar(foto: c.foto, nombre: c.nombre ?? "", tam: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.nombre ?? "").font(.headline)
                        if let n = c.negocio, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary) }
                    }
                } else {
                    Image(systemName: "person.crop.circle.badge.plus").font(.title2)
                    Text(esCobro ? "Elegir cliente" : "Elegir proveedor").font(.headline)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(abono != nil)
    }

    private func cargar() {
        if let a = abono {
            contacto = a.contacto
            monto = a.monto.valor
            forma = FormaPago(rawValue: a.formaPago ?? "") ?? .efectivo
            fecha = a.fecha ?? .now
            notas = a.notas ?? ""
        } else {
            contacto = contactoInicial
            if montoInicial > 0 { monto = montoInicial }
            forma = formaInicial
            enfocado = true
        }
    }

    private func guardar() {
        guard valido, let c = contacto else { return }
        if let a = abono {
            let antes = "\(a.monto.valor.dinero) \(a.formaPago ?? "")"
            a.monto = NSDecimalNumber(decimal: monto)
            a.formaPago = forma.rawValue
            a.fecha = fecha
            a.notas = notas
            a.estado = Estado.editada
            a.modificadoPor = UsuarioActual.nombre
            a.modificadoEn = .now
            Registro.anotar(ctx, accion: "editó", entidad: "Abono", referencia: a.id,
                            detalle: "Abono de \(c.nombre ?? ""): \(antes) → \(monto.dinero) \(forma.rawValue)")
        } else {
            let a = repo.nuevoAbono()
            a.id = UUID()
            a.contacto = c
            a.monto = NSDecimalNumber(decimal: monto)
            a.direccion = esCobro ? "cobro" : "pago"
            a.formaPago = forma.rawValue
            a.fecha = fecha
            a.notas = notas
            a.estado = Estado.activa
            a.creadoPor = UsuarioActual.nombre
            a.creadoEn = .now
            Registro.anotar(ctx, accion: "creó", entidad: "Abono", referencia: a.id,
                            detalle: "\(esCobro ? "Cobro a" : "Pago a") \(c.nombre ?? ""): \(monto.dinero) \(forma.titulo)")
        }
        try? repo.guardar()
        dismiss()
    }
}

extension Decimal {
    /// Redondea a 2 decimales.
    var redondeado: Decimal {
        var origen = self
        var r = Decimal()
        NSDecimalRound(&r, &origen, 2, .plain)
        return r
    }
}

enum Acciones {
    /// Cancela un abono dejando rastro en la bitácora.
    static func cancelar(_ a: Abono, ctx: NSManagedObjectContext) {
        a.estado = Estado.cancelada
        a.modificadoPor = UsuarioActual.nombre
        a.modificadoEn = .now
        Registro.anotar(ctx, accion: "canceló", entidad: "Abono", referencia: a.id,
                        detalle: "Abono de \(a.monto.valor.dinero) de \(a.contacto?.nombre ?? "")")
        try? ctx.save()
    }

    static func cancelar(_ g: Gasto, ctx: NSManagedObjectContext) {
        g.estado = Estado.cancelada
        g.modificadoPor = UsuarioActual.nombre
        g.modificadoEn = .now
        Registro.anotar(ctx, accion: "canceló", entidad: "Gasto", referencia: g.id,
                        detalle: "Gasto \(g.categoria ?? "") \(g.concepto ?? ""): \(g.monto.valor.dinero)")
        try? ctx.save()
    }
}

extension Acciones {
    /// Pagos que se registraron "al momento" junto con una nota (venta o compra).
    static func pagosDeNota(_ contacto: Contacto?, texto: String) -> [Abono] {
        ((contacto?.abonos as? Set<Abono>) ?? []).filter { $0.notas == texto && $0.estado != Estado.cancelada }
    }

    /// Al cancelar una nota también se cancela el pago que se capturó junto con ella
    /// (si no, el cliente quedaría con saldo a favor por un dinero que se le regresó).
    static func cancelarPagos(de contacto: Contacto?, texto: String, ctx: NSManagedObjectContext) {
        for a in pagosDeNota(contacto, texto: texto) {
            a.estado = Estado.cancelada
            a.modificadoPor = UsuarioActual.nombre
            a.modificadoEn = .now
            Registro.anotar(ctx, accion: "canceló", entidad: "Abono", referencia: a.id,
                            detalle: "Pago de \(a.monto.valor.dinero) junto con la nota cancelada (\(texto))")
        }
    }
}
