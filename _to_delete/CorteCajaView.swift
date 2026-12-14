//
//  CorteCajaView.swift
//  Hacer el corte de caja del día.
//

import SwiftUI
import CoreData

struct CorteCajaView: View {
    let dia: Date
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var calc = CorteCaja.Calculo()
    @State private var fondo: Decimal = 0
    @State private var retiros: Decimal = 0
    @State private var porBilletes = true
    @State private var cantidades: [Decimal: Int] = [:]
    @State private var monedas: Decimal = 0
    @State private var contadoDirecto: Decimal = 0
    @State private var notas = ""
    @State private var imprimir = true

    private var esperado: Decimal { calc.esperado(fondo: fondo, retiros: retiros) }
    private var contado: Decimal {
        guard porBilletes else { return contadoDirecto }
        var t = monedas
        for d in CorteCaja.denominaciones { t += d * Decimal(cantidades[d] ?? 0) }
        return t
    }
    private var diferencia: Decimal { contado - esperado }
    private var colorDif: Color { diferencia == 0 ? .green : diferencia > 0 ? .blue : .red }
    private var textoDif: String {
        diferencia == 0 ? "Cuadra exacto" : diferencia > 0 ? "Sobran \(diferencia.dinero)" : "Faltan \((-diferencia).dinero)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    filaDinero("Fondo inicial", $fondo)
                    LabeledContent("+ Cobros en efectivo", value: calc.cobros.dinero)
                    LabeledContent("− Pagos a proveedores", value: calc.pagos.dinero)
                    LabeledContent("− Gastos en efectivo", value: calc.gastos.dinero)
                    filaDinero("− Retiros (lo que se sacó)", $retiros)
                    LabeledContent { Text(esperado.dinero).font(.headline).monospacedDigit() } label: {
                        Text("Debe haber").font(.headline)
                    }
                } header: {
                    Text("Lo que dice el sistema")
                } footer: {
                    Text("Vendido hoy \(calc.vendido.dinero). Cobros por transferencia o cheque (\(calc.noEfectivo.dinero)) no cuentan porque no están en la caja.")
                }

                Section {
                    Picker("Contar", selection: $porBilletes) {
                        Text("Por billetes").tag(true)
                        Text("Total").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if porBilletes {
                        ForEach(CorteCaja.denominaciones, id: \.self) { d in
                            HStack {
                                Text("$\(d.formatted())").monospacedDigit().frame(width: 64, alignment: .leading)
                                Stepper(value: Binding(get: { cantidades[d] ?? 0 }, set: { cantidades[d] = max(0, $0) }), in: 0...999) {
                                    HStack {
                                        CampoEntero(valor: Binding(get: { cantidades[d] ?? 0 }, set: { cantidades[d] = max(0, $0) }))
                                            .frame(width: 50).multilineTextAlignment(.trailing)
                                        Text("= \((d * Decimal(cantidades[d] ?? 0)).dinero)")
                                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                        filaDinero("Monedas", $monedas)
                    } else {
                        filaDinero("Efectivo contado", $contadoDirecto)
                    }
                    LabeledContent { Text(contado.dinero).font(.headline).monospacedDigit() } label: {
                        Text("Se contó").font(.headline)
                    }
                } header: { Text("Lo que hay en la caja") }

                Section {
                    Label(textoDif, systemImage: diferencia == 0 ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.title3.bold()).foregroundStyle(colorDif)
                    TextField(diferencia == 0 ? "Notas (opcional)" : "¿Por qué no cuadra? (opcional)", text: $notas, axis: .vertical)
                    Toggle("Imprimir ticket del corte", isOn: $imprimir)
                }
            }
            .formStyle(.grouped)
            .tecladoConListo()
            .navigationTitle("Corte de caja")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar corte", action: guardar).fontWeight(.semibold) }
            }
            .onAppear {
                calc = CorteCaja.calcular(dia, ctx: ctx)
                fondo = CorteCaja.fondoSugerido(antesDe: dia, ctx: ctx)
            }
        }
        .tamanoMac(560, 540)
    }

    private func filaDinero(_ titulo: String, _ valor: Binding<Decimal>) -> some View {
        LabeledContent(titulo) {
            HStack(spacing: 2) {
                Text("$").foregroundStyle(.secondary)
                CampoDecimal(valor: valor).multilineTextAlignment(.trailing).frame(maxWidth: 120)
            }
        }
    }

    private func guardar() {
        let c = Corte(context: ctx)
        PersistenceController.shared.asignar(c)
        c.id = UUID()
        let cal = Calendar.current
        // La fecha del corte es el día elegido (a la hora actual si es hoy).
        c.fecha = cal.isDateInToday(dia) ? .now : (cal.date(bySettingHour: 23, minute: 59, second: 0, of: dia) ?? dia)
        c.fondo = NSDecimalNumber(decimal: fondo)
        c.cobros = NSDecimalNumber(decimal: calc.cobros)
        c.pagos = NSDecimalNumber(decimal: calc.pagos)
        c.gastos = NSDecimalNumber(decimal: calc.gastos)
        c.retiros = NSDecimalNumber(decimal: retiros)
        c.esperado = NSDecimalNumber(decimal: esperado)
        c.contado = NSDecimalNumber(decimal: contado)
        c.diferencia = NSDecimalNumber(decimal: diferencia)
        if porBilletes {
            var lineas: [String] = []
            for d in CorteCaja.denominaciones where (cantidades[d] ?? 0) > 0 {
                lineas.append("\(cantidades[d]!) × $\(d.formatted())=\((d * Decimal(cantidades[d]!)).dinero)")
            }
            if monedas > 0 { lineas.append("Monedas=\(monedas.dinero)") }
            c.desglose = lineas.joined(separator: "\n")
        }
        c.notas = notas.isEmpty ? nil : notas
        c.estado = "activa"
        c.creadoPor = UsuarioActual.nombre
        c.creadoEn = .now
        Registro.anotar(ctx, accion: "creó", entidad: "Corte", referencia: c.id,
                        detalle: "Corte de caja: debe haber \(esperado.dinero), se contó \(contado.dinero) · \(textoDif)")
        try? ctx.save()
        if imprimir {
            let data = GeneradorPDF.generar(CorteCaja.reporte(c), formato: .ticket,
                                            negocio: PersistenceController.shared.empresaActual().nombre ?? "Sus Amigos")
            Impresora.imprimir(data, nombre: "Corte de caja", formato: .ticket)
        }
        dismiss()
    }
}

/// Tarjeta del corte ya hecho (en Caja).
struct FilaCorte: View {
    @ObservedObject var corte: Corte
    var body: some View {
        let dif = corte.diferencia.valor
        let color: Color = dif == 0 ? .green : dif > 0 ? .blue : .red
        HStack(spacing: 12) {
            Image(systemName: dif == 0 ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.title2).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(dif == 0 ? "Cuadró" : dif > 0 ? "Sobraron \(dif.dinero)" : "Faltaron \((-dif).dinero)")
                    .font(.headline).foregroundStyle(color)
                Text("Contado \(corte.contado.valor.dinero) de \(corte.esperado.valor.dinero) · \(corte.creadoPor ?? "—"), \((corte.creadoEn ?? .now).formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
