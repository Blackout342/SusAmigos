//
//  ContactosView.swift
//  Lista de clientes o proveedores con búsqueda, foto y saldo.
//

import SwiftUI
import CoreData
import PhotosUI

struct ContactosView: View {
    let tipo: TipoContacto
    @FetchRequest private var contactos: FetchedResults<Contacto>
    @Environment(\.horizontalSizeClass) private var clase
    @Bindable private var nav = Navegacion.shared
    @State private var busqueda = ""
    @State private var buscarAbierto = false
    @State private var mostrarNuevo = false
    @State private var elegido: Contacto.ID?
    @State private var abierto: Contacto?
    @State private var soloConDeuda = false

    init(tipo: TipoContacto) {
        self.tipo = tipo
        _contactos = FetchRequest(
            sortDescriptors: [SortDescriptor(\Contacto.nombre)],
            predicate: Contacto.predicado(tipo),
            animation: .default)
    }

    private var filtrados: [Contacto] {
        contactos.filter { c in
            (!soloConDeuda || c.saldoEn(tipo) > 0) && (busqueda.isEmpty || c.coincide(busqueda))
        }
    }
    private var totalSaldos: Decimal { contactos.reduce(0) { $0 + max($1.saldoEn(tipo), 0) } }

    var body: some View {
        NavigationStack {
            Group {
                if clase == .regular { ancho } else { compacto }
            }
            .searchable(text: $busqueda, isPresented: $buscarAbierto, prompt: "Nombre, negocio, teléfono o ciudad")
            .fondoApp()
            .navigationTitle(tipo.plural)
            .tituloCompacto()
            .botonAyuda(tipo == .cliente ? "clientes" : "proveedores")
            .navigationDestination(for: Contacto.self) { ContactoDetalleView(contacto: $0) }
            .navigationDestination(item: $abierto) { ContactoDetalleView(contacto: $0) }
            .toolbar {
                Menu {
                    Picker("Mostrar", selection: $soloConDeuda) {
                        Text("Todos").tag(false)
                        Text(tipo == .cliente ? "Solo los que deben" : "Solo a los que debemos").tag(true)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Filtrar", systemImage: soloConDeuda ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                Button { mostrarNuevo = true } label: { Label("Nuevo", systemImage: "plus") }
                    .efectoPuntero()
            }
            .sheet(isPresented: $mostrarNuevo) { ContactoFormView(tipo: tipo, contacto: nil) }
            .onChange(of: nav.buscarPendiente) { _, pedir in
                guard pedir, nav.seccion == (tipo == .cliente ? .clientes : .proveedores) else { return }
                buscarAbierto = true
                nav.buscarPendiente = false
            }
            .onAppear {
                let seccion: Seccion = tipo == .cliente ? .clientes : .proveedores
                if nav.buscarPendiente && nav.seccion == seccion {
                    buscarAbierto = true
                    nav.buscarPendiente = false
                }
            }
        }
    }

    private var ancho: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                Resumen(titulo: tipo == .cliente ? "Nos deben" : "Debemos",
                        valor: totalSaldos.dinero, color: totalSaldos > 0 ? .red : .primary)
                Resumen(titulo: tipo.plural, valor: "\(contactos.count)", color: .primary)
            }
            .padding(12)
            Table(filtrados, selection: $elegido) {
                TableColumn(tipo == .cliente ? "Cliente" : "Proveedor") { c in
                    NavigationLink(value: c) { Text(c.nombre ?? "—") }
                }
                TableColumn("Teléfono") { Text($0.telefono?.isEmpty == false ? $0.telefono! : "—") }
                TableColumn("Último movimiento") {
                    Text($0.movimientosCronologicos.last { !$0.cancelado }?.fecha.formatted(date: .abbreviated, time: .omitted) ?? "—")
                }
                TableColumn(tipo == .cliente ? "Nos debe" : "Le debemos") { c in
                    Text(c.saldoEn(tipo).dinero).monospacedDigit()
                        .foregroundStyle(c.saldoEn(tipo) > 0 ? .red : .secondary)
                }
            }
            .contextMenu(forSelectionType: Contacto.ID.self) { ids in
                if let c = filtrados.first(where: { ids.contains($0.id) }) {
                    Button("Ver \(c.nombre ?? "")") { abierto = c }
                }
            } primaryAction: { ids in
                abierto = filtrados.first { ids.contains($0.id) }
            }
        }
    }

    private var compacto: some View {
        List {
            HStack(spacing: 12) {
                Resumen(titulo: tipo == .cliente ? "Nos deben" : "Debemos",
                        valor: totalSaldos.dinero, color: totalSaldos > 0 ? .red : .primary)
                Resumen(titulo: tipo.plural, valor: "\(contactos.count)", color: .primary)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if contactos.isEmpty {
                FilaVacia(titulo: "Sin \(tipo.plural.lowercased())", icono: "person.2", detalle: "Agrega uno con el botón +")
            } else if filtrados.isEmpty {
                FilaVacia(titulo: "Nada con \"\(busqueda)\"", icono: "magnifyingglass")
            }
            ForEach(filtrados) { c in
                NavigationLink(value: c) { ContactoFila(contacto: c, como: tipo) }
                    .filaTarjeta()
            }
        }
        .listStyle(.plain)
    }
}

