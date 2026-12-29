//
//  GastosView.swift
//  Gastos por día, semana o mes. El total del día es el mismo que el del cierre.
//

import SwiftUI
import CoreData
import Charts

/// Día, semana (lunes a domingo) o mes. Se recuerda entre aperturas.
enum PeriodoGastos: String, CaseIterable, Identifiable {
    case dia, semana, mes
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .dia: "Día"
        case .semana: "Semana"
        case .mes: "Mes"
        }
    }
}

struct GastosView: View {
    @Environment(\.repositorio) private var repo
    @Environment(\.horizontalSizeClass) private var clase
    private var ctx: NSManagedObjectContext { repo.contexto }
    @FetchRequest private var gastos: FetchedResults<Gasto>
    /// "dia" la primera vez. El selector lo vuelve a guardar.
    @AppStorage("periodoGastos") private var periodoGuardado = PeriodoGastos.dia.rawValue
    @State private var dia = Calendar.current.startOfDay(for: .now)
    @State private var mes = Calendar.current.inicioDeMes(.now)
    @State private var nuevo = false
    @State private var editar: Gasto?
    @State private var porCancelar: CancelacionPendiente?
    @State private var filtro: CategoriaGasto?
    private let cal = Calendar.current

    private var periodo: PeriodoGastos { PeriodoGastos(rawValue: periodoGuardado) ?? .dia }
    /// En iPad ancho y en Mac, junto a la lista del día.
    private var mostrarGrafica: Bool { periodo == .dia && !Plataforma.esTelefono && clase != .compact }

    init() {
        let guardado = UserDefaults.standard.string(forKey: "periodoGastos") ?? PeriodoGastos.dia.rawValue
        let predicado: NSPredicate
        switch PeriodoGastos(rawValue: guardado) ?? .dia {
        case .dia: predicado = Rango.dia(.now)
        case .semana: predicado = Rango.semana(.now)
        case .mes: predicado = Rango.meses(.now)
        }
        _gastos = FetchRequest(sortDescriptors: [SortDescriptor(\Gasto.fecha, order: .reverse)],
                               predicate: predicado, animation: .default)
    }

    /// Lo que entra en la lista. El día queda ordenado de mañana a noche.
    private var delPeriodo: [Gasto] {
        switch periodo {
        case .dia:
            return gastos
                .filter { cal.isDate($0.fecha ?? .distantPast, inSameDayAs: dia) }
                .sorted { ($0.fecha ?? .distantPast) < ($1.fecha ?? .distantPast) }
        case .semana:
            let inicio = Rango.inicioLunes(dia)
            let fin = cal.date(byAdding: .day, value: 7, to: inicio) ?? inicio
            return gastos.filter {
                let f = $0.fecha ?? .distantPast
                return f >= inicio && f < fin
            }
        case .mes:
            return gastos.filter { cal.isDate($0.fecha ?? .distantPast, equalTo: mes, toGranularity: .month) }
        }
    }
    private var activos: [Gasto] { delPeriodo.filter { $0.estado != Estado.cancelada } }
    private var visibles: [Gasto] {
        guard let f = filtro else { return delPeriodo }
        return delPeriodo.filter { $0.categoria == f.rawValue }
    }

    private func total(_ gs: [Gasto]) -> Decimal {
        var t: Decimal = 0
        for g in gs { t += g.monto.valor }
        return t
    }
    private func total(_ c: CategoriaGasto) -> Decimal { total(activos.filter { $0.categoria == c.rawValue }) }

    /// Misma suma que el cierre cuando el periodo es un día.
    private var totalPeriodo: Decimal {
        switch periodo {
        case .dia:
            return CierreDia.totalGastos(dia, ctx: ctx)
        case .semana:
            let inicio = Rango.inicioLunes(dia)
            let fin = cal.date(byAdding: .day, value: 7, to: inicio) ?? inicio
            return CierreDia.totalGastos(desde: inicio, hasta: fin, ctx: ctx)
        case .mes:
            return CierreDia.totalGastos(desde: cal.inicioDeMes(mes), hasta: cal.finDeMes(mes), ctx: ctx)
        }
    }

