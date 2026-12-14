//
//  GastosView.swift
//  Gastos del mes por categoría, captura rápida, editar y cancelar.
//

import SwiftUI
import CoreData

struct GastosView: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @FetchRequest(sortDescriptors: [SortDescriptor(\Gasto.fecha, order: .reverse)],
                  predicate: Rango.meses(.now, anteriores: 1), animation: .default)
    private var gastos: FetchedResults<Gasto>
    @State private var mes = Calendar.current.inicioDeMes(.now)
    @State private var nuevo = false
    @State private var editar: Gasto?
    @State private var filtro: CategoriaGasto?
    private let cal = Calendar.current

    private var delMes: [Gasto] {
        gastos.filter { cal.isDate($0.fecha ?? .distantPast, equalTo: mes, toGranularity: .month) }
    }
    private var activos: [Gasto] { delMes.filter { $0.estado != Estado.cancelada } }
    private var visibles: [Gasto] {
        guard let f = filtro else { return delMes }
        return delMes.filter { $0.categoria == f.rawValue }
    }

    private func total(_ gs: [Gasto]) -> Decimal {
        var t: Decimal = 0
        for g in gs { t += g.monto.valor }
        return t
    }
    private func total(_ c: CategoriaGasto) -> Decimal { total(activos.filter { $0.categoria == c.rawValue }) }

    private var mesAnterior: Decimal {
        let anterior = cal.date(byAdding: .month, value: -1, to: mes) ?? mes
        return total(gastos.filter {
            $0.estado != Estado.cancelada && cal.isDate($0.fecha ?? .distantPast, equalTo: anterior, toGranularity: .month)
        })
    }

    private var porDia: [(Date, [Gasto])] {
        let grupos = Dictionary(grouping: visibles) { cal.startOfDay(for: $0.fecha ?? .distantPast) }
        return grupos.sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ResumenDia(titulo: "Gastos del mes", total: total(activos).dinero,
                               icono: "creditcard.fill", color: .red,
                               datos: [
                                   DatoResumen(titulo: "movimientos", valor: "\(activos.count)"),
                                   DatoResumen(titulo: "promedio", valor: promedio.dinero),
                                   DatoResumen(titulo: "mes anterior", valor: mesAnterior.dinero),
                               ])
                    categorias
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if delMes.isEmpty {
                    FilaVacia(titulo: "Sin gastos este mes", icono: "creditcard", detalle: "Registra uno con el botón +")
                }
                ForEach(porDia, id: \.0) { dia, lista in
                    Section {
                        ForEach(lista) { g in
                            fila(g)
                        }
                    } header: {
                        HStack {
                            Text(dia.formatted(.dateTime.weekday(.wide).day().month(.wide)).primeraMayuscula)
                            Spacer()
                            Text(total(lista.filter { $0.estado != Estado.cancelada }).dinero).monospacedDigit()
                        }
                    }
                }
            }
            .fondoApp()
            .navigationTitle("Gastos")
            .tituloCompacto()
            .toolbar {
                ToolbarItem(placement: .selectorFecha) { SelectorMes(mes: $mes) }
                ToolbarItem(placement: .primaryAction) {
                    Button { nuevo = true } label: { Label("Nuevo gasto", systemImage: "plus") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $nuevo) { GastoFormView(gasto: nil) }
            .onChange(of: mes) { _, m in gastos.nsPredicate = Rango.meses(m, anteriores: 1) }
            .sheet(item: $editar) { GastoFormView(gasto: $0) }
        }
    }

    private var promedio: Decimal {
        activos.isEmpty ? 0 : (total(activos) / Decimal(activos.count)).redondeado
    }

    /// Chips por categoría con su total; tocar uno filtra la lista.
    private var categorias: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
            ForEach(CategoriaGasto.allCases) { c in
                let activo = filtro == c
                Button { filtro = activo ? nil : c } label: {
                    HStack(spacing: 6) {
                        Image(systemName: c.icono).foregroundStyle(activo ? .white : c.color)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(c.titulo).font(.caption)
                            Text(total(c).dinero).font(.caption.bold()).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .foregroundStyle(activo ? .white : .primary)
                    .background(RoundedRectangle(cornerRadius: 9).fill(activo ? c.color : c.color.opacity(0.1)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func fila(_ g: Gasto) -> some View {
        let cat = CategoriaGasto(rawValue: g.categoria ?? "") ?? .otro
        let cancelado = g.estado == Estado.cancelada
        let forma = FormaPago(rawValue: g.formaPago ?? "")?.titulo ?? "Efectivo"
        let sub = "\(forma) · \(g.creadoPor ?? "—")" + (g.estado == Estado.editada ? " · editado" : "")
        return FilaIcono(icono: cat.icono, color: cat.color,
                         titulo: (g.concepto?.isEmpty == false ? g.concepto! : cat.titulo),
                         subtitulo: sub, monto: g.monto.valor.dinero, tachado: cancelado)
            .contentShape(Rectangle())
            .onTapGesture { if !cancelado { editar = g } }
            .contextMenu {
                if !cancelado {
                    Button("Editar") { editar = g }
                    Button("Cancelar gasto", role: .destructive) { Acciones.cancelar(g, ctx: ctx) }
                }
            }
            .swipeActions {
                if !cancelado {
                    Button("Cancelar", role: .destructive) { Acciones.cancelar(g, ctx: ctx) }
                }
            }
    }
}

struct GastoFormView: View {
    let gasto: Gasto?
    /// Valores ya llenados (por ejemplo, desde el asistente).
    var inicial: BorradorGasto? = nil
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var categoria: CategoriaGasto = .diesel
    @State private var concepto = ""
    @State private var monto: Decimal = 0
    @State private var forma: FormaPago = .efectivo
    @State private var fecha = Date()
    @FocusState private var enfocado: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(CategoriaGasto.allCases) { c in
                        let sel = categoria == c
                        Button { categoria = c; enfocado = true } label: {
                            VStack(spacing: 4) {
                                Image(systemName: c.icono).font(.title3)
                                Text(c.titulo).font(.caption.weight(.medium))
                            }
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundStyle(sel ? .white : c.color)
                            .background(RoundedRectangle(cornerRadius: 10).fill(sel ? c.color : c.color.opacity(0.1)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 4) {
                    Text("$").font(.system(size: 30, weight: .semibold)).foregroundStyle(.secondary)
                    CampoDecimal(valor: $monto)
                        .textFieldStyle(.plain)
                        .font(.system(size: 36, weight: .bold).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .focused($enfocado)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.06)))

                TextField(categoria == .otro ? "¿En qué se gastó?" : "Detalle (opcional)", text: $concepto)
                    .textFieldStyle(.roundedBorder)

                ViewThatFits(in: .horizontal) {
                    HStack { selectorForma; BotonFecha(fecha: $fecha) }
                    VStack(alignment: .leading, spacing: 8) { selectorForma; BotonFecha(fecha: $fecha) }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .navigationTitle(gasto == nil ? "Nuevo gasto" : "Editar gasto")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar).disabled(monto <= 0)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .onAppear(perform: cargar)
        }
        .tamanoMac(440, 400)
    }

    private var selectorForma: some View {
        Picker("", selection: $forma) {
            ForEach(FormaPago.allCases) { Text($0 == .transferencia ? "Transf." : $0.titulo).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    private func cargar() {
        guard let g = gasto else {
            if let i = inicial {
                categoria = i.categoria; concepto = i.concepto; monto = i.monto; forma = i.forma
            }
            enfocado = true
            return
        }
        categoria = CategoriaGasto(rawValue: g.categoria ?? "") ?? .otro
        concepto = g.concepto ?? ""
        monto = g.monto.valor
        forma = FormaPago(rawValue: g.formaPago ?? "") ?? .efectivo
        fecha = g.fecha ?? .now
    }

    private func guardar() {
        let g: Gasto
        if let existente = gasto {
            g = existente
            let antes = "\(existente.categoria ?? "") \(existente.monto.valor.dinero)"
            g.estado = Estado.editada
            g.modificadoPor = UsuarioActual.nombre
            g.modificadoEn = .now
            Registro.anotar(ctx, accion: "editó", entidad: "Gasto", referencia: g.id,
                            detalle: "\(antes) → \(categoria.rawValue) \(monto.dinero)")
        } else {
            g = repo.nuevoGasto()
            g.id = UUID()
            g.estado = Estado.activa
            g.creadoPor = UsuarioActual.nombre
            g.creadoEn = .now
            Registro.anotar(ctx, accion: "creó", entidad: "Gasto", referencia: g.id,
                            detalle: "\(categoria.titulo) \(concepto): \(monto.dinero)")
        }
        g.categoria = categoria.rawValue
        g.concepto = concepto
        g.monto = NSDecimalNumber(decimal: monto)
        g.formaPago = forma.rawValue
        g.fecha = fecha
        try? repo.guardar()
        dismiss()
    }
}
