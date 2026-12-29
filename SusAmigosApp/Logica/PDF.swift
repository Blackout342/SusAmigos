//
//  PDF.swift
//  Genera reportes en PDF (hoja carta o ticket de 80 mm) e imprime en iPhone y Mac.
//

import Foundation
import CoreGraphics
import PDFKit
#if canImport(UIKit)
import UIKit
typealias PFont = UIFont
typealias PColor = UIColor
#else
import AppKit
typealias PFont = NSFont
typealias PColor = NSColor
#endif

// MARK: - Modelo del reporte

struct ColumnaReporte {
    var titulo: String
    var peso: CGFloat = 1
    var derecha = false
    /// ¿Aparece en el ticket? (en ticket hay poco espacio)
    var enTicket = true
    /// Título corto para el ticket (si no, se usa `titulo`).
    var tituloTicket: String? = nil
}

enum EstiloFila { case normal, negrita, tachado, seccion }

struct FilaReporte {
    var celdas: [String]
    var estilo: EstiloFila = .normal
}

struct Reporte {
    var titulo: String
    var subtitulo: String = ""
    var datos: [(String, String)] = []
    var columnas: [ColumnaReporte] = []
    var filas: [FilaReporte] = []
    var totales: [(String, String)] = []
    var nota: String? = nil
    /// Nombre de archivo sugerido (sin extensión).
    var archivo: String = "Reporte"
}

enum FormatoPDF: String, CaseIterable, Identifiable {
    case carta, ticket
    var id: String { rawValue }
    var titulo: String { self == .carta ? "Hoja carta" : "Ticket 80 mm" }
}

// MARK: - Generador

enum GeneradorPDF {
    static func generar(_ r: Reporte, formato: FormatoPDF, negocio: String) -> Data {
        switch formato {
        case .carta: return Carta(r: r, negocio: negocio).generar()
        case .ticket: return Ticket(r: r, negocio: negocio).generar()
        }
    }

    // Atributos de texto
    static func attrs(_ tam: CGFloat, _ peso: PFont.Weight = .regular, gris: Bool = false,
                      derecha: Bool = false, tachado: Bool = false, envolver: Bool = false) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = derecha ? .right : .left
        p.lineBreakMode = envolver ? .byWordWrapping : .byTruncatingTail
        var a: [NSAttributedString.Key: Any] = [
            .font: PFont.monospacedDigitSystemFont(ofSize: tam, weight: peso),
            .foregroundColor: gris ? PColor.darkGray : PColor.black,
            .paragraphStyle: p,
        ]
        if tachado { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    static func dibujar(_ texto: String, en rect: CGRect, _ a: [NSAttributedString.Key: Any]) {
        (texto as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a, context: nil)
    }

    static func alto(_ texto: String, ancho: CGFloat, _ a: [NSAttributedString.Key: Any]) -> CGFloat {
        let r = (texto as NSString).boundingRect(with: CGSize(width: ancho, height: 10_000),
                                                 options: [.usesLineFragmentOrigin], attributes: a, context: nil)
        return ceil(r.height)
    }

    /// Abre una página PDF con origen arriba-izquierda y prepara el contexto de texto de la plataforma.
    static func conPagina(_ ctx: CGContext, tam: CGSize, _ dibujo: () -> Void) {
        var caja = CGRect(origin: .zero, size: tam)
        ctx.beginPage(mediaBox: &caja)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: tam.height)
        ctx.scaleBy(x: 1, y: -1)
        #if canImport(UIKit)
        UIGraphicsPushContext(ctx)
        dibujo()
        UIGraphicsPopContext()
        #else
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        dibujo()
        NSGraphicsContext.restoreGraphicsState()
        #endif
        ctx.restoreGState()
        ctx.endPage()
    }

