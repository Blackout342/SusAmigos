//
//  PreguntarView.swift
//  "Pregúntale al negocio": ¿cuánto me debe Pablo?, ventas de hoy, utilidad del mes...
//

import SwiftUI
import CoreData

struct PreguntarView: View {
    @Environment(\.repositorio) private var repo
    @State private var chat = ChatAsistente()
    @State private var texto = ""
    @FocusState private var enfocado: Bool
    @State private var vistaPrevia: DocumentoChat?
    @State private var ventaPorRevisar: BorradorVenta?
    @State private var mensajePara: Contacto?
    @State private var abonoPorRevisar: BorradorAbono?
    @State private var gastoPorRevisar: BorradorGasto?
    @State private var compraPorRevisar: BorradorCompra?
    @State private var contactoPorRevisar: BorradorContacto?
    @State private var verGuardado: ReferenciaDetalle?
    /// Sube al cerrar el detalle, para que la tarjeta vuelva a mirar si cancelaron la nota.
    @State private var revisionDetalle = 0

    @FetchRequest(sortDescriptors: [SortDescriptor(\Contacto.nombre)],
                  predicate: Contacto.predicado(.cliente))
    private var clientes: FetchedResults<Contacto>

    /// Última venta (para que las sugerencias usen al cliente más reciente).
    @FetchRequest(sortDescriptors: [SortDescriptor(\Venta.fecha, order: .reverse)],
                  predicate: NSPredicate(format: "estado != 'cancelada'"))
    private var ventasRecientes: FetchedResults<Venta>
    private var ultimaVenta: Venta? { ventasRecientes.first }

