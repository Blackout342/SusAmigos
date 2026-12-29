//
//  ReportesView.swift
//  Elegir reporte, ver vista previa real del PDF, imprimir (hoja o ticket) y compartir.
//

import SwiftUI
import CoreData
import PDFKit

enum TipoReporte: String, CaseIterable, Identifiable {
    case ventasDia, comprasVentasDia, porCliente, porProveedor, estadoCuenta, utilidad, porCobrar, porPagar, gastos, bitacora
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .ventasDia: "Ventas del día"
        case .comprasVentasDia: "Compras y ventas del día"
        case .porCliente: "Ventas por cliente"
        case .porProveedor: "Compras por proveedor"
        case .estadoCuenta: "Estado de cuenta"
        case .utilidad: "Utilidad del mes"
        case .porCobrar: "Cuentas por cobrar"
        case .porPagar: "Cuentas por pagar"
        case .gastos: "Gastos del mes"
        case .bitacora: "Bitácora"
        }
    }
    var icono: String {
        switch self {
        case .ventasDia: "cart"
        case .comprasVentasDia: "arrow.left.arrow.right"
        case .porCliente: "person.3"
        case .porProveedor: "truck.box"
        case .estadoCuenta: "person.text.rectangle"
        case .utilidad: "chart.line.uptrend.xyaxis"
        case .porCobrar: "arrow.down.circle"
        case .porPagar: "arrow.up.circle"
        case .gastos: "creditcard"
        case .bitacora: "clock.arrow.circlepath"
        }
    }
}