    static func nuevoDocumento(_ tam: CGSize) -> (NSMutableData, CGContext)? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var caja = CGRect(origin: .zero, size: tam)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &caja, nil) else { return nil }
        return (data, ctx)
    }

    /// Datos del negocio para tickets. Se capturan en Ajustes y son los mismos en todos los equipos.
    static var datosNegocio: String { DatosTicket.encabezado(PersistenceController.shared.empresaActual()) }
    static var mensajeTicket: String { DatosTicket.mensaje(PersistenceController.shared.empresaActual()) }

    static var pieImpresion: String {
        "Impreso \(Date().formatted(date: .abbreviated, time: .shortened)) por \(UsuarioActual.nombre)"
    }
}

// MARK: Hoja carta (varias páginas)

private struct Carta {
    let r: Reporte
    let negocio: String
    let tam = CGSize(width: 612, height: 792)
    let margen: CGFloat = 36
    let altoFila: CGFloat = 16
    var ancho: CGFloat { tam.width - margen * 2 }

    func generar() -> Data {
        guard let (data, ctx) = GeneradorPDF.nuevoDocumento(tam) else { return Data() }
        let paginas = paginar()
        for (i, filas) in paginas.enumerated() {
            GeneradorPDF.conPagina(ctx, tam: tam) {
                var y = encabezado(primera: i == 0)
                y = tabla(filas, desde: y, contexto: ctx)
                if i == paginas.count - 1 { totales(desde: y + 8) }
                pie(pagina: i + 1, de: paginas.count)
            }
        }
        ctx.closePDF()
        return data as Data
    }

    private var altoEncabezadoPrimera: CGFloat { 70 + CGFloat((r.datos.count + 1) / 2) * 14 + 10 }
    private var altoTotales: CGFloat { CGFloat(r.totales.count) * 17 + (r.nota == nil ? 10 : 40) }

    private func paginar() -> [[FilaReporte]] {
        var paginas: [[FilaReporte]] = []
        var actual: [FilaReporte] = []
        var disponible = tam.height - margen - altoEncabezadoPrimera - 20 - 30
        for f in r.filas {
            if disponible < altoFila {
                paginas.append(actual)
                actual = []
                disponible = tam.height - margen - 50 - 20 - 30
            }
            actual.append(f)
            disponible -= altoFila
        }
        // Los totales deben caber en la última página.
        if disponible < altoTotales && !actual.isEmpty {
            paginas.append(actual)
            actual = []
        }
        paginas.append(actual)
        return paginas
    }

