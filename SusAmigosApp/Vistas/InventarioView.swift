//
//  InventarioView.swift
//  Existencia de canales/cuartos y movimiento de los últimos días.
//  Existencia = cuartos comprados − cuartos vendidos (sin contar canceladas).
//

import SwiftUI
import CoreData
import Charts

/// "1 cuarto" / "5 cuartos"
func cuartosTexto(_ n: Int) -> String { n == 1 || n == -1 ? "\(n) cuarto" : "\(n) cuartos" }

enum Canales {
    /// 9 cuartos → "2 canales y 1/4". Negativos: "−2 canales y 1/4" (faltan).
    /// 2/4 se dice "1/2".
    private static func fraccion(_ r: Int) -> String { r == 2 ? "1/2" : "\(r)/4" }

    static func texto(_ cuartos: Int) -> String {
        if cuartos < 0 { return "−" + texto(-cuartos) }
        let c = cuartos / 4, r = cuartos % 4
        let canales = c == 1 ? "1 canal" : "\(c) canales"
        switch (c, r) {
        case (0, 0): return "0 canales"
        case (_, 0): return canales
        case (0, _): return "\(fraccion(r)) de canal"
        default: return "\(canales) y \(fraccion(r))"
        }
    }
}

struct InventarioView: View {
    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(
        format: "producto == 'cuartoRes' AND ((venta != nil AND venta.estado != 'cancelada') OR (compra != nil AND compra.estado != 'cancelada'))"),
        animation: .default)
    private var lineas: FetchedResults<Linea>

    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "producto == 'puerco'"))
    private var lineasPuerco: FetchedResults<Linea>

    @State private var dias = 1

    private var periodo: String { dias == 1 ? "hoy" : "\(dias) días" }
    private let cal = Calendar.current

    private func detalle(_ l: Linea) -> String {
        let tipo = l.compra != nil ? "Compra" : "Venta"
        let folio: Int64 = l.compra?.folio ?? l.venta?.folio ?? 0
        let dia = fecha(l).formatted(.dateTime.day().month(.abbreviated))
        return "\(tipo) #\(Folios.texto(folio)) · \(dia) · \(l.kilos.valor.kg)"
    }

    private func fecha(_ l: Linea) -> Date { l.venta?.fecha ?? l.compra?.fecha ?? .distantPast }
    private func cuartos(_ ls: [Linea]) -> Int { ls.cuartosRes }

    private var entradas: [Linea] { lineas.filter { $0.compra != nil && $0.vigente } }
    private var salidas: [Linea] { lineas.filter { $0.venta != nil && $0.vigente } }
    private var existencia: Int { cuartos(entradas) - cuartos(salidas) }
    private var kilosExistencia: Decimal { entradas.kilosTotal - salidas.kilosTotal }
    private var puercoKg: Decimal {
        var t: Decimal = 0
        for l in lineasPuerco where l.vigente {
            if let c = l.compra, c.estado != Estado.cancelada { t += l.kilos.valor }
            if let v = l.venta, v.estado != Estado.cancelada { t -= l.kilos.valor }
        }
        return t
    }

    private var serie: [MovDia] {
        var res: [MovDia] = []
        for i in (0..<dias).reversed() {
            let fecha = cal.date(byAdding: .day, value: -i, to: .now) ?? .now
            let d = cal.startOfDay(for: fecha)
            let e = entradas.filter { cal.isDate(self.fecha($0), inSameDayAs: d) }.cuartosRes
            let s = salidas.filter { cal.isDate(self.fecha($0), inSameDayAs: d) }.cuartosRes
            res.append(MovDia(dia: d, tipo: "Entraron", cuartos: e))
            res.append(MovDia(dia: d, tipo: "Salieron", cuartos: s))
        }
        return res
    }
    private func sumaSerie(_ tipo: String) -> Int {
        var t = 0
        for m in serie where m.tipo == tipo { t += m.cuartos }
        return t
    }
    private var entradasPeriodo: Int { sumaSerie("Entraron") }
    private var salidasPeriodo: Int { sumaSerie("Salieron") }
    /// Promedio de cuartos vendidos por día en los últimos 7 días (no depende del periodo elegido).
    private var promedioDiario: Double {
        let desde = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: .now)) ?? .now
        let vendidos = salidas.filter { fecha($0) >= desde }.cuartosRes
        return Double(vendidos) / 7
    }
    private var diasAlcanza: String {
        guard existencia > 0 else { return "Sin existencia" }
        guard promedioDiario > 0 else { return "—" }
        return String(format: "%.1f días", Double(existencia) / promedioDiario)
    }

    private var ultimos: [Linea] { lineas.filter(\.vigente).sorted { fecha($0) > fecha($1) }.prefix(12).map { $0 } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Picker("Periodo", selection: $dias) {
                        Text("Hoy").tag(1)
                        Text("7 días").tag(7)
                        Text("15 días").tag(15)
                        Text("30 días").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    // Existencia en una tarjeta grande (con puerco y "alcanza para"),
                    // y entradas/salidas en dos columnas: así no queda ningún hueco.
                    ResumenDia(titulo: "En existencia", total: Canales.texto(existencia),
                               icono: "square.split.2x2.fill", color: existencia < 0 ? .red : .green,
                               datos: [
                                   DatoResumen(titulo: "cuartos", valor: "\(existencia)",
                                               detalle: "\(kilosExistencia.kg) aprox."),
                                   DatoResumen(titulo: "alcanza para", valor: diasAlcanza,
                                               detalle: String(format: "%.1f cuartos/día", promedioDiario)),
                                   DatoResumen(titulo: "puerco", valor: puercoKg.kg,
                                               detalle: "comprado − vendido"),
                               ])
                    HStack(spacing: 10) {
                        Tarjeta(titulo: "Entraron (\(periodo))", valor: Canales.texto(entradasPeriodo),
                                detalle: "\(cuartosTexto(entradasPeriodo)) comprados", icono: "arrow.down.circle.fill", color: .blue)
                        Tarjeta(titulo: "Salieron (\(periodo))", valor: Canales.texto(salidasPeriodo),
                                detalle: "\(cuartosTexto(salidasPeriodo)) vendidos", icono: "arrow.up.circle.fill", color: .orange)
                    }

                    if existencia < 0 {
                        Label("Hay más cuartos vendidos que comprados. Falta registrar alguna compra.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Panel(titulo: "Cuartos que entraron y salieron por día") {
                        Chart(serie) { m in
                            BarMark(x: .value("Día", m.dia, unit: .day), y: .value("Cuartos", m.cuartos))
                                .foregroundStyle(by: .value("Tipo", m.tipo))
                                .position(by: .value("Tipo", m.tipo))
                                .cornerRadius(3)
                        }
                        .chartForegroundStyleScale(["Entraron": Color.blue, "Salieron": Color.orange])
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day, count: dias > 14 ? 3 : 1)) {
                                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                            }
                        }
                        .frame(height: 200)
                    }

                    Panel(titulo: "Últimos movimientos") {
                        VStack(spacing: 0) {
                            if ultimos.isEmpty {
                                Text("Sin movimientos todavía").font(.callout).foregroundStyle(.secondary)
                            }
                            ForEach(ultimos) { l in
                                let entra = l.compra != nil
                                HStack(spacing: 10) {
                                    Image(systemName: entra ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                                        .foregroundStyle(entra ? .blue : .orange).font(.title3)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(((entra ? l.compra?.proveedor?.nombre : l.venta?.cliente?.nombre) ?? "—"))
                                            .lineLimit(1)
                                        Text(detalle(l))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text("\(entra ? "+" : "−")\(l.cuartos) ¼").bold().monospacedDigit()
                                        .foregroundStyle(entra ? .blue : .orange)
                                }
                                .font(.callout)
                                .padding(.vertical, 5)
                                Divider()
                            }
                        }
                    }
                }
                .padding(12)
            }
            .fondoApp()
            .navigationTitle("Inventario")
            .tituloCompacto()
            .botonAyuda("inventario")

        }
    }
}

struct MovDia: Identifiable {
    let dia: Date
    let tipo: String
    let cuartos: Int
    var id: String { "\(dia.timeIntervalSince1970)-\(tipo)" }
}