struct ReportesView: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.horizontalSizeClass) private var clase
    @State private var tipo: TipoReporte = .ventasDia
    @State private var dia = Date()
    @State private var mes = Calendar.current.inicioDeMes(.now)
    @State private var contacto: Contacto?
    @State private var tipoContacto: TipoContacto = .cliente
    @State private var desde = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var hasta = Date()
    @State private var elegirContacto = false
    @State private var formato: FormatoPDF = FormatoPDF(rawValue: UserDefaults.standard.string(forKey: Pref.formatoImpresion) ?? "") ?? .carta
    @State private var filtroDispositivo = "Todos"
    @State private var equipos: [String] = []

    private var reporte: Reporte? {
        switch tipo {
        case .ventasDia: return Reportes.ventasDelDia(dia, dispositivo: filtroDispositivo, ctx: ctx)
        case .comprasVentasDia: return Reportes.comprasYVentas(dia, dispositivo: filtroDispositivo, ctx: ctx)
        case .porCliente: return Reportes.porContacto(.cliente, desde: desde, hasta: hasta, ctx: ctx)
        case .porProveedor: return Reportes.porContacto(.proveedor, desde: desde, hasta: hasta, ctx: ctx)
        case .estadoCuenta:
            guard let c = contacto else { return nil }
            return Reportes.estadoDeCuenta(c, desde: desde, hasta: hasta)
        case .utilidad: return Reportes.utilidadDelMes(mes, ctx: ctx)
        case .porCobrar: return Reportes.saldos(.cliente, ctx: ctx)
        case .porPagar: return Reportes.saldos(.proveedor, ctx: ctx)
        case .gastos: return Reportes.gastosDelMes(mes, ctx: ctx)
        case .bitacora: return Reportes.bitacora(desde: desde, hasta: hasta, dispositivo: filtroDispositivo, ctx: ctx)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if clase == .regular {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                        ForEach(TipoReporte.allCases) { t in botonTipo(t) }
                    }
                    .padding(12)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(TipoReporte.allCases) { t in botonTipo(t) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                parametros
                    .padding(.horizontal, 12).padding(.bottom, 8)
                Divider()
                if let r = reporte {
                    VistaPreviaReporte(reporte: r, formato: $formato)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.system(size: 40)).foregroundStyle(.secondary)
                        Text("Elige un \(tipoContacto.titulo.lowercased())").font(.title3.bold())
                        Text("El estado de cuenta necesita un cliente o proveedor.")
                            .foregroundStyle(.secondary)
                        Button { elegirContacto = true } label: {
                            Label("Elegir \(tipoContacto.titulo.lowercased())", systemImage: "person.crop.circle")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .fondoApp()
            .navigationTitle("Reportes")
            .tituloCompacto()
            .botonAyuda("reportes")
            .onAppear(perform: cargarEquipos)
            .sheet(isPresented: $elegirContacto) { SelectorContacto(tipo: tipoContacto, seleccion: $contacto) }
        }
    }

    private func botonTipo(_ t: TipoReporte) -> some View {
        let sel = t == tipo
        return Button { tipo = t } label: {
            Label(t.titulo, systemImage: t.icono)
                .font(.callout.weight(sel ? .semibold : .regular))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: clase == .regular ? .infinity : nil, alignment: .leading)
                .foregroundStyle(sel ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: clase == .regular ? 12 : 20).fill(sel ? Color.accentColor : Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .efectoPuntero()
    }

    private var selectorEstadoCuenta: some View {
        HStack(spacing: 10) {
            Picker("", selection: $tipoContacto) {
                ForEach(TipoContacto.allCases) { Text($0.titulo).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 190)
            .onChange(of: tipoContacto) { _, _ in contacto = nil }
            Button { elegirContacto = true } label: {
                Label(contacto?.nombre ?? "Elegir…", systemImage: "person.crop.circle").lineLimit(1)
            }
            .buttonStyle(.bordered)
        }
    }

    private var fechasPeriodo: some View {
        HStack(spacing: 8) {
            BotonFecha(titulo: "Del", fecha: $desde)
            BotonFecha(titulo: "al", fecha: $hasta)
        }
    }

    @ViewBuilder
    private var parametros: some View {
        HStack(spacing: 10) {
            switch tipo {
            case .ventasDia, .comprasVentasDia:
                SelectorDia(dia: $dia)
                filtroEquipo
            case .utilidad, .gastos:
                SelectorMes(mes: $mes)
            case .estadoCuenta:
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { selectorEstadoCuenta; fechasPeriodo }
                    VStack(alignment: .leading, spacing: 8) { selectorEstadoCuenta; fechasPeriodo }
                }
            case .porCliente, .porProveedor:
                fechasPeriodo
            case .bitacora:
                fechasPeriodo
                filtroEquipo
            case .porCobrar, .porPagar:
                Text("Todos los saldos pendientes a hoy").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Filtro opcional. "Todos" no recorta. "—" deja solo los registros viejos, sin equipo.
    private var filtroEquipo: some View {
        Menu {
            Picker("Dispositivo", selection: $filtroDispositivo) {
                Text("Todos los dispositivos").tag("Todos")
                ForEach(equipos, id: \.self) { Text($0).tag($0) }
            }
        } label: {
            Label(filtroDispositivo == "Todos" ? "Dispositivo" : filtroDispositivo, systemImage: "ipad.and.iphone")
        }
        .onAppear(perform: cargarEquipos)
    }

    private func cargarEquipos() {
        equipos = Dispositivo.usados(ctx: ctx)
    }
}

/// Vista previa del PDF real + botones de imprimir y compartir. Se reutiliza en tickets y estados de cuenta.
struct VistaPreviaReporte: View {
    let reporte: Reporte
    @Binding var formato: FormatoPDF

    // Se generan los DOS formatos una sola vez (PDF + imágenes de cada página).
    // Cambiar entre Hoja y Ticket solo cambia qué imagen se muestra: no se genera ni se recarga nada.
    // (Antes se usaba PDFView, que se trababa al cambiar a un documento de otro tamaño.)
    @State private var actual: PDFListo?
    @State private var urlCSV: URL?

    private var clave: Int { reporte.huella(.carta) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $formato) {
                    ForEach(FormatoPDF.allCases) { Text($0 == .carta ? "Hoja" : "Ticket").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 170)
                Spacer(minLength: 4)
                Menu {
                    if let url = actual?.url {
                        ShareLink(item: url) { Label("PDF", systemImage: "doc.richtext") }
                    }
                    if let urlCSV {
                        ShareLink(item: urlCSV) { Label("Excel (CSV)", systemImage: "tablecells") }
                    }
                } label: {
                    Label("Compartir", systemImage: "square.and.arrow.up")
                }
                .soloIconoEnTelefono()
                .fixedSize()
                Button {
                    if let a = actual { Impresora.imprimir(a.data, nombre: reporte.archivo, formato: formato) }
                } label: {
                    Label("Imprimir", systemImage: "printer.fill")
                }
                .soloIconoEnTelefono()
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("p")
                .disabled(actual == nil)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Group {
                if let a = actual {
                    PaginasPDF(pdf: a, ancho: formato == .ticket ? 340 : 820)
                        .id("\(clave)-\(formato.rawValue)")
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.12))
        }
        .task(id: "\(clave)-\(formato.rawValue)") { preparar() }
    }

    private func preparar() {
        let negocio = PersistenceController.shared.nombreVisible
        // Solo el formato que se está viendo: un reporte largo en los dos a la vez llenaba la memoria.
        let datos = GeneradorPDF.generar(reporte, formato: formato, negocio: negocio)
        actual = PDFListo(data: datos,
                          url: Impresora.archivo(datos, nombre: formato == .ticket ? reporte.archivo + "-ticket" : reporte.archivo))
        urlCSV = Impresora.archivoCSV(reporte)
    }
}

/// Un formato ya listo. Las páginas se dibujan una por una, al aparecer en pantalla.
struct PDFListo {
    let data: Data
    let url: URL?
    private let documento: CGPDFDocument?

    init(data: Data, url: URL?) {
        self.data = data
        self.url = url
        documento = CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) }
    }

    var paginas: Int { documento?.numberOfPages ?? 0 }

    func tamano(_ i: Int) -> CGSize { documento?.page(at: i)?.getBoxRect(.mediaBox).size ?? CGSize(width: 612, height: 792) }

    func imagen(_ i: Int) -> CGImage? {
        guard let pag = documento?.page(at: i) else { return nil }
        let caja = pag.getBoxRect(.mediaBox)
        // Un ticket larguísimo se ve con menos detalle; el PDF que se imprime no cambia.
        let escala = min(3, 1300 / max(caja.width, 1), 12_000 / max(caja.height, 1))
        let w = Int(caja.width * escala), h = Int(caja.height * escala)
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: escala, y: escala)
        ctx.translateBy(x: -caja.minX, y: -caja.minY)
        ctx.drawPDFPage(pag)
        return ctx.makeImage()
    }
}

/// Vista previa ligera: solo tiene en memoria las páginas que se están viendo.
struct PaginasPDF: View {
    let pdf: PDFListo
    let ancho: CGFloat
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(0..<pdf.paginas, id: \.self) { i in
                    PaginaPDF(pdf: pdf, numero: i + 1)
                        .frame(maxWidth: ancho)
                        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct PaginaPDF: View {
    let pdf: PDFListo
    let numero: Int
    @State private var imagen: CGImage?
    var body: some View {
        let t = pdf.tamano(numero)
        Group {
            if let imagen { Image(decorative: imagen, scale: 1).resizable().interpolation(.high) } else { Color.white }
        }
        .aspectRatio(t.width / max(t.height, 1), contentMode: .fit)
        .onAppear { if imagen == nil { imagen = pdf.imagen(numero) } }
        .onDisappear { imagen = nil }
    }
}

extension Reporte {
    /// Identifica el contenido (sin la hora de impresión), para saber si hay que recargar la vista previa.
    func huella(_ formato: FormatoPDF) -> Int {
        var h = Hasher()
        h.combine(formato.rawValue)
        h.combine(titulo); h.combine(subtitulo)
        for d in datos { h.combine(d.0); h.combine(d.1) }
        for f in filas { h.combine(f.celdas) }
        for t in totales { h.combine(t.0); h.combine(t.1) }
        return h.finalize()
    }
}

/// Hoja modal con vista previa e impresión (tickets de venta, estados de cuenta).
struct HojaImpresion: View {
    let titulo: String
    let reporte: Reporte
    @Binding var formato: FormatoPDF
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VistaPreviaReporte(reporte: reporte, formato: $formato)
                .navigationTitle(titulo)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                }
        }
        .tamanoMac(620, 540)
    }
}
