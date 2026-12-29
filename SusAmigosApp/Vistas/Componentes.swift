//
//  Componentes.swift
//  Piezas visuales compartidas.
//

import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension CategoriaGasto {
    var color: Color {
        switch self {
        case .diesel: .brown
        case .luz: .yellow
        case .gas: .orange
        case .comida: .green
        case .arreglos: .gray
        case .otro: .purple
        }
    }
}

/// Selector de mes: ‹ Octubre 2026 ›
struct SelectorMes: View {
    @Binding var mes: Date
    private let cal = Calendar.current

    var body: some View {
        HStack(spacing: 2) {
            Button { mover(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
            Text(mes.formatted(.dateTime.month(.wide).year()).primeraMayuscula)
                .font(.callout.weight(.semibold))
                .frame(minWidth: 130)
            Button { mover(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                .disabled(cal.isDate(mes, equalTo: .now, toGranularity: .month))
        }
        .buttonStyle(.borderless)
    }

    private func mover(_ n: Int) {
        mes = cal.date(byAdding: .month, value: n, to: cal.inicioDeMes(mes)) ?? mes
    }
}

/// Renglón compacto genérico con ícono de color.
struct FilaIcono: View {
    let icono: String
    let color: Color
    let titulo: String
    var subtitulo: String? = nil
    let monto: String
    var montoColor: Color = .primary
    var tachado = false
    /// Ícono chico de la forma de pago, junto al monto.
    var formaIcono: String? = nil
    var tieneComentario = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icono)
                .font(.callout)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(tachado ? Color.secondary : color))
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).lineLimit(1).strikethrough(tachado)
                if let subtitulo {
                    Text(subtitulo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let formaIcono {
                Image(systemName: formaIcono).font(.caption).foregroundStyle(.secondary)
            }
            if tieneComentario {
                Image(systemName: "text.bubble").font(.caption).foregroundStyle(.secondary)
            }
            Text(monto).monospacedDigit().fontWeight(.medium)
                .strikethrough(tachado)
                .foregroundStyle(tachado ? .secondary : montoColor)
        }
        .padding(.vertical, 1)
    }
}

/// Botones grandes de forma de pago. "Otro" pide el comentario.
struct SelectorFormaPago: View {
    @Binding var forma: FormaPago

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Forma de pago").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(FormaPago.allCases) { f in
                    let sel = forma == f
                    Button { forma = f } label: {
                        VStack(spacing: 4) {
                            Image(systemName: f.icono).font(.title3)
                            Text(f.titulo).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(sel ? .white : .primary)
                        .background(RoundedRectangle(cornerRadius: 10).fill(sel ? Color.accentColor : Color.secondary.opacity(0.12)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if forma == .otro {
                Label("Explica en comentarios cómo se pagó", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Total, lo pagado, lo que queda en la nota y el saldo del contacto después de guardar.
struct ResumenPagoNota: View {
    let total: Decimal
    let pago: Decimal
    let saldoDespues: Decimal
    var saldoTitulo: String
    var hayContacto: Bool

    var body: some View {
        let queda = total - pago
        VStack(alignment: .leading, spacing: 2) {
            Text("Total \(total.dinero) · Pagó \(pago.dinero)")
            Text(queda >= 0
                 ? "Queda a deber en esta nota \(queda.dinero)"
                 : "A favor en esta nota \((-queda).dinero)")
            if hayContacto {
                Text("\(saldoTitulo) \(saldoDespues.dinero)")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Indicador chico de la lista: verde, naranja o gris.
struct MarcaCobro: View {
    let cobro: CobroNota
    var body: some View {
        Text(cobro.enLista)
            .font(.caption2.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch cobro {
        case .pagada: .green
        case .parcial: .orange
        case .pendiente: .secondary
        }
    }
}

/// Botón con la fecha escrita bonita ("jue 15 oct, 10:30") que abre un calendario.
/// Reemplaza al DatePicker de Mac con flechitas.
struct BotonFecha: View {
    var titulo: String? = nil
    @Binding var fecha: Date
    var conHora = false
    @State private var abierto = false

    private var texto: String {
        let cal = Calendar.current
        var dia: String
        if cal.isDateInToday(fecha) { dia = "Hoy" }
        else if cal.isDateInYesterday(fecha) { dia = "Ayer" }
        else { dia = fecha.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        if !cal.isDate(fecha, equalTo: .now, toGranularity: .year) { dia += " \(fecha.formatted(.dateTime.year()))" }
        if conHora { dia += ", " + fecha.formatted(date: .omitted, time: .shortened) }
        return dia
    }

    var body: some View {
        Button { abierto.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").foregroundStyle(.secondary)
                if let titulo { Text(titulo).foregroundStyle(.secondary) }
                Text(texto).fontWeight(.medium)
            }
            .font(.callout)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $abierto) {
            VStack(spacing: 8) {
                DatePicker("", selection: $fecha, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                if conHora {
                    DatePicker("Hora", selection: $fecha, displayedComponents: .hourAndMinute)
                }
                HStack {
                    Button("Hoy") { fecha = conHora ? .now : Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600) }
                    Spacer()
                    Button("Listo") { abierto = false }.buttonStyle(.borderedProminent)
                }
            }
            .padding(12)
            .frame(width: 290)
        }
    }
}

extension View {
    /// Tamaño mínimo de ventanas/hojas solo en Mac. En iPhone se respeta el ancho de la pantalla.
    @ViewBuilder
    func tamanoMac(_ ancho: CGFloat, _ alto: CGFloat) -> some View {
        #if os(macOS)
        self.frame(minWidth: ancho, minHeight: alto)
        #else
        self
        #endif
    }

    /// Resalta el botón bajo el puntero del iPad. En Mac el efecto del sistema no existe.
    @ViewBuilder
    func efectoPuntero() -> some View {
        #if os(iOS)
        self.hoverEffect(.highlight)
        #else
        self
        #endif
    }

    /// Hoja de captura: ancho de formulario del sistema y tope de ~600 pt, centrada.
    func formularioCentrado() -> some View {
        self
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .presentationSizing(.form)
    }
}

extension View {
    /// En iPhone el título va chico en la barra (no el título grande) para dejar más espacio a la información.
    @ViewBuilder
    func tituloCompacto() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// Selector de día/mes: en iPhone va al centro de la barra (en lugar del título); en Mac a la izquierda.
    static var selectorFecha: ToolbarItemPlacement {
        #if os(iOS)
        .principal
        #else
        .navigation
        #endif
    }
}

extension View {
    /// iPhone: botón "Listo" arriba del teclado numérico (que no trae botón para cerrarse)
    /// y el teclado se esconde al deslizar la pantalla.
    @ViewBuilder
    func tecladoConListo() -> some View {
        #if os(iOS)
        self.scrollDismissesKeyboard(.interactively)
        #else
        self.scrollDismissesKeyboard(.interactively)
        #endif
    }
}

/// Mensaje de "no hay nada" que va DENTRO de la lista (debajo de las tarjetas), en vez de encima.
struct FilaVacia: View {
    let titulo: String
    let icono: String
    var detalle: String? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icono).font(.system(size: 30)).foregroundStyle(.tertiary)
            Text(titulo).font(.headline).foregroundStyle(.secondary)
            if let detalle { Text(detalle).font(.callout).foregroundStyle(.tertiary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

enum Plataforma {
    static var esTelefono: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }
}

/// Campo de número que actualiza el valor MIENTRAS se escribe.
/// (El TextField(value:format:) de SwiftUI solo guarda al presionar Enter o salir del campo,
///  así que el importe no se recalculaba y en iPhone —sin tecla Enter— a veces no se guardaba.)
struct CampoDecimal: View {
    var placeholder: String = "0"
    @Binding var valor: Decimal
    @State private var texto = ""

    var body: some View {
        TextField(placeholder, text: $texto)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .onAppear { texto = Self.formatear(valor) }
            .onChange(of: texto) { _, t in
                // Pone las comas de miles mientras se escribe: 10000 → 10,000
                let bonito = Self.agrupar(t)
                if bonito != t { texto = bonito; return }
                let v = Self.leer(t)
                if v != valor { valor = v }
            }
            .onChange(of: valor) { _, v in
                // Solo si el cambio vino de fuera (ej. botón "Todo"), no de lo que se está escribiendo.
                if Self.leer(texto) != v { texto = Self.formatear(v) }
            }
    }

    /// "1234567.5" → "1,234,567.5". Respeta el punto y los decimales que se van escribiendo.
    static func agrupar(_ t: String) -> String {
        let limpio = t.replacingOccurrences(of: ",", with: "")
        let partes = limpio.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var entero = String((partes.first ?? "").filter(\.isNumber))
        while entero.count > 1 && entero.hasPrefix("0") { entero.removeFirst() }
        var conComas = ""
        for (i, c) in entero.enumerated() {
            if i > 0 && (entero.count - i) % 3 == 0 { conComas.append(",") }
            conComas.append(c)
        }
        guard partes.count > 1 else { return conComas }
        let decimales = String(partes[1].filter(\.isNumber).prefix(3))
        return (conComas.isEmpty ? "0" : conComas) + "." + decimales
    }

    static func leer(_ t: String) -> Decimal {
        let limpio = t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Decimal(string: limpio, locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }

    static func formatear(_ v: Decimal) -> String {
        v == 0 ? "" : agrupar(NSDecimalNumber(decimal: v).stringValue)
    }
}

/// Igual que CampoDecimal pero para números enteros (cuartos).
struct CampoEntero: View {
    var placeholder: String = "0"
    @Binding var valor: Int
    @State private var texto = ""

    var body: some View {
        TextField(placeholder, text: $texto)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .onAppear { texto = "\(valor)" }
            .onChange(of: texto) { _, t in
                if let v = Int(t.filter(\.isNumber)), v != valor { valor = v }
            }
            .onChange(of: valor) { _, v in
                if Int(texto.filter(\.isNumber)) != v { texto = "\(v)" }
            }
    }
}

extension View {
    /// Hace que una tarjeta lleve a otra sección al tocarla (con un chevron discreto).
    func llevaA(_ s: Seccion) -> some View {
        Button { Navegacion.ir(s) } label: {
            self.overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .padding(10)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre \(s.titulo)")
    }
}

extension View {
    /// En iPhone o en un Split View angosto, el botón muestra solo el ícono para que no se corte.
    func soloIconoEnTelefono() -> some View {
        modifier(IconoSiAngosto())
    }
}

/// El texto del botón no cabe en el iPhone ni en un tercio del iPad.
private struct IconoSiAngosto: ViewModifier {
    @Environment(\.horizontalSizeClass) private var clase

    func body(content: Content) -> some View {
        if Plataforma.esTelefono || clase == .compact {
            content.labelStyle(.iconOnly)
        } else {
            content
        }
    }
}

extension Color {
    /// Fondo único de toda la app (el mismo detrás de la rueda en iPhone).
    #if canImport(UIKit)
    static let fondoApp = Color(uiColor: .systemGroupedBackground)
    #else
    static let fondoApp = Color(nsColor: .windowBackgroundColor)
    #endif
}

extension View {
    /// Mismo fondo en todas las pantallas (listas, formularios y pantallas con scroll).
    func fondoApp() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Color.fondoApp.ignoresSafeArea())
    }
}

extension Color {
    /// Fondo de tarjetas y paneles sobre el fondo de la app.
    #if canImport(UIKit)
    static let tarjeta = Color(uiColor: .secondarySystemGroupedBackground)
    #else
    static let tarjeta = Color(nsColor: .controlBackgroundColor)
    #endif
}

// MARK: - Resumen del día (una sola tarjeta: total grande + datos en una fila)

struct DatoResumen: Identifiable {
    let id = UUID()
    let titulo: String
    let valor: String
    var detalle: String? = nil
}

struct ResumenDia: View {
    let titulo: String
    let total: String
    let icono: String
    let color: Color
    let datos: [DatoResumen]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label(titulo, systemImage: icono)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(color)
                Text(total)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            if !datos.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(datos.enumerated()), id: \.element.id) { i, d in
                        if i > 0 { Divider().frame(height: 34).padding(.horizontal, 10) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.valor).font(.headline).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text(d.titulo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if let det = d.detalle {
                                Text(det).font(.caption2).foregroundStyle(.tertiary)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.tarjeta))
        .overlay(alignment: .leading) {
            // Franja de color a la izquierda: identifica la sección sin pintar toda la tarjeta.
            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18)
                .fill(color).frame(width: 5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Aviso corto arriba de la app. Dura 2 segundos y se puede llamar desde cualquier formulario.
@Observable
final class AvisoBreve {
    static let shared = AvisoBreve()
    var texto: String?
    private var generacion = 0

    func mostrar(_ texto: String) {
        generacion += 1
        let actual = generacion
        withAnimation(.spring(duration: 0.35)) { self.texto = texto }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard actual == generacion else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.texto = nil }
        }
    }
}

/// Cápsula verde. Va encima de la pantalla, fuera del chat y de las listas.
struct BannerAviso: View {
    @State private var aviso = AvisoBreve.shared

    var body: some View {
        VStack {
            if let texto = aviso.texto {
                Text(texto)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.green.opacity(0.16), in: Capsule())
                    .overlay(Capsule().strokeBorder(.green.opacity(0.45)))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: aviso.texto)
        .allowsHitTesting(false)
    }
}

/// Cancelar un abono o un gasto mueve dinero: se pregunta antes, igual que en ventas y compras.
struct CancelacionPendiente {
    let titulo: String
    let detalle: String
    let accion: () -> Void

    static func abono(_ a: Abono, _ accion: @escaping () -> Void) -> CancelacionPendiente {
        let pago = a.direccion == "pago"
        return CancelacionPendiente(titulo: pago ? "¿Cancelar el pago?" : "¿Cancelar el abono?",
                                    detalle: "\(a.contacto?.nombre ?? "Sin nombre") · \(a.monto.valor.dinero). La deuda vuelve a subir por esa cantidad.",
                                    accion: accion)
    }
    static func gasto(_ g: Gasto, _ accion: @escaping () -> Void) -> CancelacionPendiente {
        let nombre = g.concepto?.isEmpty == false ? g.concepto ?? "" : CategoriaGasto(rawValue: g.categoria ?? "")?.titulo ?? "Gasto"
        return CancelacionPendiente(titulo: "¿Cancelar el gasto?", detalle: "\(nombre) · \(g.monto.valor.dinero). Deja de sumar en el día.", accion: accion)
    }
}

extension View {
    func confirmaCancelacion(_ pendiente: Binding<CancelacionPendiente?>) -> some View {
        alert(pendiente.wrappedValue?.titulo ?? "",
              isPresented: Binding(get: { pendiente.wrappedValue != nil }, set: { if !$0 { pendiente.wrappedValue = nil } }),
              presenting: pendiente.wrappedValue) { p in
            Button("Sí, cancelar", role: .destructive) { p.accion() }
            Button("No", role: .cancel) {}
        } message: { p in Text(p.detalle) }
    }
}

/// Avisa cuando cambia el día con la app abierta, o al volver a ella otro día. Recibe el día que era.
private struct CambioDeDia: ViewModifier {
    let accion: (Date) -> Void
    @State private var hoy = Calendar.current.startOfDay(for: .now)
    @Environment(\.scenePhase) private var fase

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in revisar() }
            .onChange(of: fase) { _, f in if f == .active { revisar() } }
    }

    private func revisar() {
        let ahora = Calendar.current.startOfDay(for: .now)
        guard ahora != hoy else { return }
        let antes = hoy
        hoy = ahora
        accion(antes)
    }
}

extension View {
    func alCambiarDia(_ accion: @escaping (Date) -> Void) -> some View { modifier(CambioDeDia(accion: accion)) }
    /// Si se estaba viendo "hoy", se pasa al nuevo hoy. Si se veía otro día, se respeta.
    func siguiendoHoy(_ dia: Binding<Date>) -> some View {
        alCambiarDia { antes in if Calendar.current.isDate(dia.wrappedValue, inSameDayAs: antes) { dia.wrappedValue = .now } }
    }
}