    /// Sugerencias con nombres reales (el cliente que más debe).
    private var sugerencias: [String] {
        var s: [String] = []
        if let mayor = clientes.filter({ $0.saldo > 0 }).max(by: { $0.saldo < $1.saldo }), let n = mayor.nombre {
            s.append("¿Cuánto me debe \(n)?")
        }
        if let v = ultimaVenta {
            s.append("Imprime el ticket del folio \(v.folioTexto) de \(v.cliente?.nombre ?? "la última venta")")
        }
        if let mayor = clientes.filter({ $0.saldo > 0 }).max(by: { $0.saldo < $1.saldo }), let n = mayor.nombre {
            s.append("\(n) abonó 1,000 en efectivo")
        }
        s += ["¿Cómo nos fue hoy?", "Gasté 1,200 de diésel", "Agrega un cliente nuevo"]
        s += ["¿Quién es el cliente que más nos compra?", "¿Cuál es el cliente con más deuda?", "¿Cuánto vendimos hoy?",
              "¿Cuántos cuartos hay?", "¿Cómo vamos este mes?", "Imprime en hoja las ventas de hoy"]
        // Ejemplo de venta con el último cliente al que se le vendió y lo que llevó.
        if let v = ultimaVenta, let nombre = v.cliente?.nombre {
            let r = v.lineasArray.first
            if let r, r.productoTipo == .cuartoRes {
                s.append("Registra una venta a \(nombre) de \(r.cuartos) cuartos, \(r.kilos.valor.formatted()) kg a \(r.precioKilo.valor.formatted())")
            } else if let r {
                s.append("Registra una venta a \(nombre) de \(r.kilos.valor.formatted()) kg de \(r.productoTipo == .puerco ? "puerco" : "res") a \(r.precioKilo.valor.formatted())")
            } else {
                s.append("Registra una venta a \(nombre)")
            }
        }
        return s
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            encabezado
                            ForEach(chat.mensajes) { m in
                                VStack(alignment: .leading, spacing: 6) {
                                    Burbuja(mensaje: m)
                                    if let a = m.accion { botonAccion(a) }
                                }
                                .id(m.id)
                            }
                            if chat.pensando {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Revisando…").font(.subheadline).foregroundStyle(.secondary)
                                }
                                .padding(.leading, 4).id("pensando")
                            }
                        }
                        .padding(12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: chat.mensajes.count) {
                        withAnimation { scroll.scrollTo(chat.mensajes.last?.id, anchor: .bottom) }
                    }
                    .onChange(of: chat.pensando) { _, p in
                        if p { withAnimation { scroll.scrollTo("pensando", anchor: .bottom) } }
                    }
                }
                barraPregunta
                Text("El asistente funciona dentro de este dispositivo. Revisa las cifras importantes; puede equivocarse.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            .fondoApp()
            .sheet(item: $vistaPrevia) { d in
                HojaConFormato(titulo: d.titulo, reporte: d.reporte, formatoInicial: d.formato)
            }
            .sheet(item: $mensajePara) { MensajeCobroView(contacto: $0) }
            .sheet(item: $gastoPorRevisar) { b in
                GastoFormView(gasto: nil, inicial: b, alGuardar: { obj in
                    guard let g = obj as? Gasto else { return }
                    let concepto = (g.concepto?.isEmpty == false ? g.concepto! : CategoriaGasto(rawValue: g.categoria ?? "")?.titulo ?? "gasto")
                    let resumen = "Gasto · \(concepto) · \(g.monto.valor.dinero)"
                    cerrarBorrador(b.id, folio: nil, resumen: resumen, objeto: g,
                                   frase: "Listo, guardé el gasto de \(concepto.lowercased()) por \(g.monto.valor.dinero).")
                    gastoPorRevisar = nil
                })
            }
            .sheet(item: $compraPorRevisar) { b in
                CompraFormView(compra: nil, proveedorInicial: b.proveedor, renglonesIniciales: b.renglones, alGuardar: { obj in
                    guard let c = obj as? Compra else { return }
                    let nombre = c.proveedor?.nombre ?? "sin proveedor"
                    let resumen = "Compra folio \(c.folioTexto) · \(nombre) · \(c.total.valor.dinero)"
                    cerrarBorrador(b.id, folio: c.folioTexto, resumen: resumen, objeto: c,
                                   frase: "Listo, guardé la compra folio \(c.folioTexto) a \(nombre) por \(c.total.valor.dinero).\(deuda(c.proveedor, comoCliente: false))")
                    compraPorRevisar = nil
                })
            }
            .sheet(item: $contactoPorRevisar) { b in
                ContactoFormView(tipo: b.tipo, contacto: nil, nombreInicial: b.nombre, telefonoInicial: b.telefono, alGuardar: { obj in
                    guard let c = obj as? Contacto else { return }
                    let nombre = c.nombre ?? b.nombre
                    let resumen = "\(b.tipo.titulo) · \(nombre)"
                    cerrarBorrador(b.id, folio: nil, resumen: resumen, objeto: c,
                                   frase: "Listo, guardé el \(b.tipo.titulo.lowercased()) \(nombre).")
                    contactoPorRevisar = nil
                })
            }
            .sheet(item: $abonoPorRevisar) { b in
                AbonoFormView(tipo: b.tipo, contactoInicial: b.contacto, montoInicial: b.monto, formaInicial: b.forma, alGuardar: { obj in
                    guard let a = obj as? Abono else { return }
                    let nombre = a.contacto?.nombre ?? ""
                    let resumen = "\(b.tipo == .cliente ? "Abono" : "Pago") · \(nombre) · \(a.monto.valor.dinero)"
                    let verbo = b.tipo == .cliente ? "el abono de \(a.monto.valor.dinero) de \(nombre)" : "el pago de \(a.monto.valor.dinero) a \(nombre)"
                    cerrarBorrador(b.id, folio: nil, resumen: resumen, objeto: a,
                                   frase: "Listo, guardé \(verbo).\(deuda(a.contacto, comoCliente: b.tipo == .cliente))")
                    abonoPorRevisar = nil
                })
            }
            .sheet(item: $ventaPorRevisar) { b in
                VentaFormView(venta: nil, clienteInicial: b.cliente, renglonesIniciales: b.renglones, alGuardar: { obj in
                    guard let v = obj as? Venta else { return }
                    let nombre = v.cliente?.nombre ?? "sin cliente"
                    let resumen = "Venta folio \(v.folioTexto) · \(nombre) · \(v.total.valor.dinero)"
                    cerrarBorrador(b.id, folio: v.folioTexto, resumen: resumen, objeto: v,
                                   frase: "Listo, guardé la venta folio \(v.folioTexto) a \(nombre) por \(v.total.valor.dinero).\(deuda(v.cliente, comoCliente: true))")
                    ventaPorRevisar = nil
                })
            }
            .sheet(item: $verGuardado, onDismiss: { revisionDetalle += 1 }) { DetalleGuardado(objectID: $0.objectID) }
            .navigationTitle("Preguntar")
            .tituloCompacto()
            .botonAyuda("preguntar")
            .toolbar {
                if !chat.mensajes.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Nueva plática", systemImage: "square.and.pencil") { chat.nuevaConversacion() }
                            .efectoPuntero()
                    }
                }
            }
        }
    }

    // MARK: - Partes

    private var encabezado: some View {
        VStack(alignment: .leading, spacing: 10) {
            if chat.mensajes.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.title2).foregroundStyle(.purple)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pregúntale al negocio").font(.headline)
                        Text("Deudas, ventas del día, inventario, utilidad…")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            }
            if chat.conIA {
                Label("Apple Intelligence · en el equipo, sin internet", systemImage: "sparkles")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                // Sin el modelo no se deja la pantalla en blanco: se explica y se sigue en modo básico.
                ContentUnavailableView(
                    "Asistente en modo básico",
                    systemImage: "sparkles.slash",
                    description: Text(chat.motivoSinIA.isEmpty
                                      ? "Apple Intelligence no está disponible en este equipo. Las preguntas usan tus datos guardados."
                                      : chat.motivoSinIA)
                )
                .frame(maxWidth: .infinity)
            }
            if chat.mensajes.isEmpty {
                FlujoChips(textos: sugerencias) { s in enviar(s) }
            }
        }
    }

    /// Misma forma que la barra de búsqueda del sistema (Ventas, Clientes…): cápsula de vidrio,
    /// ícono a la izquierda y el botón de enviar dentro, a la derecha.
    private var barraPregunta: some View {
        let vacio = texto.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
            TextField("Escribe tu pregunta…", text: $texto, axis: .vertical)
                .lineLimit(1...4)
                .focused($enfocado)
                .submitLabel(.send)
                .onSubmit { enviar(texto) }
            if !vacio || chat.pensando {
                Button { enviar(texto) } label: {
                    Image(systemName: chat.pensando ? "ellipsis.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(vacio || chat.pensando)
                .keyboardShortcut(.return, modifiers: [])
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: vacio)
        .padding(.leading, 18).padding(.trailing, vacio ? 18 : 8)
        .frame(minHeight: 52)
        .contentShape(Capsule())
        .onTapGesture { enfocado = true }   // tocar cualquier parte de la barra abre el teclado
        .modifier(CapsulaBusqueda())
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder
    private func botonAccion(_ a: AccionChat) -> some View {
        switch a {
        case .imprimir(let titulo, let reporte, let formato):
            HStack(spacing: 8) {
                Button {
                    let negocio = PersistenceController.shared.nombreVisible
                    Impresora.imprimir(GeneradorPDF.generar(reporte, formato: formato, negocio: negocio),
                                       nombre: reporte.archivo, formato: formato)
                } label: {
                    Label("Imprimir \(formato == .ticket ? "ticket" : "hoja")", systemImage: "printer.fill")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    vistaPrevia = DocumentoChat(titulo: titulo, reporte: reporte, formato: formato)
                } label: {
                    Label("Ver", systemImage: "eye")
                }
                .buttonStyle(.bordered)
            }
            .padding(.leading, 4)
        case .mensaje(let c):
            Button { mensajePara = c } label: {
                Label("Mandar mensaje a \((c.nombre ?? "").split(separator: " ").first.map(String.init) ?? "")",
                      systemImage: "message.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .padding(.leading, 4)
        case .ir(let s):
            Button { Navegacion.ir(s) } label: { Label("Abrir \(s.titulo)", systemImage: s.icono) }
                .buttonStyle(.borderedProminent)
                .padding(.leading, 4)
        case .gasto(let b):
            tarjeta(id: b.id, inicial: b.estado, icono: b.categoria.icono, color: b.categoria.color,
                    titulo: b.concepto.isEmpty ? "Gasto de \(b.categoria.titulo.lowercased())" : b.concepto,
                    subtitulo: "Gasto sin guardar · \(b.forma.titulo)", monto: b.monto.dinero,
                    etiqueta: "Gasto") { gastoPorRevisar = b }
        case .compra(let b):
            tarjeta(id: b.id, inicial: b.estado, icono: "shippingbox.fill", color: .orange,
                    titulo: b.proveedor?.nombre ?? "Elegir proveedor",
                    subtitulo: "Compra sin guardar · " + b.renglones.map(\.descripcion).joined(separator: "; "),
                    monto: b.total.dinero, etiqueta: "Compra", femenino: true) { compraPorRevisar = b }
        case .contacto(let b):
            tarjeta(id: b.id, inicial: b.estado,
                    icono: b.tipo == .cliente ? "person.crop.circle.badge.plus" : "truck.box.badge.clock",
                    color: .blue, titulo: b.nombre,
                    subtitulo: "\(b.tipo.titulo) nuevo sin guardar\(b.telefono.isEmpty ? "" : " · tel. \(b.telefono)")",
                    monto: "", etiqueta: b.tipo.titulo) { contactoPorRevisar = b }
        case .abono(let b):
            tarjeta(id: b.id, inicial: b.estado, icono: "banknote", color: b.tipo == .cliente ? .green : .orange,
                    titulo: b.contacto.nombre ?? "",
                    subtitulo: b.tipo == .cliente ? "Abono sin guardar · \(b.forma.titulo)" : "Pago a proveedor sin guardar · \(b.forma.titulo)",
                    monto: b.monto.dinero, etiqueta: b.tipo == .cliente ? "Abono" : "Pago",
                    avatar: (b.contacto.foto, b.contacto.nombre ?? "")) { abonoPorRevisar = b }
        case .venta(let b):
            tarjeta(id: b.id, inicial: b.estado, icono: "cart.fill", color: .blue,
                    titulo: b.cliente?.nombre ?? "Elegir cliente",
                    subtitulo: "Venta sin guardar", monto: b.total.dinero,
                    etiqueta: "Venta", femenino: true, puedeImprimir: true,
                    renglones: b.renglones.map(\.descripcion),
                    avatar: (b.cliente?.foto, b.cliente?.nombre ?? "?")) { ventaPorRevisar = b }
        }
    }

    /// Marca la tarjeta, escribe el mensaje y cierra. Si ya estaba guardada, no abre otra vez el formulario.
    private func cerrarBorrador(_ id: UUID, folio: String?, resumen: String, objeto: NSManagedObject, frase: String) {
        guard chat.estado(de: id) != .descartado else { return }
        withAnimation(.spring(duration: 0.35)) {
            chat.marcarGuardado(id, folio: folio, resumen: resumen, objeto: objeto)
        }
        chat.confirmar(frase)
    }

    /// Saldo del contacto del lado que corresponde: cliente nos debe, proveedor le debemos.
    private func deuda(_ c: Contacto?, comoCliente: Bool) -> String {
        guard let c else { return "" }
        let s = c.saldoComo(comoCliente ? .cliente : .proveedor)
        if s > 0 { return comoCliente ? " Queda a deber \(s.dinero)." : " Le quedamos a deber \(s.dinero)." }
        if s < 0 { return " Queda a su favor \((-s).dinero)." }
        return " Queda en ceros."
    }

    private func abrirSiPendiente(_ id: UUID, inicial: EstadoBorrador, _ abrir: () -> Void) {
        // Cerrar el formulario sin Guardar no cambia el estado: sigue .pendiente y se puede reabrir.
        guard case .pendiente = chat.estado(de: id, inicial: inicial) else { return }
        abrir()
    }

    private func tarjeta(id: UUID, inicial: EstadoBorrador, icono: String, color: Color,
                         titulo: String, subtitulo: String, monto: String, etiqueta: String,
                         femenino: Bool = false, puedeImprimir: Bool = false, renglones: [String] = [],
                         avatar: (Data?, String)? = nil, abrir: @escaping () -> Void) -> some View {
        let estado = chat.estado(de: id, inicial: inicial)
        return TarjetaBorrador(icono: icono, color: color, titulo: titulo, subtitulo: subtitulo,
                               monto: monto, renglones: renglones, avatar: avatar, estado: estado,
                               etiqueta: etiqueta, femenino: femenino, puedeImprimir: puedeImprimir,
                               revision: revisionDetalle,
                               revisar: { abrirSiPendiente(id, inicial: inicial, abrir) },
                               descartar: {
                                   withAnimation(.spring(duration: 0.35)) { chat.descartarBorrador(id) }
                               },
                               ver: {
                                   if case .guardado(_, _, let oid) = estado { verGuardado = ReferenciaDetalle(objectID: oid) }
                               },
                               imprimir: {
                                   if case .guardado(_, _, let oid) = estado { imprimirTicket(oid) }
                               })
    }

    private func imprimirTicket(_ id: NSManagedObjectID) {
        guard let obj = try? repo.contexto.existingObject(with: id), let v = obj as? Venta else { return }
        let datos = GeneradorPDF.generar(Reportes.ticket(v), formato: .ticket,
                                         negocio: PersistenceController.shared.nombreVisible)
        Impresora.imprimir(datos, nombre: "Venta \(v.folioTexto)", formato: .ticket)
    }

    private func enviar(_ s: String) {
        let p = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return }
        texto = ""
        Task { await chat.preguntar(p) }
    }
}

struct DocumentoChat: Identifiable {
    let id = UUID()
    let titulo: String
    let reporte: Reporte
    let formato: FormatoPDF
}

/// HojaImpresion con su propio formato (Hoja/Ticket) para poder cambiarlo.
private struct HojaConFormato: View {
    let titulo: String
    let reporte: Reporte
    @State private var formato: FormatoPDF
    init(titulo: String, reporte: Reporte, formatoInicial: FormatoPDF) {
        self.titulo = titulo; self.reporte = reporte
        _formato = State(initialValue: formatoInicial)
    }
    var body: some View {
        HojaImpresion(titulo: titulo, reporte: reporte, formato: $formato)
    }
}

private struct Burbuja: View {
    let mensaje: MensajeChat
    var body: some View {
        HStack {
            if mensaje.deUsuario { Spacer(minLength: 40) }
            Text(mensaje.texto)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(mensaje.deUsuario ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(mensaje.deUsuario ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.tarjeta))
                )
            if !mensaje.deUsuario { Spacer(minLength: 40) }
        }
    }
}

/// Chips que se acomodan en varios renglones.
private struct FlujoChips: View {
    let textos: [String]
    let accion: (String) -> Void
    var body: some View {
        FlujoLayout(espacio: 8) {
            ForEach(textos, id: \.self) { t in
                Button { accion(t) } label: {
                    Text(t).font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Color.tarjeta))
                        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.3)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct FlujoLayout: Layout {
    var espacio: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, alto: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x > 0 && x + t.width > ancho { x = 0; y += alto + espacio; alto = 0 }
            x += t.width + espacio; alto = max(alto, t.height); maxX = max(maxX, x)
        }
        return CGSize(width: min(maxX, ancho), height: y + alto)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, alto: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + t.width > bounds.maxX { x = bounds.minX; y += alto + espacio; alto = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(t))
            x += t.width + espacio; alto = max(alto, t.height)
        }
    }
}

// MARK: - Estado de conexión (se muestra en Inicio, Ventas y Ajustes)

struct EstadoConexion: View {
    var compacto = false
    private var sync: Sincronizacion { .shared }

    var body: some View {
        switch sync.estado {
        case .soloEsteEquipo:
            if !compacto { fila("Se guarda solo en este equipo (iCloud apagado)", "iphone", .secondary) }
        case .sinInternet(let n):
            fila(n > 0 ? "Sin internet · \(n) \(n == 1 ? "registro guardado" : "registros guardados") en el equipo; se suben al volver la señal"
                       : "Sin internet · puedes seguir registrando, se sube al volver la señal",
                 "wifi.slash", .orange)
        case .subiendo:
            if !compacto { fila("Subiendo cambios a iCloud…", "icloud.and.arrow.up", .blue) }
        case .alDia:
            if !compacto { fila("Todo guardado en iCloud", "checkmark.icloud", .green) }
        case .error(let e):
            fila("iCloud: \(e)", "exclamationmark.icloud", .red)
        }
    }

    private func fila(_ t: String, _ icono: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icono).foregroundStyle(color)
            Text(t).font(.footnote).foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.10)))
    }
}