extension Contacto {
    func coincide(_ texto: String) -> Bool {
        [nombre, negocio, telefono, telefono2, ciudad, correo]
            .compactMap { $0 }
            .contains { $0.localizedCaseInsensitiveContains(texto) }
    }
}

struct Resumen: View {
    let titulo: String
    let valor: String
    var color: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            Text(valor).font(.title3.bold()).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.tarjeta, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ContactoFila: View {
    @ObservedObject var contacto: Contacto
    var como: TipoContacto = .cliente
    private var saldo: Decimal { contacto.saldoEn(como) }
    private var debe: Bool { saldo > 0 }
    var body: some View {
        HStack(spacing: 12) {
            Avatar(foto: contacto.foto, nombre: contacto.nombre ?? "", tam: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(contacto.nombre ?? "").font(.body.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(saldo.dinero)
                        .font(.body.weight(debe ? .bold : .regular)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(debe ? .red : .secondary)
                }
                HStack(spacing: 8) {
                    let sub = [contacto.negocio, contacto.telefono].compactMap { $0 }.filter { !$0.isEmpty }
                    Text(contacto.esAmbos ? "Cliente y proveedor" : (sub.isEmpty ? "Sin datos" : sub.joined(separator: " · "))).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(debe ? (como == .cliente ? "Debe" : "Le debemos") : (saldo < 0 ? (como == .cliente ? "Le debemos" : "Nos debe") : "Al corriente"))
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Qué se abre desde la ficha de un contacto.
enum AccionContacto: String, Identifiable {
    case venta, compra, cobro, pago
    var id: String { rawValue }
}

struct ContactoDetalleView: View {
    @ObservedObject var contacto: Contacto
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @State private var editar = false
    /// La acción va dentro de la hoja: así "Pagar" nunca abre "Cobrar".
    @State private var accionNota: AccionContacto?
    @State private var estadoCuenta = false
    @State private var mensajeCobro = false
    @State private var editarAbono: Abono?
    @State private var porCancelar: CancelacionPendiente?
    @State private var formato: FormatoPDF = .carta
    @State private var mostrarTodos = false

    private var esCliente: Bool { !contacto.esAmbos && contacto.tipoContacto == .cliente }
    private var movimientos: [Movimiento] {
        let todos = contacto.movimientos
        return mostrarTodos ? todos : Array(todos.prefix(30))
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Avatar(foto: contacto.foto, nombre: contacto.nombre ?? "", tam: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contacto.nombre ?? "").font(.title2.bold())
                        if let n = contacto.negocio, !n.isEmpty { Text(n).foregroundStyle(.secondary) }
                        let datos = [contacto.telefono, contacto.ciudad].compactMap { $0 }.filter { !$0.isEmpty }
                        if !datos.isEmpty { Text(datos.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if contacto.esAmbos {
                    let a = contacto.saldoComo(.cliente), b = contacto.saldoComo(.proveedor), n = contacto.saldo
                    HStack(spacing: 10) {
                        Resumen(titulo: "Nos debe (ventas)", valor: a.dinero, color: a > 0 ? .red : .primary)
                        Resumen(titulo: "Le debemos (compras)", valor: b.dinero, color: b > 0 ? .orange : .primary)
                        Resumen(titulo: n >= 0 ? "Neto: nos debe" : "Neto: le debemos", valor: abs(n).dinero,
                                color: n > 0 ? .red : n < 0 ? .orange : .green)
                    }
                } else {
                    HStack(spacing: 10) {
                        Resumen(titulo: esCliente ? "Nos debe" : "Le debemos",
                                valor: contacto.saldo.dinero, color: contacto.saldo > 0 ? .red : .green)
                        Resumen(titulo: "Total en notas", valor: contacto.totalCargos.dinero)
                        Resumen(titulo: "Total abonado", valor: contacto.totalAbonos.dinero)
                    }
                }
                if contacto.limiteCredito.valor > 0 && contacto.saldo > contacto.limiteCredito.valor {
                    Label("Pasó su límite de crédito (\(contacto.limiteCredito.valor.dinero))",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                if contacto.esAmbos {
                    HStack(spacing: 8) {
                        Accion(titulo: "Venderle", icono: "cart.badge.plus") { accionNota = .venta }
                        Accion(titulo: "Comprarle", icono: "shippingbox") { accionNota = .compra }
                        Accion(titulo: "Cobrar", icono: "arrow.down.circle") { accionNota = .cobro }
                        Accion(titulo: "Pagar", icono: "arrow.up.circle") { accionNota = .pago }
                    }
                }
                HStack(spacing: 8) {
                    if !contacto.esAmbos {
                        Accion(titulo: esCliente ? "Nueva venta" : "Nueva compra", icono: esCliente ? "cart.badge.plus" : "shippingbox") { accionNota = esCliente ? .venta : .compra }
                        Accion(titulo: esCliente ? "Cobrar" : "Pagar", icono: "banknote") { accionNota = esCliente ? .cobro : .pago }
                    }
                    Accion(titulo: "Estado de cuenta", icono: "doc.text") { estadoCuenta = true }
                    if (esCliente || contacto.esAmbos) && contacto.saldo > 0 {
                        Accion(titulo: "Mensaje", icono: "message") { mensajeCobro = true }
                    }
                }
            }
            .listRowSeparator(.hidden)

            Section {
                if movimientos.isEmpty {
                    Text("Sin movimientos todavía").foregroundStyle(.secondary)
                }
                ForEach(movimientos) { m in
                    filaMovimiento(m)
                }
                if !mostrarTodos && contacto.movimientos.count > 30 {
                    Button("Ver los \(contacto.movimientos.count) movimientos") { mostrarTodos = true }
                }
            } header: {
                HStack {
                    Text("Movimientos")
                    Spacer()
                    Text("Saldo").font(.caption)
                }
            }

            Section("Datos") {
                Dato("Teléfono", contacto.telefono)
                Dato("Teléfono 2", contacto.telefono2)
                Dato("Correo", contacto.correo)
                Dato("Dirección", contacto.direccion)
                Dato("Ciudad", contacto.ciudad)
                if contacto.limiteCredito.valor > 0 { LabeledContent("Límite de crédito", value: contacto.limiteCredito.valor.dinero) }
                Dato("Notas", contacto.notas)
                Text("Registrado por \(contacto.creadoPor ?? "—") el \(contacto.creadoEn?.corta ?? "—")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(contacto.nombre ?? "")
        .navigationDestination(for: Venta.self) { VentaDetalleView(venta: $0) }
        .navigationDestination(for: Compra.self) { CompraDetalleView(compra: $0) }
        .toolbar { Button("Editar") { editar = true } }
        .sheet(isPresented: $editar) { ContactoFormView(tipo: contacto.tipoContacto, contacto: contacto) }
        .sheet(item: $accionNota) { accion in
            switch accion {
            case .venta: VentaFormView(venta: nil, clienteInicial: contacto)
            case .compra: CompraFormView(compra: nil, proveedorInicial: contacto)
            case .cobro: AbonoFormView(tipo: .cliente, contactoInicial: contacto)
            case .pago: AbonoFormView(tipo: .proveedor, contactoInicial: contacto)
            }
        }
        .sheet(item: $editarAbono) { a in AbonoFormView(tipo: a.direccion == "pago" ? .proveedor : .cliente, abono: a) }
        .sheet(isPresented: $mensajeCobro) { MensajeCobroView(contacto: contacto) }
        .confirmaCancelacion($porCancelar)
        .sheet(isPresented: $estadoCuenta) {
            let hasta = Date()
            let desde = Calendar.current.date(byAdding: .month, value: -2, to: hasta) ?? hasta
            HojaImpresion(titulo: "Estado de cuenta",
                          reporte: Reportes.estadoDeCuenta(contacto, desde: desde, hasta: hasta), formato: $formato)
        }
    }

    @ViewBuilder
    private func filaMovimiento(_ m: Movimiento) -> some View {
        let fila = MovimientoFila(m: m)
        switch m.tipo {
        case .venta:
            if let v = m.objeto as? Venta { NavigationLink(value: v) { fila } } else { fila }
        case .compra:
            if let c = m.objeto as? Compra { NavigationLink(value: c) { fila } } else { fila }
        case .abono:
            if let a = m.objeto as? Abono, !m.cancelado {
                fila.contextMenu {
                    Button("Editar abono") { editarAbono = a }
                    Button("Cancelar abono", role: .destructive) { porCancelar = .abono(a) { Acciones.cancelar(a, ctx: ctx) } }
                }
                .swipeActions {
                    Button("Cancelar") { porCancelar = .abono(a) { Acciones.cancelar(a, ctx: ctx) } }.tint(.red)
                }
            } else {
                fila
            }
        }
    }
}

/// Botón de acción grande en el detalle de contacto.
struct Accion: View {
    let titulo: String
    let icono: String
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            VStack(spacing: 4) {
                Image(systemName: icono).font(.title3)
                Text(titulo).font(.caption.weight(.medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .efectoPuntero()
        .foregroundStyle(Color.accentColor)
    }
}

/// Renglón de dato que solo aparece si tiene valor.
struct Dato: View {
    let titulo: String
    let valor: String?
    init(_ titulo: String, _ valor: String?) { self.titulo = titulo; self.valor = valor }
    var body: some View {
        if let valor, !valor.isEmpty { LabeledContent(titulo, value: valor) }
    }
}

struct MovimientoFila: View {
    let m: Movimiento
    private var monto: String { m.cargo > 0 ? "+" + m.cargo.dinero : "−" + m.abono.dinero }
    private var color: Color {
        if m.cancelado { return .secondary }
        return m.cargo > 0 ? .red : .green
    }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: m.tipo == .abono ? "arrow.down.circle.fill" : "doc.text.fill")
                .foregroundStyle(m.cancelado ? Color.secondary : (m.tipo == .abono ? Color.green : Color.accentColor))
            VStack(alignment: .leading, spacing: 1) {
                Text(m.concepto + (m.cancelado ? " · cancelado" : "")).strikethrough(m.cancelado)
                Text(m.fecha.corta).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(monto).monospacedDigit().foregroundStyle(color)
            Text(m.saldoDespues.dinero).monospacedDigit().font(.caption)
                .foregroundStyle(.secondary).frame(minWidth: 80, alignment: .trailing)
        }
    }
}

struct ContactoFormView: View {
    let tipo: TipoContacto
    let contacto: Contacto?
    var nombreInicial = ""
    var telefonoInicial = ""
    /// Se llama solo si el guardado sí se escribió. Desde otras pantallas queda en nil.
    var alGuardar: ((NSManagedObject) -> Void)? = nil
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var nombre = ""
    @State private var negocio = ""
    @State private var telefono = ""
    @State private var telefono2 = ""
    @State private var correo = ""
    @State private var direccion = ""
    @State private var ciudad = ""
    @State private var limite: Decimal = 0
    @State private var notas = ""
    @State private var foto: Data?
    @State private var fotoItem: PhotosPickerItem?
    @State private var errorGuardar: String?
    @State private var guardada = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        Avatar(foto: foto, nombre: nombre, tam: 72)
                        VStack(alignment: .leading, spacing: 6) {
                            PhotosPicker(selection: $fotoItem, matching: .images) {
                                Label(foto == nil ? "Agregar foto" : "Cambiar foto", systemImage: "camera")
                            }
                            if foto != nil {
                                Button("Quitar foto", role: .destructive) { foto = nil }
                                    .font(.caption)
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }
                Section("Datos principales") {
                    TextField("Nombre *", text: $nombre)
                    TextField("Negocio / carnicería", text: $negocio)
                    TextField("Teléfono", text: $telefono)
                    TextField("Teléfono 2", text: $telefono2)
                    TextField("Correo", text: $correo)
                }
                Section("Ubicación") {
                    TextField("Dirección", text: $direccion)
                    TextField("Ciudad", text: $ciudad)
                }
                Section("Crédito") {
                    LabeledContent("Límite de crédito") {
                        CampoDecimal(valor: $limite)
                            .multilineTextAlignment(.trailing)
                    }
                    TextField("Notas", text: $notas, axis: .vertical).lineLimit(2...4)
                }
                if contacto != nil {
                    Section {
                        Button("Desactivar \(tipo.titulo.lowercased())", role: .destructive, action: desactivar)
                    } footer: {
                        Text("No se borra: deja de aparecer en la lista pero se conserva su historial.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(contacto == nil ? "Nuevo \(tipo.titulo.lowercased())" : "Editar")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar)
                        .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: cargar)
            .alertaGuardado($errorGuardar)
            .onChange(of: fotoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        foto = Imagenes.comprimir(data)
                    }
                }
            }
        }
        .tamanoMac(440, 540)
    }

    private func cargar() {
        guard let c = contacto else {
            if nombre.isEmpty { nombre = nombreInicial; telefono = telefonoInicial }
            return
        }
        nombre = c.nombre ?? ""; negocio = c.negocio ?? ""
        telefono = c.telefono ?? ""; telefono2 = c.telefono2 ?? ""
        correo = c.correo ?? ""; direccion = c.direccion ?? ""; ciudad = c.ciudad ?? ""
        limite = c.limiteCredito.valor; notas = c.notas ?? ""; foto = c.foto
    }

    private func guardar() {
        guard !guardada else { return }
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        let c: Contacto
        if let existente = contacto {
            c = existente
            Registro.anotar(ctx, accion: "editó", entidad: "Contacto", referencia: c.id,
                            detalle: "\(tipo.titulo) \(c.nombre ?? "") → datos actualizados")
        } else {
            c = repo.nuevoContacto()
            c.id = UUID(); c.tipo = tipo.rawValue; c.activo = true
            c.creadoPor = UsuarioActual.nombre; c.creadoEn = .now
            Registro.anotar(ctx, accion: "creó", entidad: "Contacto", referencia: c.id,
                            detalle: "\(tipo.titulo) \(limpio)")
        }
        c.nombre = limpio; c.negocio = negocio; c.telefono = telefono; c.telefono2 = telefono2
        c.correo = correo; c.direccion = direccion; c.ciudad = ciudad
        c.limiteCredito = NSDecimalNumber(decimal: limite); c.notas = notas; c.foto = foto
        if let motivo = repo.errorAlGuardar() { errorGuardar = motivo; return }
        guardada = true
        alGuardar?(c)
        AvisoBreve.shared.mostrar("✓ \(tipo.titulo) guardado")
        dismiss()
    }

    private func desactivar() {
        guard let c = contacto else { return }
        c.activo = false
        Registro.anotar(ctx, accion: "canceló", entidad: "Contacto", referencia: c.id,
                        detalle: "Desactivó \(tipo.titulo.lowercased()) \(c.nombre ?? "")")
        if let motivo = repo.errorAlGuardar() { errorGuardar = motivo; return }
        dismiss()
    }
}

/// Selector de contacto con búsqueda (para ventas y compras).
struct SelectorContacto: View {
    let tipo: TipoContacto
    @Binding var seleccion: Contacto?
    @Environment(\.dismiss) private var dismiss
    @FetchRequest private var contactos: FetchedResults<Contacto>
    @State private var busqueda = ""
    @State private var nuevo = false
    @State private var elegido: NSManagedObjectID?

    private func elegir(_ c: Contacto) {
        seleccion = c
        dismiss()
    }

    init(tipo: TipoContacto, seleccion: Binding<Contacto?>) {
        self.tipo = tipo
        _seleccion = seleccion
        _contactos = FetchRequest(sortDescriptors: [SortDescriptor(\Contacto.nombre)],
                                  predicate: Contacto.predicado(tipo))
    }

    private var filtrados: [Contacto] {
        busqueda.isEmpty ? Array(contactos) : contactos.filter { $0.coincide(busqueda) }
    }

    var body: some View {
        NavigationStack {
            // Selección nativa de lista: funciona con clic, con teclado (flechas + Enter) y en iPhone con toque.
            List(filtrados, id: \.objectID, selection: $elegido) { c in
                ContactoFila(contacto: c, como: tipo)
                    .contentShape(Rectangle())
                    .onTapGesture { elegir(c) }
            }
            .onChange(of: elegido) { _, id in
                if let id, let c = filtrados.first(where: { $0.objectID == id }) { elegir(c) }
            }
            .searchable(text: $busqueda, prompt: "Buscar \(tipo.titulo.lowercased())")
            // Escribir el nombre y Enter: si queda uno solo (o el primero), se elige. Rápido para capturar.
            .onSubmit(of: .search) {
                if let primero = filtrados.first { elegir(primero) }
            }
            .navigationTitle("Elegir \(tipo.titulo.lowercased())")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { nuevo = true } label: { Label("Nuevo", systemImage: "plus") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $nuevo) { ContactoFormView(tipo: tipo, contacto: nil) }
        }
        .tamanoMac(420, 480)
    }
}
