//
//  ReportesView.swift
//  Elegir reporte, ver vista previa real del PDF, imprimir (hoja o ticket) y compartir.
//

import SwiftUI
import CoreData
import PDFKit

enum TipoReporte: String, CaseIterable, Identifiable {
    case ventasDia, comprasVentasDia, porCliente, porProveedor, estadoCuenta, utilidad, porCobrar, porPagar, gastos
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

    private var reporte: Reporte? {
        switch tipo {
        case .ventasDia: return Reportes.ventasDelDia(dia, ctx: ctx)
        case .comprasVentasDia: return Reportes.comprasYVentas(dia, ctx: ctx)
        case .porCliente: return Reportes.porContacto(.cliente, desde: desde, hasta: hasta, ctx: ctx)
        case .porProveedor: return Reportes.porContacto(.proveedor, desde: desde, hasta: hasta, ctx: ctx)
        case .estadoCuenta:
            guard let c = contacto else { return nil }
            return Reportes.estadoDeCuenta(c, desde: desde, hasta: hasta)
        case .utilidad: return Reportes.utilidadDelMes(mes, ctx: ctx)
        case .porCobrar: return Reportes.saldos(.cliente, ctx: ctx)
        case .porPagar: return Reportes.saldos(.proveedor, ctx: ctx)
        case .gastos: return Reportes.gastosDelMes(mes, ctx: ctx)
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
            case .utilidad, .gastos:
                SelectorMes(mes: $mes)
            case .estadoCuenta:
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { selectorEstadoCuenta; fechasPeriodo }
                    VStack(alignment: .leading, spacing: 8) { selectorEstadoCuenta; fechasPeriodo }
                }
            case .porCliente, .porProveedor:
                fechasPeriodo
            case .porCobrar, .porPagar:
                Text("Todos los saldos pendientes a hoy").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Vista previa del PDF real + botones de imprimir y compartir. Se reutiliza en tickets y estados de cuenta.
struct VistaPreviaReporte: View {
    let reporte: Reporte
    @Binding var formato: FormatoPDF

    // Se generan los DOS formatos una sola vez (PDF + imágenes de cada página).
    // Cambiar entre Hoja y Ticket solo cambia qué imagen se muestra: no se genera ni se recarga nada.
    // (Antes se usaba PDFView, que se trababa al cambiar a un documento de otro tamaño.)
    @State private var listos: [FormatoPDF: PDFListo] = [:]
    @State private var urlCSV: URL?

    private var clave: Int { reporte.huella(.carta) }
    private var actual: PDFListo? { listos[formato] }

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
                    PaginasPDF(paginas: a.paginas, ancho: formato == .ticket ? 340 : 820)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.12))
        }
        .task(id: clave) { preparar() }
    }

    private func preparar() {
        let negocio = PersistenceController.shared.nombreVisible
        var nuevos: [FormatoPDF: PDFListo] = [:]
        // Primero el que se está viendo, para que aparezca rápido.
        let orden = [formato] + FormatoPDF.allCases.filter { $0 != formato }
        for f in orden {
            let datos = GeneradorPDF.generar(reporte, formato: f, negocio: negocio)
            nuevos[f] = PDFListo(data: datos,
                                 paginas: PDFListo.imagenes(datos),
                                 url: Impresora.archivo(datos, nombre: f == .ticket ? reporte.archivo + "-ticket" : reporte.archivo))
            if f == formato { listos = nuevos }   // muestra el actual sin esperar al otro
        }
        listos = nuevos
        urlCSV = Impresora.archivoCSV(reporte)
    }
}

/// Un formato ya listo: el PDF (para imprimir/compartir) y cada página como imagen (para la vista previa).
struct PDFListo {
    let data: Data
    let paginas: [CGImage]
    let url: URL?

    static func imagenes(_ data: Data) -> [CGImage] {
        guard let prov = CGDataProvider(data: data as CFData),
              let doc = CGPDFDocument(prov), doc.numberOfPages > 0 else { return [] }
        var res: [CGImage] = []
        for i in 1...doc.numberOfPages {
            guard let pag = doc.page(at: i) else { continue }
            let caja = pag.getBoxRect(.mediaBox)
            let escala = min(3, 1300 / max(caja.width, 1))
            let w = Int(caja.width * escala), h = Int(caja.height * escala)
            guard w > 0, h > 0,
                  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: escala, y: escala)
            ctx.translateBy(x: -caja.minX, y: -caja.minY)
            ctx.drawPDFPage(pag)
            if let img = ctx.makeImage() { res.append(img) }
        }
        return res
    }
}

/// Vista previa ligera: las páginas como imágenes en un scroll (sin PDFView).
struct PaginasPDF: View {
    let paginas: [CGImage]
    let ancho: CGFloat
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(paginas.indices, id: \.self) { i in
                    Image(decorative: paginas[i], scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(maxWidth: ancho)
                        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Visor PDF
// Solo recarga el documento cuando cambia el contenido (antes se recargaba en cada redibujo y,
// al cambiar de Hoja a Ticket, se quedaba con el zoom de la hoja: el ticket salía enorme o cortado).

final class EstadoPDF {
    var huella: Int = 0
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

#if canImport(UIKit)
struct PDFVista: UIViewRepresentable {
    let data: Data
    let clave: Int
    func makeCoordinator() -> EstadoPDF { EstadoPDF() }
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous
        v.displaysPageBreaks = true
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {
        let nueva = clave
        guard nueva != context.coordinator.huella else { return }
        context.coordinator.huella = nueva
        v.document = PDFDocument(data: data)
        v.autoScales = true
        v.scaleFactor = v.scaleFactorForSizeToFit
        if let primera = v.document?.page(at: 0) { v.go(to: primera) }
    }
}
#else
struct PDFVista: NSViewRepresentable {
    let data: Data
    let clave: Int
    func makeCoordinator() -> EstadoPDF { EstadoPDF() }
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous
        v.displaysPageBreaks = true
        v.backgroundColor = .clear
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        let nueva = clave
        guard nueva != context.coordinator.huella else { return }
        context.coordinator.huella = nueva
        v.document = PDFDocument(data: data)
        v.autoScales = true
        v.scaleFactor = v.scaleFactorForSizeToFit
        if let primera = v.document?.page(at: 0) { v.go(to: primera) }
    }
}
#endif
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