    private func encabezado(primera: Bool) -> CGFloat {
        var y = margen
        let vaca: CGFloat = 14
        Vaquita.dibujar(en: CGRect(x: margen, y: y - 1, width: vaca, height: vaca), color: true)
        GeneradorPDF.dibujar(negocio.uppercased(), en: CGRect(x: margen + vaca + 5, y: y, width: ancho / 2 - vaca - 5, height: 14),
                             GeneradorPDF.attrs(9, .semibold, gris: true))
        GeneradorPDF.dibujar(r.titulo, en: CGRect(x: margen + ancho / 2, y: y, width: ancho / 2, height: 14),
                             GeneradorPDF.attrs(9, .regular, gris: true, derecha: true))
        y += 16
        guard primera else { return y + 8 }
        let grande: CGFloat = 44
        Vaquita.dibujar(en: CGRect(x: margen + ancho - grande, y: y - 2, width: grande, height: grande), color: true)
        GeneradorPDF.dibujar(r.titulo, en: CGRect(x: margen, y: y, width: ancho - grande - 8, height: 24), GeneradorPDF.attrs(18, .bold))
        y += 24
        if !r.subtitulo.isEmpty {
            GeneradorPDF.dibujar(r.subtitulo, en: CGRect(x: margen, y: y, width: ancho - grande - 8, height: 16),
                                 GeneradorPDF.attrs(10.5, .regular, gris: true))
        }
        y += 22
        // Datos en dos columnas
        for (i, d) in r.datos.enumerated() {
            let col = CGFloat(i % 2)
            let fila = CGFloat(i / 2)
            let x = margen + col * (ancho / 2)
            let rect = CGRect(x: x, y: y + fila * 14, width: ancho / 2 - 8, height: 14)
            let texto = NSMutableAttributedString(string: d.0 + ": ", attributes: GeneradorPDF.attrs(9.5, .semibold))
            texto.append(NSAttributedString(string: d.1, attributes: GeneradorPDF.attrs(9.5)))
            texto.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
        y += CGFloat((r.datos.count + 1) / 2) * 14 + 10
        return y
    }

    private func anchos() -> [CGFloat] {
        let total = r.columnas.reduce(CGFloat(0)) { $0 + $1.peso }
        return r.columnas.map { ancho * $0.peso / max(total, 1) }
    }

    private func tabla(_ filas: [FilaReporte], desde y0: CGFloat, contexto ctx: CGContext) -> CGFloat {
        guard !r.columnas.isEmpty else { return y0 }
        let ws = anchos()
        var y = y0
        // Encabezado de tabla
        ctx.setFillColor(gray: 0.9, alpha: 1)
        ctx.fill(CGRect(x: margen, y: y, width: ancho, height: altoFila + 2))
        var x = margen
        for (c, w) in zip(r.columnas, ws) {
            GeneradorPDF.dibujar(c.titulo, en: CGRect(x: x + 4, y: y + 3, width: w - 8, height: altoFila),
                                 GeneradorPDF.attrs(8.5, .bold, derecha: c.derecha))
            x += w
        }
        y += altoFila + 2
        for (i, f) in filas.enumerated() {
            if f.estilo == .seccion {
                ctx.setFillColor(gray: 0.96, alpha: 1)
                ctx.fill(CGRect(x: margen, y: y, width: ancho, height: altoFila))
            } else if i % 2 == 1 {
                ctx.setFillColor(gray: 0.975, alpha: 1)
                ctx.fill(CGRect(x: margen, y: y, width: ancho, height: altoFila))
            }
            x = margen
            for (j, (c, w)) in zip(r.columnas, ws).enumerated() {
                let texto = j < f.celdas.count ? f.celdas[j] : ""
                let peso: PFont.Weight = (f.estilo == .negrita || f.estilo == .seccion) ? .semibold : .regular
                // El título de una sección ocupa todo el renglón, no solo la primera columna.
                let titulo = f.estilo == .seccion && j == 0 && f.celdas.dropFirst().allSatisfy(\.isEmpty)
                GeneradorPDF.dibujar(texto, en: CGRect(x: x + 4, y: y + 3, width: (titulo ? ancho : w) - 8, height: altoFila),
                                     GeneradorPDF.attrs(8.5, peso, gris: f.estilo == .tachado,
                                                        derecha: c.derecha, tachado: f.estilo == .tachado))
                x += w
            }
            y += altoFila
        }
        ctx.setStrokeColor(gray: 0.75, alpha: 1)
        ctx.setLineWidth(0.5)
        ctx.stroke(CGRect(x: margen, y: y0, width: ancho, height: y - y0))
        return y
    }

    private func totales(desde y0: CGFloat) {
        var y = y0
        let anchoBloque: CGFloat = 260
        let x = margen + ancho - anchoBloque
        for (i, t) in r.totales.enumerated() {
            let ultimo = i == r.totales.count - 1
            let peso: PFont.Weight = ultimo ? .bold : .regular
            let tamano: CGFloat = ultimo ? 12 : 10
            GeneradorPDF.dibujar(t.0, en: CGRect(x: x, y: y, width: anchoBloque * 0.55, height: 17), GeneradorPDF.attrs(tamano, peso))
            GeneradorPDF.dibujar(t.1, en: CGRect(x: x + anchoBloque * 0.55, y: y, width: anchoBloque * 0.45, height: 17),
                                 GeneradorPDF.attrs(tamano, peso, derecha: true))
            y += 17
        }
        if let nota = r.nota {
            GeneradorPDF.dibujar(nota, en: CGRect(x: margen, y: y + 6, width: ancho, height: 30),
                                 GeneradorPDF.attrs(8.5, .regular, gris: true, envolver: true))
        }
    }

    private func pie(pagina: Int, de total: Int) {
        let y = tam.height - margen + 10
        GeneradorPDF.dibujar(GeneradorPDF.pieImpresion, en: CGRect(x: margen, y: y, width: ancho / 2, height: 12),
                             GeneradorPDF.attrs(7.5, .regular, gris: true))
        GeneradorPDF.dibujar("Página \(pagina) de \(total)", en: CGRect(x: margen + ancho / 2, y: y, width: ancho / 2, height: 12),
                             GeneradorPDF.attrs(7.5, .regular, gris: true, derecha: true))
    }
}

// MARK: Ticket 80 mm (una sola tira)

private struct Ticket {
    let r: Reporte
    let negocio: String
    let anchoPapel: CGFloat = 226   // 80 mm
    let margen: CGFloat = 10
    var ancho: CGFloat { anchoPapel - margen * 2 }

