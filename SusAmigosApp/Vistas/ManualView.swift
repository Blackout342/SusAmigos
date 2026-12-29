//
//  ManualView.swift
//  Manual de uso. El texto está en Manual.swift; aquí solo se busca y se muestra.
//  En iPhone (o iPad angosto) un NavigationSplitView dentro del de Ajustes no abre el tema.
//  Ahí se usa un enlace. En iPad y Mac se queda la barra lateral.
//

import SwiftUI
import AppIntents
#if os(macOS)
import AppKit
#endif

struct ManualView: View {
    /// Tema que se abre directo, por ejemplo desde el botón ? de una sección.
    var temaInicial: String? = nil
    /// En Ajustes ya hay botón atrás; en una hoja hace falta Cerrar.
    var muestraCerrar = true
    /// true cuando Ajustes ya metió esta vista en su NavigationStack. No se crea otro.
    var enPila = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var clase
    @State private var busqueda = ""
    @State private var seleccion: String?
    @State private var ruta: [TemaManual.ID] = []
    @State private var columna: NavigationSplitViewVisibility = .automatic

    /// iPhone, o iPad en Split View angosto. iPad completo y Mac son regulares.
    private var compacto: Bool { clase == .compact }

    init(temaInicial: String? = nil, muestraCerrar: Bool = true, enPila: Bool = false) {
        self.temaInicial = temaInicial
        self.muestraCerrar = muestraCerrar
        self.enPila = enPila
        _seleccion = State(initialValue: temaInicial)
    }

    private var filtrados: [TemaManual] {
        let q = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Manual.temas }
        return Manual.temas.filter { $0.coincide(q) }
    }

    var body: some View {
        Group {
            if compacto {
                if enPila {
                    // Reutiliza el NavigationStack de Ajustes.
                    listaCompacta
                } else {
                    // Hoja del PIN o de Siri: esta vista es la raíz, así que trae su pila.
                    NavigationStack(path: $ruta) { listaCompacta }
                }
            } else {
                lateral
            }
        }
        .onAppear {
            // En una hoja del teléfono, el tema pedido se empuja y Atrás regresa a la lista.
            guard compacto, !enPila, ruta.isEmpty, let id = temaInicial else { return }
            ruta = [id]
        }
    }

    /// Lista con enlace por fila. El destino lo resuelve el NavigationStack que ya envuelve la vista.
    private var listaCompacta: some View {
        List(filtrados) { tema in
            NavigationLink(value: tema.id) { fila(tema) }
        }
        .navigationTitle("Manual de uso")
        .navigationDestination(for: TemaManual.ID.self) { id in
            if let tema = Manual.tema(id) {
                DetalleManual(tema: tema, muestraCerrar: muestraCerrar)
            }
        }
        .searchable(text: $busqueda, prompt: "Buscar en el manual")
        .toolbar { if muestraCerrar { cerrar } }
    }

    private var lateral: some View {
        NavigationSplitView(columnVisibility: $columna) {
            List(filtrados, selection: $seleccion) { tema in
                fila(tema).tag(tema.id)
            }
            .navigationTitle("Manual de uso")
            .searchable(text: $busqueda, prompt: "Buscar en el manual")
            .toolbar { if muestraCerrar { cerrar } }
        } detail: {
            if let id = seleccion, let tema = Manual.tema(id) {
                DetalleManual(tema: tema, muestraCerrar: muestraCerrar)
            } else {
                ContentUnavailableView("Elige un tema", systemImage: "book",
                                        description: Text("O busca por una palabra."))
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private func fila(_ tema: TemaManual) -> some View {
        Label(tema.titulo, systemImage: tema.icono)
            .foregroundStyle(tema.color)
    }

    private var cerrar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cerrar") { dismiss() }
        }
    }
}

/// Texto de un tema. Lo usan la lista, la barra lateral y la hoja del botón ?.
struct DetalleManual: View {
    let tema: TemaManual
    var muestraCerrar = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label(tema.titulo, systemImage: tema.icono)
                    .font(.title2.bold())
                    .foregroundStyle(tema.color)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(tema.secciones) { seccion in
                    bloque(seccion)
                }
                if tema.id == "siri" { atajos }
            }
            .padding(20)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(tema.titulo)
        .toolbar {
            if muestraCerrar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }

    /// "Para qué sirve" es un párrafo. El paso a paso va numerado. Los tips, con viñeta.
    @ViewBuilder
    private func bloque(_ seccion: SeccionManual) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(seccion.subtitulo).font(.headline)
            if seccion.subtitulo == "Para qué sirve" {
                textoLargo(seccion.pasos.first ?? "")
                    .foregroundStyle(.secondary)
            } else if !seccion.pasos.isEmpty {
                ForEach(Array(seccion.pasos.enumerated()), id: \.offset) { i, paso in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary)
                        textoLargo(paso)
                    }
                }
            }
            ForEach(Array(seccion.tips.enumerated()), id: \.offset) { _, tip in
                Label {
                    textoLargo(tip)
                } icon: {
                    Image(systemName: "lightbulb")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// El paso largo baja de renglón. No se corta con puntos suspensivos.
    private func textoLargo(_ texto: String) -> some View {
        Text(texto)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// En iPhone e iPad, SiriTipView y ShortcutsLink son del sistema.
    /// En Mac esas vistas no existen: el botón abre la app Atajos.
    private var atajos: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Verlos en Atajos").font(.headline)
            #if os(iOS)
            SiriTipView(intent: AbrirManualIntent())
            ShortcutsLink()
            #else
            Button("Abrir Atajos") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Botón ? de la barra. Abre el manual en el tema de esa sección.
extension View {
    func botonAyuda(_ tema: String) -> some View {
        modifier(BotonAyuda(tema: tema))
    }
}

private struct BotonAyuda: ViewModifier {
    let tema: String
    @Environment(\.horizontalSizeClass) private var clase
    @State private var abierto = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { abierto = true } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel("Ayuda")
                    .help("Ayuda")
                }
            }
            .sheet(isPresented: $abierto) {
                if clase == .compact, let t = Manual.tema(tema) {
                    // En el teléfono el tema se abre directo, con su propia pila y Listo.
                    NavigationStack {
                        DetalleManual(tema: t)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Listo") { abierto = false }
                                }
                            }
                    }
                } else {
                    // En iPad y Mac se selecciona el tema en la barra lateral.
                    ManualView(temaInicial: tema)
                }
            }
    }
}
