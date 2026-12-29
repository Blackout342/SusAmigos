//
//  PrivacidadView.swift
//  Política de la app y aviso de privacidad del negocio. Todo el texto está en el dispositivo.
//

import SwiftUI
import CoreData

private enum PestanaPrivacidad: String, CaseIterable, Identifiable {
    case app = "Política de la app"
    case negocio = "Aviso del negocio"
    var id: String { rawValue }
}

struct PrivacidadView: View {
    @State private var pestana: PestanaPrivacidad = .app
    @State private var responsable = ""
    @State private var domicilio = ""
    @State private var correo = ""
    @State private var pdfURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Apartado", selection: $pestana) {
                ForEach(PestanaPrivacidad.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityLabel("Apartado de privacidad")

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch pestana {
                    case .app: politica
                    case .negocio: aviso
                    }
                }
                .padding(20)
                .frame(maxWidth: 680, alignment: .leading)
            }
        }
        .fondoApp()
        .navigationTitle("Privacidad")
        .onAppear(perform: cargarNegocio)
    }

    private var politica: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Política de la app")
                .font(.title2.bold())
            Text("Desarrollador: \(ContactoLegal.desarrollador)")
                .foregroundStyle(.secondary)
            ForEach(PoliticaApp.apartados, id: \.titulo) { apartado in
                VStack(alignment: .leading, spacing: 4) {
                    Text(apartado.titulo).font(.headline)
                    Text(apartado.texto)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var aviso: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Aviso de privacidad del negocio")
                .font(.title2.bold())
            Text("Conforme a la Ley Federal de Protección de Datos Personales en Posesión de los Particulares, publicada en el Diario Oficial de la Federación el 20 de marzo de 2025.")
                .foregroundStyle(.secondary)
            ForEach(AvisoNegocio.secciones(responsable: responsable, domicilio: domicilio, correo: correo), id: \.titulo) { seccion in
                VStack(alignment: .leading, spacing: 4) {
                    Text(seccion.titulo).font(.headline)
                    Text(seccion.texto)
                }
            }
            HStack(spacing: 12) {
                if let pdfURL {
                    ShareLink(item: pdfURL) {
                        Label("Compartir aviso", systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    let data = GeneradorPDF.generar(AvisoNegocio.reporte(responsable: responsable, domicilio: domicilio, correo: correo),
                                                    formato: .carta,
                                                    negocio: PersistenceController.shared.nombreVisible)
                    Impresora.imprimir(data, nombre: "Aviso de privacidad", formato: .carta)
                } label: {
                    Label("Imprimir", systemImage: "printer")
                }
            }
            .buttonStyle(.bordered)
            Text(AvisoNegocio.nota)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: prepararPDF)
    }

    /// Lee los tres campos de Empresa. Si faltan, la pantalla muestra el texto para completarlos.
    private func cargarNegocio() {
        let e = PersistenceController.shared.empresaActual()
        responsable = e?.responsableNombre ?? ""
        domicilio = e?.domicilio ?? ""
        correo = e?.correoContacto ?? ""
        prepararPDF()
    }

    private func prepararPDF() {
        let data = GeneradorPDF.generar(AvisoNegocio.reporte(responsable: responsable, domicilio: domicilio, correo: correo),
                                        formato: .carta,
                                        negocio: PersistenceController.shared.nombreVisible)
        pdfURL = Impresora.archivo(data, nombre: "Aviso de privacidad")
    }
}

/// Plantilla del aviso. Los huecos salen de Datos del negocio.
enum AvisoNegocio {
    static let nota = "Plantilla de referencia; revísala con un asesor."
    private static let vacio = "[Completa en Datos del negocio]"

    static func secciones(responsable: String, domicilio: String, correo: String) -> [(titulo: String, texto: String)] {
        let nombre = mostrar(responsable)
        let casa = mostrar(domicilio)
        let mail = mostrar(correo)
        return [
            ("Responsable",
             "El responsable de los datos personales es \(nombre), con domicilio en \(casa). Para preguntas o para ejercer derechos: \(mail)."),
            ("Datos que se tratan",
             "Nombre, teléfono, dirección y correo de clientes y proveedores. También los montos, las compras, las ventas, los abonos y los saldos."),
            ("Finalidades",
             "Registrar las operaciones comerciales, llevar los saldos y la cobranza, emitir tickets y reportes, y enviar avisos por WhatsApp que inicia el negocio. No se usan con fines publicitarios."),
            ("Transferencias",
             "No se transfieren datos a terceros, salvo a las autoridades cuando la ley lo exija."),
            ("Derechos ARCO y revocación del consentimiento",
             "Puedes solicitar acceso, rectificación, cancelación u oposición, y revocar tu consentimiento, escribiendo a \(mail) o acudiendo en persona a \(casa). El plazo de respuesta es de 20 días hábiles. La autoridad competente es la Secretaría de Anticorrupción y Buen Gobierno."),
            ("Cambios al aviso",
             "Los cambios se informan en este mismo apartado. Fecha de actualización: \(ContactoLegal.actualizacion).")
        ]
    }

    /// El PDF de carta usa filas cortas porque cada renglón de la tabla tiene altura fija.
    static func reporte(responsable: String, domicilio: String, correo: String) -> Reporte {
        var r = Reporte(titulo: "Aviso de privacidad")
        r.subtitulo = "LFPDPPP · DOF 20 de marzo de 2025"
        r.columnas = [ColumnaReporte(titulo: "Aviso", peso: 1)]
        for seccion in secciones(responsable: responsable, domicilio: domicilio, correo: correo) {
            r.filas.append(FilaReporte(celdas: [seccion.titulo], estilo: .seccion))
            for linea in renglones(seccion.texto) {
                r.filas.append(FilaReporte(celdas: [linea]))
            }
        }
        r.nota = nota
        return r
    }

    private static func mostrar(_ texto: String) -> String {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        return limpio.isEmpty ? vacio : limpio
    }

    private static func renglones(_ texto: String, maximo: Int = 90) -> [String] {
        var salida: [String] = []
        var linea = ""
        for palabra in texto.split(separator: " ") {
            let p = String(palabra)
            if linea.isEmpty {
                linea = p
            } else if linea.count + 1 + p.count <= maximo {
                linea += " " + p
            } else {
                salida.append(linea)
                linea = p
            }
        }
        if !linea.isEmpty { salida.append(linea) }
        return salida
    }
}