    private var columnas: [(Int, ColumnaReporte)] {
        r.columnas.enumerated().filter { $0.element.enTicket }.map { ($0.offset, $0.element) }
    }
    private func anchos() -> [CGFloat] {
        let total = columnas.reduce(CGFloat(0)) { $0 + $1.1.peso }
        return columnas.map { ancho * $0.1.peso / max(total, 1) }
    }

    /// Recorre todo el contenido; si `dibujar` es falso solo mide.
    private func recorrer(dibujar: Bool) -> CGFloat {
        var y: CGFloat = margen
        func linea(_ t: String, _ a: [NSAttributedString.Key: Any]) {
            let h = GeneradorPDF.alto(t, ancho: ancho, a)
            if dibujar { GeneradorPDF.dibujar(t, en: CGRect(x: margen, y: y, width: ancho, height: h), a) }
            y += h + 1
        }
        func separador() {
            linea(String(repeating: "-", count: 52), GeneradorPDF.attrs(7, .regular, gris: true))
        }
        let centro: [NSAttributedString.Key: Any] = {
            var a = GeneradorPDF.attrs(11, .bold, envolver: true)
            let p = NSMutableParagraphStyle(); p.alignment = .center
            a[.paragraphStyle] = p
            return a
        }()
        let tamVaca: CGFloat = 46
        if dibujar { Vaquita.dibujar(en: CGRect(x: anchoPapel / 2 - tamVaca / 2, y: y, width: tamVaca, height: tamVaca), color: false) }
        y += tamVaca + 3
        linea(negocio.uppercased(), centro)
        if !GeneradorPDF.datosNegocio.isEmpty {
            var a = GeneradorPDF.attrs(7.5, .regular, gris: true, envolver: true)
            let p = NSMutableParagraphStyle(); p.alignment = .center
            a[.paragraphStyle] = p
            linea(GeneradorPDF.datosNegocio, a)
        }
        linea(r.titulo, GeneradorPDF.attrs(9.5, .semibold, envolver: true))
        if !r.subtitulo.isEmpty { linea(r.subtitulo, GeneradorPDF.attrs(8, .regular, gris: true, envolver: true)) }
        for d in r.datos { linea("\(d.0): \(d.1)", GeneradorPDF.attrs(8, .regular, envolver: true)) }
        separador()

        let ws = anchos()
        if !columnas.isEmpty {
            var x = margen
            for ((_, c), w) in zip(columnas, ws) {
                if dibujar {
                    GeneradorPDF.dibujar(c.tituloTicket ?? c.titulo, en: CGRect(x: x, y: y, width: w - 2, height: 11),
                                         GeneradorPDF.attrs(7.5, .bold, derecha: c.derecha))
                }
                x += w
            }
            y += 12
            for f in r.filas {
                var h: CGFloat = 0
                for ((i, c), w) in zip(columnas, ws) {
                    let t = i < f.celdas.count ? f.celdas[i] : ""
                    h = max(h, GeneradorPDF.alto(t, ancho: w - 2, GeneradorPDF.attrs(8, .regular, derecha: c.derecha, envolver: true)))
                }
                x = margen
                for ((i, c), w) in zip(columnas, ws) {
                    let t = i < f.celdas.count ? f.celdas[i] : ""
                    let peso: PFont.Weight = (f.estilo == .negrita || f.estilo == .seccion) ? .semibold : .regular
                    if dibujar {
                        GeneradorPDF.dibujar(t, en: CGRect(x: x, y: y, width: w - 2, height: h),
                                             GeneradorPDF.attrs(8, peso, gris: f.estilo == .tachado, derecha: c.derecha,
                                                                tachado: f.estilo == .tachado, envolver: true))
                    }
                    x += w
                }
                y += h + 2
            }
            separador()
        }
        for t in r.totales {
            let a = GeneradorPDF.attrs(9, .semibold)
            if dibujar {
                GeneradorPDF.dibujar(t.0, en: CGRect(x: margen, y: y, width: ancho * 0.55, height: 13), a)
                GeneradorPDF.dibujar(t.1, en: CGRect(x: margen + ancho * 0.45, y: y, width: ancho * 0.55, height: 13),
                                     GeneradorPDF.attrs(9, .bold, derecha: true))
            }
            y += 13
        }
        if let n = r.nota { y += 4; linea(n, GeneradorPDF.attrs(7.5, .regular, gris: true, envolver: true)) }
        if !GeneradorPDF.mensajeTicket.isEmpty {
            y += 6
            var a = GeneradorPDF.attrs(9, .semibold, envolver: true)
            let p = NSMutableParagraphStyle(); p.alignment = .center
            a[.paragraphStyle] = p
            linea(GeneradorPDF.mensajeTicket, a)
        }
        y += 4
        linea(GeneradorPDF.pieImpresion, GeneradorPDF.attrs(7, .regular, gris: true, envolver: true))
        return y + margen + 10
    }