/// Fondo de cápsula igual al de la barra de búsqueda del sistema.
struct CapsulaBusqueda: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(Capsule().fill(.regularMaterial))
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.2)))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        }
    }
}

/// Identidad para abrir el detalle de lo que ya se guardó desde una tarjeta.
struct ReferenciaDetalle: Identifiable {
    let objectID: NSManagedObjectID
    var id: NSManagedObjectID { objectID }
}

/// Tarjeta de un borrador del asistente. Cambia al guardarse o al descartarse.
private struct TarjetaBorrador: View {
    @Environment(\.repositorio) private var repo
    @Environment(\.scenePhase) private var fase
    @State private var nav = Navegacion.shared
    let icono: String
    let color: Color
    let titulo: String
    let subtitulo: String
    let monto: String
    var renglones: [String] = []
    var avatar: (Data?, String)? = nil
    let estado: EstadoBorrador
    let etiqueta: String
    var femenino = false
    var puedeImprimir = false
    var revision = 0
    let revisar: () -> Void
    let descartar: () -> Void
    let ver: () -> Void
    let imprimir: () -> Void

    @State private var cancelada = false

    private var linea: String {
        switch estado {
        case .pendiente: subtitulo
        case .descartado: "Descartado"
        case .guardado: estado.linea(etiqueta: etiqueta, femenino: femenino, cancelada: cancelada)
        }
    }