    /// Día: el mismo día de la semana pasada. Semana y mes: el periodo anterior.
    private var totalAnterior: Decimal {
        switch periodo {
        case .dia:
            let antes = cal.date(byAdding: .day, value: -7, to: dia) ?? dia
            return CierreDia.totalGastos(antes, ctx: ctx)
        case .semana:
            let inicio = Rango.inicioLunes(dia)
            let previo = cal.date(byAdding: .day, value: -7, to: inicio) ?? inicio
            return CierreDia.totalGastos(desde: previo, hasta: inicio, ctx: ctx)
        case .mes:
            let inicio = cal.inicioDeMes(mes)
            let previo = cal.date(byAdding: .month, value: -1, to: inicio) ?? inicio
            return CierreDia.totalGastos(desde: previo, hasta: inicio, ctx: ctx)
        }
    }

    private var porDia: [(Date, [Gasto])] {
        let grupos = Dictionary(grouping: visibles) { cal.startOfDay(for: $0.fecha ?? .distantPast) }
        return grupos.sorted { $0.key > $1.key }
    }

    private var tituloResumen: String {
        switch periodo {
        case .dia:
            if cal.isDateInToday(dia) { return "Gastos de hoy" }
            let texto = dia.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).primeraMayuscula
            return "Gastos del \(texto)"
        case .semana: return "Gastos de la semana"
        case .mes: return "Gastos del mes"
        }
    }

    private var tituloComparacion: String {
        switch periodo {
        case .dia: "semana pasada"
        case .semana: "semana anterior"
        case .mes: "mes anterior"
        }
    }

    private var detalleComparacion: String? {
        periodo == .dia ? "el mismo día" : nil
    }

    var body: some View {
        NavigationStack {
            HStack(alignment: .top, spacing: 0) {
                lista
                if mostrarGrafica { graficaSiete.frame(width: 280) }
            }
            .fondoApp()
            .navigationTitle("Gastos")
            .tituloCompacto()
            .botonAyuda("gastos")
            .toolbar {
                ToolbarItem(placement: .selectorFecha) { controlFecha }
                ToolbarItem(placement: .primaryAction) {
                    Button { nuevo = true } label: { Label("Nuevo gasto", systemImage: "plus") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $nuevo) { GastoFormView(gasto: nil, fechaInicial: fechaNueva) }
            .sheet(item: $editar) { GastoFormView(gasto: $0) }
            .confirmaCancelacion($porCancelar)
            .alCambiarDia { antes in
                if cal.isDate(dia, inSameDayAs: antes) { dia = cal.startOfDay(for: .now) }
                if cal.isDate(mes, equalTo: antes, toGranularity: .month) { mes = cal.inicioDeMes(.now) }
            }
            .onChange(of: periodoGuardado) { _, _ in aplicarPredicado() }
            .onChange(of: dia) { _, _ in if periodo != .mes { aplicarPredicado() } }
            .onChange(of: mes) { _, _ in if periodo == .mes { aplicarPredicado() } }
            .background { atajosTeclado }
        }
    }

    /// En vista Día, el formulario abre en el día que se está mirando.
    private var fechaNueva: Date? {
        guard periodo == .dia else { return nil }
        if cal.isDateInToday(dia) { return .now }
        let hora = cal.dateComponents([.hour, .minute], from: .now)
        return cal.date(bySettingHour: hora.hour ?? 12, minute: hora.minute ?? 0, second: 0, of: dia) ?? dia
    }

    private var lista: some View {
        List {
            Section {
                Picker("Periodo", selection: periodoSeleccionado) {
                    ForEach(PeriodoGastos.allCases) { Text($0.titulo).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                ResumenDia(titulo: tituloResumen, total: totalPeriodo.dinero,
                           icono: "creditcard.fill", color: .red,
                           datos: [
                               DatoResumen(titulo: "movimientos", valor: "\(activos.count)"),
                               DatoResumen(titulo: "promedio", valor: promedio.dinero),
                               DatoResumen(titulo: tituloComparacion, valor: totalAnterior.dinero, detalle: detalleComparacion),
                           ])
                categorias
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if delPeriodo.isEmpty {
                FilaVacia(titulo: tituloVacio, icono: "creditcard", detalle: "Registra uno con el botón +")
            } else if periodo == .dia {
                ForEach(visibles) { g in
                    fila(g, mostrarHora: true)
                }
            } else {
                ForEach(porDia, id: \.0) { diaGrupo, lista in
                    Section {
                        ForEach(lista) { g in
                            fila(g, mostrarHora: false)
                        }
                    } header: {
                        HStack {
                            Text(diaGrupo.formatted(.dateTime.weekday(.wide).day().month(.wide)).primeraMayuscula)
                            Spacer()
                            Text(total(lista.filter { $0.estado != Estado.cancelada }).dinero).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private var tituloVacio: String {
        switch periodo {
        case .dia: "Sin gastos este día"
        case .semana: "Sin gastos esta semana"
        case .mes: "Sin gastos este mes"
        }
    }

    private var periodoSeleccionado: Binding<PeriodoGastos> {
        Binding(
            get: { periodo },
            set: { periodoGuardado = $0.rawValue }
        )
    }

    @ViewBuilder
    private var controlFecha: some View {
        switch periodo {
        case .dia: navegadorDia
        case .semana: navegadorSemana
        case .mes: SelectorMes(mes: $mes)
        }
    }

    /// Flechas, la fecha y Hoy. Las flechas del teclado viven en `atajosTeclado`.
    private var navegadorDia: some View {
        HStack(spacing: 2) {
            Button { moverDia(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                .accessibilityLabel("Día anterior")
            Text(etiquetaDia)
                .font(.callout.weight(.semibold))
                .frame(minWidth: 108)
            Button { moverDia(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                .accessibilityLabel("Día siguiente")
                .disabled(cal.isDateInToday(dia))
            // En hoy no hace falta, y en Mac quedaba encimado con el título.
            if !cal.isDateInToday(dia) {
                Button("Hoy") { dia = cal.startOfDay(for: .now) }.fixedSize()
            }
        }
        .buttonStyle(.borderless)
    }

    private var etiquetaDia: String {
        if cal.isDateInToday(dia) { return "Hoy" }
        return dia.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private var navegadorSemana: some View {
        HStack(spacing: 2) {
            Button { moverSemana(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                .accessibilityLabel("Semana anterior")
            Text(etiquetaSemana)
                .font(.callout.weight(.semibold))
                .frame(minWidth: 130)
            Button { moverSemana(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                .accessibilityLabel("Semana siguiente")
                .disabled(semanaEsActual)
        }
        .buttonStyle(.borderless)
    }

    private var etiquetaSemana: String {
        let inicio = Rango.inicioLunes(dia)
        let fin = cal.date(byAdding: .day, value: 6, to: inicio) ?? inicio
        let a = inicio.formatted(.dateTime.day().month(.abbreviated))
        let b = fin.formatted(.dateTime.day().month(.abbreviated))
        return "\(a) – \(b)"
    }

    private var semanaEsActual: Bool {
        cal.isDate(Rango.inicioLunes(dia), inSameDayAs: Rango.inicioLunes(.now))
    }

    /// Barras de los 7 días que terminan en el día elegido. Cada barra usa la suma del cierre.
    private var graficaSiete: some View {
        let fin = cal.startOfDay(for: dia)
        let inicio = cal.date(byAdding: .day, value: -6, to: fin) ?? fin
        let barras: [BarraGasto] = (0..<7).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i, to: inicio) else { return nil }
            return BarraGasto(dia: d, total: CierreDia.totalGastos(d, ctx: ctx).double)
        }
        return Panel(titulo: "Últimos 7 días") {
            Chart(barras) { b in
                BarMark(x: .value("Día", b.dia, unit: .day), y: .value("Total", b.total))
                    .foregroundStyle(cal.isDate(b.dia, inSameDayAs: dia) ? Color.red : Color.red.opacity(0.35))
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) {
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks { v in
                    AxisGridLine()
                    AxisValueLabel {
                        if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName))) }
                    }
                }
            }
            .frame(height: 220)
        }
        .padding(.trailing, 12)
        .padding(.top, 8)
    }

    /// En Mac y iPad, ← y → cambian el día. No aparecen en el iPhone.
    @ViewBuilder
    private var atajosTeclado: some View {
        if periodo == .dia && !Plataforma.esTelefono {
            HStack(spacing: 0) {
                Button { moverDia(-1) } label: { EmptyView() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button { moverDia(1) } label: { EmptyView() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(cal.isDateInToday(dia))
            }
            .opacity(0)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }

    private func moverDia(_ n: Int) {
        guard let siguiente = cal.date(byAdding: .day, value: n, to: dia) else { return }
        if n > 0, cal.startOfDay(for: siguiente) > cal.startOfDay(for: .now) { return }
        dia = cal.startOfDay(for: siguiente)
    }

    private func moverSemana(_ n: Int) {
        guard let siguiente = cal.date(byAdding: .day, value: n * 7, to: dia) else { return }
        if n > 0, Rango.inicioLunes(siguiente) > Rango.inicioLunes(.now) { return }
        dia = cal.startOfDay(for: siguiente)
    }

    /// El fetch solo pide el periodo visible: un día no arrastra el mes entero.
    private func aplicarPredicado() {
        switch periodo {
        case .dia: gastos.nsPredicate = Rango.dia(dia)
        case .semana: gastos.nsPredicate = Rango.semana(dia)
        case .mes: gastos.nsPredicate = Rango.meses(mes)
        }
    }

    private var promedio: Decimal {
        activos.isEmpty ? 0 : (totalPeriodo / Decimal(activos.count)).redondeado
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

    private func fila(_ g: Gasto, mostrarHora: Bool) -> some View {
        let cat = CategoriaGasto(rawValue: g.categoria ?? "") ?? .otro
        let cancelado = g.estado == Estado.cancelada
        let forma = FormaPago(rawValue: g.formaPago ?? "")?.titulo ?? "Efectivo"
        let hora = (g.fecha ?? .distantPast).formatted(date: .omitted, time: .shortened)
        let sub = (mostrarHora ? "\(hora) · " : "") + "\(forma) · \(g.creadoPor ?? "—")" + (g.estado == Estado.editada ? " · editado" : "")
        return FilaIcono(icono: cat.icono, color: cat.color,
                         titulo: (g.concepto?.isEmpty == false ? g.concepto! : cat.titulo),
                         subtitulo: sub, monto: g.monto.valor.dinero, tachado: cancelado)
            .contentShape(Rectangle())
            .onTapGesture { if !cancelado { editar = g } }
            .contextMenu {
                if !cancelado {
                    Button("Editar") { editar = g }
                    Button("Cancelar gasto", role: .destructive) { porCancelar = .gasto(g) { Acciones.cancelar(g, ctx: ctx) } }
                }
            }
            .swipeActions {
                if !cancelado {
                    Button("Cancelar") { porCancelar = .gasto(g) { Acciones.cancelar(g, ctx: ctx) } }.tint(.red)
                }
            }
    }
}

/// Un día de la mini gráfica. El total ya viene de la misma suma que el cierre.
private struct BarraGasto: Identifiable {
    let dia: Date
    let total: Double
    var id: Date { dia }
}

struct GastoFormView: View {
    let gasto: Gasto?
    /// Valores ya llenados (por ejemplo, desde el asistente).
    var inicial: BorradorGasto? = nil
    /// Si viene de la vista Día, el formulario abre en ese día.
    var fechaInicial: Date? = nil
    /// Se llama solo si el guardado sí se escribió. Desde otras pantallas queda en nil.
    var alGuardar: ((NSManagedObject) -> Void)? = nil
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var categoria: CategoriaGasto = .diesel
    @State private var concepto = ""
    @State private var errorGuardar: String?
    @State private var guardada = false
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
                if let g = gasto {
                    PieDispositivo(creadoPor: g.creadoPor, creadoEn: g.creadoEn,
                                   creadoEnDispositivo: g.creadoEnDispositivo,
                                   modificadoPor: g.modificadoPor, modificadoEn: g.modificadoEn,
                                   modificadoEnDispositivo: g.modificadoEnDispositivo, femenino: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
            .alertaGuardado($errorGuardar)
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
            if let fechaInicial { fecha = fechaInicial }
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
        guard !guardada, monto > 0 else { return }
        let g: Gasto
        if let existente = gasto {
            guard existente.estado != Estado.cancelada else { errorGuardar = "Este gasto ya se canceló. Captura uno nuevo."; return }
            g = existente
            let antes = "\(existente.categoria ?? "") \(existente.monto.valor.dinero)"
            g.estado = Estado.editada
            g.modificadoPor = UsuarioActual.nombre
            g.modificadoEn = .now
            g.marcarEditadoAqui()
            Registro.anotar(ctx, accion: "editó", entidad: "Gasto", referencia: g.id,
                            detalle: "\(antes) → \(categoria.rawValue) \(monto.dinero)")
        } else {
            g = repo.nuevoGasto()
            g.id = UUID()
            g.estado = Estado.activa
            g.creadoPor = UsuarioActual.nombre
            g.marcarCreadoAqui()
            g.creadoEn = .now
            Registro.anotar(ctx, accion: "creó", entidad: "Gasto", referencia: g.id,
                            detalle: "\(categoria.titulo) \(concepto): \(monto.dinero)")
        }
        g.categoria = categoria.rawValue
        g.concepto = concepto
        g.monto = NSDecimalNumber(decimal: monto)
        g.formaPago = forma.rawValue
        g.fecha = fecha
        if let motivo = repo.errorAlGuardar() { errorGuardar = motivo; return }
        guardada = true
        alGuardar?(g)
        AvisoBreve.shared.mostrar("✓ Gasto guardado")
        dismiss()
    }
}