    func generar() -> Data {
        let alto = max(200, recorrer(dibujar: false))
        let tam = CGSize(width: anchoPapel, height: alto)
        guard let (data, ctx) = GeneradorPDF.nuevoDocumento(tam) else { return Data() }
        GeneradorPDF.conPagina(ctx, tam: tam) { _ = recorrer(dibujar: true) }
        ctx.closePDF()
        return data as Data
    }
}

// MARK: - Imprimir y archivo temporal

enum Impresora {
    /// Muestra el diálogo de impresión del sistema con el PDF.
    @MainActor
    static func imprimir(_ data: Data, nombre: String, formato: FormatoPDF) {
        #if canImport(UIKit)
        let c = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = nombre
        c.printInfo = info
        c.printingItem = data
        c.present(animated: true)
        #else
        guard let doc = PDFDocument(data: data) else { return }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        if formato == .ticket, let pagina = doc.page(at: 0) {
            info.paperSize = pagina.bounds(for: .mediaBox).size
            info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        }
        info.jobDisposition = .spool
        let escala: PDFPrintScalingMode = formato == .ticket ? .pageScaleNone : .pageScaleToFit
        guard let op = doc.printOperation(for: info, scalingMode: escala, autoRotate: false) else { return }
        op.jobTitle = nombre
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
        #endif
    }

    /// Guarda el PDF en un archivo temporal para compartirlo (WhatsApp, correo, etc.).
    static func archivo(_ data: Data, nombre: String) -> URL? {
        let limpio = nombre.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(limpio).pdf")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - CSV (se abre en Excel / Numbers / Google Sheets)

extension Reporte {
    func csv() -> String {
        func celda(_ t: String) -> String {
            let limpio = t.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(limpio)\""
        }
        var lineas: [String] = []
        lineas.append(celda(titulo))
        if !subtitulo.isEmpty { lineas.append(celda(subtitulo)) }
        for d in datos { lineas.append([celda(d.0), celda(d.1)].joined(separator: ",")) }
        lineas.append("")
        lineas.append(columnas.map { celda($0.titulo) }.joined(separator: ","))
        for f in filas { lineas.append(f.celdas.map(celda).joined(separator: ",")) }
        lineas.append("")
        for t in totales { lineas.append([celda(t.0), celda(t.1)].joined(separator: ",")) }
        // BOM para que Excel respete los acentos
        return "\u{FEFF}" + lineas.joined(separator: "\r\n")
    }
}

extension Impresora {
    static func archivoCSV(_ r: Reporte) -> URL? {
        let limpio = r.archivo.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(limpio).csv")
        do {
            try r.csv().write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