    private var borde: Color {
        switch estado {
        case .pendiente: .orange.opacity(0.35)
        case .guardado: cancelada ? Color.secondary.opacity(0.35) : .green
        case .descartado: Color.secondary.opacity(0.2)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let avatar {
                    Avatar(foto: avatar.0, nombre: avatar.1, tam: 32)
                } else {
                    Image(systemName: icono).font(.title3).foregroundStyle(color)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(color.opacity(0.12)))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo).font(.headline).lineLimit(1)
                    Text(linea)
                        .font(.caption)
                        .foregroundStyle(colorLinea)
                        .lineLimit(2)
                        .contentTransition(.opacity)
                }
                Spacer()
                if case .guardado = estado, !cancelada {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                if !monto.isEmpty { Text(monto).font(.headline).monospacedDigit() }
            }
            if case .pendiente = estado {
                ForEach(renglones, id: \.self) { r in
                    Text("• " + r).font(.subheadline).foregroundStyle(.secondary)
                }
                Button(action: revisar) {
                    Label("Revisar y guardar", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button("Descartar", action: descartar)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            } else if case .guardado = estado {
                HStack(spacing: 8) {
                    Button(action: ver) { Label("Ver", systemImage: "eye").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    if puedeImprimir && !cancelada {
                        Button(action: imprimir) {
                            Label("Imprimir ticket", systemImage: "printer.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(borde, lineWidth: cancelada ? 1 : 1.5))
        .opacity(estado == .descartado ? 0.45 : 1)
        .padding(.trailing, 40)
        .animation(.spring(duration: 0.35), value: linea)
        .sensoryFeedback(.success, trigger: marcaGuardado)
        .onAppear(perform: revisarCancelacion)
        .onChange(of: revision) { _, _ in revisarCancelacion() }
        .onChange(of: fase) { _, f in if f == .active { revisarCancelacion() } }
        .onChange(of: nav.seccion) { _, s in if s == .preguntar { revisarCancelacion() } }
    }

    private var colorLinea: Color {
        switch estado {
        case .pendiente: .orange
        case .guardado: cancelada ? .secondary : .green
        case .descartado: .secondary
        }
    }

    /// Cambia solo al pasar a guardado. Al recrear la tarjeta ya trae el folio, así que no vibra otra vez.
    private var marcaGuardado: String {
        if case .guardado(let folio, let resumen, _) = estado { return folio ?? resumen }
        return ""
    }

    /// Al volver a la pantalla, mira si en otra sección cancelaron lo que esta tarjeta guardó.
    private func revisarCancelacion() {
        guard case .guardado(_, _, let oid) = estado else { cancelada = false; return }
        cancelada = EstadoBorrador.estaCancelado(oid, ctx: repo.contexto)
    }
}

/// Detalle de lo que se guardó desde Preguntar. Reusa la pantalla de cada tipo.
private struct DetalleGuardado: View {
    let objectID: NSManagedObjectID
    @Environment(\.repositorio) private var repo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // El gasto ya trae su propia barra con Cerrar. Los demás detalles se empujan en una pila.
        if let g = objeto as? Gasto {
            GastoFormView(gasto: g)
        } else {
            NavigationStack {
                contenido
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                    }
            }
        }
    }

    private var objeto: NSManagedObject? { try? repo.contexto.existingObject(with: objectID) }

    @ViewBuilder
    private var contenido: some View {
        if let v = objeto as? Venta {
            VentaDetalleView(venta: v)
        } else if let c = objeto as? Compra {
            CompraDetalleView(compra: c)
        } else if let a = objeto as? Abono {
            detalleAbono(a)
        } else if let c = objeto as? Contacto {
            ContactoDetalleView(contacto: c)
        } else {
            ContentUnavailableView("Ya no está", systemImage: "questionmark.folder",
                                   description: Text("No se encontró el registro."))
        }
    }

    private func detalleAbono(_ a: Abono) -> some View {
        List {
            LabeledContent("Contacto", value: a.contacto?.nombre ?? "—")
            LabeledContent("Monto", value: a.monto.valor.dinero)
            LabeledContent("Forma", value: FormaPago.leer(a.formaPago).titulo)
            LabeledContent("Estado", value: a.estado == Estado.cancelada ? "Cancelado" : "Activo")
            if let n = a.notas, !n.isEmpty { LabeledContent("Notas", value: n) }
        }
        .navigationTitle(a.direccion == "pago" ? "Pago" : "Abono")
    }
}
