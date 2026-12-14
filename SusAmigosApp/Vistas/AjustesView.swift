//
//  AjustesView.swift
//  Ajustes organizados: perfil arriba y cada tema en su propia página.
//

import SwiftUI
import CoreData
import CloudKit
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

// MARK: - Preferencias (claves guardadas por dispositivo)

enum Pref {
    static let tema = "tema"                              // sistema / claro / oscuro
    static let tamanoTexto = "tamanoTexto"                // normal / grande / muyGrande
    static let abrirCliente = "abrirClienteAlIniciar"     // Bool
    static let sugerirPrecio = "sugerirPrecio"            // Bool
    static let imprimirAlGuardar = "imprimirTicketAlGuardar"
    static let formatoImpresion = "formatoImpresion"      // carta / ticket
    static let vibracion = "vibracionRueda"               // Bool
    static let graficaInicio = "mostrarGraficaInicio"     // Bool
    static let primerosPasos = "ocultarPrimerosPasos"     // Bool (ocultar)
}

enum Tema: String, CaseIterable, Identifiable {
    case sistema, claro, oscuro
    var id: String { rawValue }
    var titulo: String { switch self { case .sistema: "Automático"; case .claro: "Claro"; case .oscuro: "Oscuro" } }
    var esquema: ColorScheme? { switch self { case .sistema: nil; case .claro: .light; case .oscuro: .dark } }
}

enum TamanoTexto: String, CaseIterable, Identifiable {
    case normal, grande, muyGrande
    var id: String { rawValue }
    var titulo: String { switch self { case .normal: "Normal"; case .grande: "Grande"; case .muyGrande: "Muy grande" } }
    var dynamic: DynamicTypeSize { switch self { case .normal: .large; case .grande: .xLarge; case .muyGrande: .xxxLarge } }
}

/// Aplica tema y tamaño de letra a toda la app.
struct AplicarPreferencias: ViewModifier {
    @AppStorage(Pref.tema) private var tema = Tema.sistema.rawValue
    @AppStorage(Pref.tamanoTexto) private var tamano = TamanoTexto.normal.rawValue

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(Tema(rawValue: tema)?.esquema)
            .dynamicTypeSize((TamanoTexto(rawValue: tamano) ?? .normal).dynamic)
    }
}

// MARK: - Pantalla principal de Ajustes

struct AjustesView: View {
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @FetchRequest(sortDescriptors: [SortDescriptor(\Usuario.nombre)], predicate: NSPredicate(format: "activo == YES"))
    private var usuarios: FetchedResults<Usuario>
    @State private var editarUsuario: Usuario?
    @State private var cambiarPIN: Usuario?
    @AppStorage(Pref.tema) private var tema = Tema.sistema.rawValue
    @AppStorage("ultimoRespaldo") private var ultimoRespaldo: Double = 0
    @State private var mensajeEsquema: String?

    private var yo: Usuario? { usuarios.first { $0.id?.uuidString == usuarioID } }

    var body: some View {
        NavigationStack {
            Form {
                // Tarjeta de perfil
                Section {
                    if let yo {
                        HStack(spacing: 14) {
                            AvatarUsuario(usuario: yo, tam: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(yo.nombre ?? "").font(.title3.bold())
                                Text(yo.puesto?.isEmpty == false ? yo.puesto! : "Usuario de este dispositivo")
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Editar") { editarUsuario = yo }
                        }
                        .padding(.vertical, 4)
                    }
                    HStack(spacing: 8) {
                        if let yo {
                            BotonAjuste(titulo: "Cambiar PIN", icono: "lock.rotation") { cambiarPIN = yo }
                        }
                        BotonAjuste(titulo: "Bloquear", icono: "lock.fill") { Sesion.bloquear() }
                        BotonAjuste(titulo: "Cambiar usuario", icono: "person.2.circle") { Sesion.bloquear(cambiarUsuario: true) }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }

                Section("Preferencias") {
                    Enlace(titulo: "Apariencia", icono: "paintbrush.fill", color: .purple,
                           detalle: Tema(rawValue: tema)?.titulo) { AparienciaAjustes() }
                    Enlace(titulo: "Ventas y captura", icono: "cart.fill", color: .blue) { CapturaAjustes() }
                    Enlace(titulo: "Impresión y tickets", icono: "printer.fill", color: .gray) { ImpresionAjustes() }
                    Enlace(titulo: "Seguridad", icono: "lock.shield.fill", color: .red) { SeguridadAjustes() }
                    Enlace(titulo: "Cierre del día", icono: "moon.stars.fill", color: .indigo) { CierreAjustes() }
                }

                Section("iCloud") {
                    if !PersistenceController.usarICloud {
                        Text("iCloud desactivado en esta versión de desarrollo")
                            .foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Estado", value: PersistenceController.shared.textoEstadoCuenta)
                        LabeledContent("Cuenta", value: PersistenceController.shared.nombreCuenta ?? "Sin nombre")
                        if PersistenceController.shared.modoLocal {
                            Text("Los cambios se guardan en este dispositivo.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    #if DEBUG
                    Button("Subir esquema a CloudKit") {
                        mensajeEsquema = PersistenceController.shared.subirEsquemaCloudKit()
                    }
                    .disabled(!PersistenceController.usarICloud)
                    #endif
                }

                Section("Usuarios") {
                    Enlace(titulo: "Invitaciones", icono: "person.badge.plus", color: .cyan,
                           detalle: PersistenceController.shared.esInvitado ? "Invitado" : "Dueño") { UsuariosNubeView() }
                }

                Section("Negocio") {
                    Enlace(titulo: "Datos del negocio", icono: "building.2.fill", color: .orange,
                           detalle: PersistenceController.shared.empresaActual()?.nombre) { NegocioAjustes() }
                    Enlace(titulo: "Personas", icono: "person.3.fill", color: .teal,
                           detalle: "\(usuarios.count)") { PersonasAjustes() }
                    Enlace(titulo: "iCloud y compartir", icono: "icloud.fill", color: .cyan,
                           detalle: PersistenceController.usarICloud ? "Activo" : "Apagado") { ICloudAjustes() }
                }

                Section("Datos") {
                    Enlace(titulo: "Respaldo", icono: "externaldrive.fill", color: .green,
                           detalle: ultimoRespaldo > 0 ? Date(timeIntervalSince1970: ultimoRespaldo).formatted(.dateTime.day().month(.abbreviated)) : "Nunca") { RespaldoAjustes() }
                    Enlace(titulo: "Bitácora", icono: "clock.arrow.circlepath", color: .indigo) { BitacoraView() }
                    #if DEBUG
                    Enlace(titulo: "Pruebas", icono: "hammer.fill", color: .brown, detalle: "Desarrollo") { PruebasAjustes() }
                    #endif
                }

                Section {
                    LabeledContent("Versión", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0")
                }
            }
            .formStyle(.grouped)
            .fondoApp()
            .navigationTitle("Ajustes")
            .tituloCompacto()
            .sheet(item: $editarUsuario) { PerfilFormView(usuario: $0) }
            .sheet(item: $cambiarPIN) { CambiarPINView(usuario: $0) }
            .alert("Esquema de CloudKit", isPresented: Binding(get: { mensajeEsquema != nil }, set: { if !$0 { mensajeEsquema = nil } })) {
                Button("Aceptar") { mensajeEsquema = nil }
            } message: {
                Text(mensajeEsquema ?? "")
            }
        }
    }
}

/// Renglón con ícono de color que abre una página de ajustes.
struct Enlace<Destino: View>: View {
    let titulo: String
    let icono: String
    let color: Color
    var detalle: String? = nil
    @ViewBuilder let destino: () -> Destino

    var body: some View {
        NavigationLink {
            destino()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icono)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(color.gradient))
                Text(titulo)
                Spacer()
                if let detalle { Text(detalle).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }
}

struct BotonAjuste: View {
    let titulo: String
    let icono: String
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            VStack(spacing: 4) {
                Image(systemName: icono).font(.title3)
                Text(titulo).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .efectoPuntero()
        .foregroundStyle(Color.accentColor)
    }
}

// MARK: - Apariencia

struct AparienciaAjustes: View {
    @AppStorage(Pref.tema) private var tema = Tema.sistema.rawValue
    @AppStorage(Pref.tamanoTexto) private var tamano = TamanoTexto.normal.rawValue
    @AppStorage(Pref.graficaInicio) private var grafica = true
    @AppStorage(Pref.primerosPasos) private var ocultarPasos = false
    @AppStorage(Pref.vibracion) private var vibracion = true

    var body: some View {
        Form {
            Section {
                Picker("Tema", selection: $tema) {
                    ForEach(Tema.allCases) { Text($0.titulo).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } header: { Text("Tema") } footer: { Text("Automático sigue el modo claro/oscuro del dispositivo.") }

            Section {
                Picker("Tamaño de letra", selection: $tamano) {
                    ForEach(TamanoTexto.allCases) { Text($0.titulo).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("Así se verá el texto: Venta folio 85 · $26,125.00")
                    .foregroundStyle(.secondary)
            } header: { Text("Letra") } footer: { Text("Útil si se te cansa la vista. En iPhone se nota más.") }

            Section("Inicio") {
                Toggle("Mostrar gráfica de ventas", isOn: $grafica)
                Toggle("Mostrar guía de primeros pasos", isOn: Binding(get: { !ocultarPasos }, set: { ocultarPasos = !$0 }))
            }
            if Plataforma.esTelefono {
                Section("Rueda de navegación") {
                    Toggle("Vibrar al girar", isOn: $vibracion)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Apariencia")
    }
}

// MARK: - Ventas y captura

struct CapturaAjustes: View {
    @AppStorage(Pref.abrirCliente) private var abrirCliente = true
    @AppStorage(Pref.sugerirPrecio) private var sugerirPrecio = true
    @State private var serie = Folios.serie
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }

    var body: some View {
        Form {
            Section {
                Picker("Letra de este equipo", selection: $serie) {
                    ForEach(Folios.letras, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: serie) { _, l in Folios.serie = l }
                LabeledContent("Siguiente venta", value: Folios.texto(Folios.siguiente("Venta", ctx: ctx, letra: serie)))
                    .id(serie)
            } header: {
                Text("Folios")
            } footer: {
                Text("Cada teléfono o Mac usa su propia letra (A-1, A-2… / B-1, B-2…). Así, aunque varios registren ventas sin internet al mismo tiempo, nunca se repite un folio. Ponle una letra distinta a cada equipo.")
            }
            Section {
                Toggle("Abrir el buscador de cliente al empezar una venta", isOn: $abrirCliente)
                Toggle("Sugerir el último precio que se le dio al cliente", isOn: $sugerirPrecio)
            } footer: {
                Text("Con el buscador abierto solo escribes el nombre y presionas Retorno. El precio sugerido se puede cambiar en cada renglón.")
            }
            Section("Atajos de teclado (Mac)") {
                LabeledContent("Nueva venta", value: "⌘N")
                LabeledContent("Guardar", value: "⌘↩")
                LabeledContent("Guardar y otra", value: "⇧⌘↩")
                LabeledContent("Imprimir reporte", value: "⌘P")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Ventas y captura")
    }
}

// MARK: - Impresión

struct ImpresionAjustes: View {
    @AppStorage(Pref.imprimirAlGuardar) private var imprimirAlGuardar = false
    @AppStorage(Pref.formatoImpresion) private var formato = FormatoPDF.carta.rawValue
    @AppStorage("mensajeTicket") private var mensajeTicket = "¡Gracias por su compra!"

    var body: some View {
        Form {
            Section {
                Toggle("Imprimir ticket al guardar una venta", isOn: $imprimirAlGuardar)
                Picker("Formato de reportes", selection: $formato) {
                    ForEach(FormatoPDF.allCases) { Text($0.titulo).tag($0.rawValue) }
                }
            } footer: {
                Text("El ticket es de 80 mm para impresoras térmicas compatibles con AirPrint.")
            }
            Section("Mensaje al final del ticket") {
                TextField("Mensaje", text: $mensajeTicket)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Impresión y tickets")
    }
}

// MARK: - Seguridad

struct SeguridadAjustes: View {
    @AppStorage("minutosBloqueo") private var minutosBloqueo = 5
    @FetchRequest(sortDescriptors: [SortDescriptor(\Usuario.nombre)], predicate: NSPredicate(format: "activo == YES"))
    private var usuarios: FetchedResults<Usuario>
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @State private var biometria = false
    private var yo: Usuario? { usuarios.first { $0.id?.uuidString == usuarioID } }

    var body: some View {
        Form {
            Section {
                Picker("Pedir PIN si no se usa", selection: $minutosBloqueo) {
                    Text("1 minuto").tag(1)
                    Text("5 minutos").tag(5)
                    Text("15 minutos").tag(15)
                    Text("30 minutos").tag(30)
                    Text("Nunca").tag(0)
                }
            } footer: {
                Text("La app siempre pide PIN al abrirse. Esto es para cuando se queda abierta sin usar.")
            }
            if let yo {
                Section {
                    Toggle(isOn: $biometria) {
                        Label("Entrar con \(Biometria.nombre)", systemImage: Biometria.icono)
                    }
                    .disabled(!Biometria.disponible)
                    .onChange(of: biometria) { _, on in Biometria.activar(on, para: yo) }
                } header: {
                    Text("Mi cuenta (\(yo.nombre ?? ""))")
                } footer: {
                    Text(Biometria.disponible
                         ? "Es por cuenta y por equipo. La primera vez se entra con PIN; después se usa \(Biometria.nombre), y el PIN sigue sirviendo si falla. Ojo: \(Biometria.nombre) reconoce a quien esté registrado en el equipo, así que en un teléfono que usan varias personas conviene dejarlo solo en la cuenta del dueño del teléfono."
                         : "Este equipo no tiene Face ID ni Touch ID configurado.")
                }
                .onAppear { biometria = Biometria.activa(yo) }
            }
            Section {
                Button { Sesion.bloquear() } label: { Label("Bloquear ahora", systemImage: "lock.fill") }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Seguridad")
    }
}

// MARK: - Negocio

struct NegocioAjustes: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @AppStorage("negocioTelefono") private var telefono = ""
    @AppStorage("negocioDireccion") private var direccion = ""
    @State private var nombre = ""

    var body: some View {
        Form {
            Section {
                TextField("Nombre del negocio", text: $nombre)
                    .onSubmit(guardarNombre)
                TextField("Dirección", text: $direccion)
                TextField("Teléfono", text: $telefono)
            } footer: {
                Text("Salen arriba de los tickets y reportes.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Datos del negocio")
        .onAppear { nombre = PersistenceController.shared.empresaActual()?.nombre ?? "" }
        .onDisappear(perform: guardarNombre)
    }

    private func guardarNombre() {
        guard let e = PersistenceController.shared.empresaActual() else { return }
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty, limpio != e.nombre else { return }
        Registro.anotar(ctx, accion: "editó", entidad: "Negocio", referencia: e.id,
                        detalle: "Nombre: \(e.nombre ?? "") → \(limpio)")
        e.nombre = limpio
        try? repo.guardar()
    }
}

// MARK: - Personas

struct PersonasAjustes: View {
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @FetchRequest(sortDescriptors: [SortDescriptor(\Usuario.nombre)], predicate: NSPredicate(format: "activo == YES"))
    private var usuarios: FetchedResults<Usuario>
    @State private var editar: Usuario?
    @State private var nuevo = false

    var body: some View {
        Form {
            Section {
                ForEach(usuarios) { u in
                    Button { editar = u } label: {
                        HStack(spacing: 10) {
                            AvatarUsuario(usuario: u, tam: 36)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(u.nombre ?? "")
                                if let p = u.puesto, !p.isEmpty { Text(p).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if u.id?.uuidString == usuarioID {
                                Text("Tú").font(.caption.bold()).foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button { nuevo = true } label: { Label("Agregar persona", systemImage: "person.badge.plus") }
            } footer: {
                Text("Cada persona entra con su foto y su PIN. Lo que registra queda a su nombre en la bitácora.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Personas")
        .sheet(item: $editar) { PerfilFormView(usuario: $0) }
        .sheet(isPresented: $nuevo) { PerfilFormView(usuario: nil) }
    }
}

// MARK: - iCloud

struct ICloudAjustes: View {
    @State private var estado = "Revisando…"
    private var sync: Sincronizacion { .shared }

    var body: some View {
        Form {
            Section {
                if !PersistenceController.usarICloud {
                    Text("iCloud desactivado en esta versión de desarrollo")
                        .foregroundStyle(.secondary)
                } else {
                    LabeledContent("Sincronización", value: PersistenceController.shared.modoLocal ? "Solo este dispositivo" : "iCloud activo")
                    LabeledContent("Cuenta de iCloud", value: estado)
                    if !PersistenceController.shared.modoLocal {
                        if PersistenceController.shared.esInvitado {
                            Label("Estás usando un negocio que te compartieron.", systemImage: "person.2.fill")
                        } else {
                            ShareLink(item: NegocioCompartible(),
                                      preview: SharePreview(PersistenceController.shared.nombreVisible)) {
                                Label("Invitar a otra persona", systemImage: "person.badge.plus")
                            }
                        }
                    }
                }
            } footer: {
                Text(!PersistenceController.usarICloud
                     ? "iCloud desactivado en esta versión de desarrollo"
                     : PersistenceController.shared.modoLocal
                     ? "iCloud no está disponible en este momento. Los cambios se quedan en este dispositivo."
                     : "Invita a las personas que van a capturar. Cada quien entra con su propio Apple ID y todos ven lo mismo.")
            }
            Section {
                EstadoConexion()
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                LabeledContent("Internet", value: sync.enLinea ? "Conectado" : "Sin conexión")
                if !PersistenceController.shared.modoLocal {
                    LabeledContent("Por subir", value: "\(sync.pendientes)")
                    LabeledContent("Última subida",
                                   value: sync.ultimaSubida?.formatted(date: .abbreviated, time: .shortened) ?? "Nunca")
                }
                if let url = Sincronizacion.archivoPendientes, FileManager.default.fileExists(atPath: url.path) {
                    ShareLink(item: url) {
                        Label("Compartir respaldo de lo que falta subir", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Sin internet")
            } footer: {
                Text("Las ventas, compras, cobros y gastos se guardan primero en este equipo, así que puedes seguir trabajando sin señal. Cuando vuelve el internet se suben solas a iCloud. Mientras falte algo por subir, también se guarda un respaldo extra en el equipo por si acaso (se restaura en Respaldo).")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("iCloud y compartir")
        .task {
            guard PersistenceController.usarICloud else {
                estado = "iCloud desactivado en esta versión de desarrollo"
                return
            }
            guard !PersistenceController.shared.modoLocal else { estado = PersistenceController.shared.textoEstadoCuenta; return }
            estado = PersistenceController.shared.nombreCuenta.map { "\($0) · \(PersistenceController.shared.textoEstadoCuenta)" }
                ?? PersistenceController.shared.textoEstadoCuenta
        }
    }
}

// MARK: - Respaldo

struct RespaldoAjustes: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @AppStorage("ultimoRespaldo") private var ultimoRespaldo: Double = 0
    @State private var exportando = false
    @State private var importando = false
    @State private var documento: ArchivoRespaldo?
    @State private var mensaje: String?
    @State private var urlJSON: URL?
    @State private var urlCSV: URL?

    var body: some View {
        Form {
            Section {
                LabeledContent("Último respaldo automático",
                               value: ultimoRespaldo > 0 ? Date(timeIntervalSince1970: ultimoRespaldo).corta : "Todavía no")
                Button {
                    do {
                        documento = ArchivoRespaldo(data: try Respaldo.exportar(ctx: ctx))
                        exportando = true
                    } catch {
                        mensaje = "No se pudo crear el respaldo: \(error.localizedDescription)"
                    }
                } label: { Label("Guardar respaldo en un archivo…", systemImage: "square.and.arrow.down") }
                Button { importando = true } label: {
                    Label("Restaurar desde un respaldo…", systemImage: "arrow.counterclockwise")
                }
                Button("Preparar JSON y CSV para compartir", action: prepararCompartir)
                if let urlJSON {
                    ShareLink(item: urlJSON) { Label("Compartir JSON", systemImage: "square.and.arrow.up") }
                }
                if let urlCSV {
                    ShareLink(item: urlCSV) { Label("Compartir CSV de ventas, compras y gastos", systemImage: "tablecells") }
                }
                #if os(macOS)
                if let carpeta = Respaldo.carpeta {
                    Button { NSWorkspace.shared.open(carpeta) } label: {
                        Label("Abrir carpeta de respaldos automáticos", systemImage: "folder")
                    }
                }
                #endif
            } footer: {
                Text("La app guarda una copia diaria en este dispositivo (los últimos 15 días). Guarda un respaldo en USB, Drive o correo de vez en cuando. Restaurar solo agrega lo que falta: nunca borra ni duplica.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Respaldo")
        .fileExporter(isPresented: $exportando, document: documento, contentType: .json,
                      defaultFilename: Respaldo.nombreArchivo()) { resultado in
            if case .failure(let e) = resultado { mensaje = "No se guardó: \(e.localizedDescription)" }
            else {
                mensaje = "Respaldo guardado."
                UserDefaults.standard.set(true, forKey: "respaldoManual")
            }
        }
        .fileImporter(isPresented: $importando, allowedContentTypes: [.json]) { restaurar($0) }
        .alert("Respaldo", isPresented: Binding(get: { mensaje != nil }, set: { if !$0 { mensaje = nil } })) {
            Button("Aceptar") { mensaje = nil }
        } message: {
            Text(mensaje ?? "")
        }
    }

    /// Escribe el JSON y el CSV en temporales para que ShareLink los entregue.
    private func prepararCompartir() {
        let tmp = FileManager.default.temporaryDirectory
        do {
            let json = try Respaldo.exportar(ctx: ctx)
            let destino = tmp.appendingPathComponent(Respaldo.nombreArchivo())
            try json.write(to: destino, options: .atomic)
            urlJSON = destino
            let csv = try Respaldo.exportarCSV(ctx: ctx)
            let destinoCSV = tmp.appendingPathComponent("Movimientos.csv")
            try csv.write(to: destinoCSV, options: .atomic)
            urlCSV = destinoCSV
        } catch {
            mensaje = "No se pudo preparar el archivo: \(error.localizedDescription)"
        }
    }

    private func restaurar(_ resultado: Result<URL, Error>) {
        switch resultado {
        case .failure(let e):
            mensaje = e.localizedDescription
        case .success(let url):
            let acceso = url.startAccessingSecurityScopedResource()
            defer { if acceso { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let r = try Respaldo.restaurar(data, ctx: ctx)
                Registro.anotar(ctx, accion: "creó", entidad: "Respaldo", referencia: nil,
                                detalle: "Restauró \(r.nuevos) registros desde \(url.lastPathComponent)")
                try? repo.guardar()
                mensaje = "Listo: se agregaron \(r.nuevos) registros. \(r.existentes) ya existían."
            } catch {
                mensaje = "No se pudo restaurar: \(error.localizedDescription)"
            }
        }
    }
}

#if DEBUG
struct PruebasAjustes: View {
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    var body: some View {
        Form {
            Section {
                Button("Cargar datos de ejemplo") { DatosEjemplo.cargar(ctx: ctx) }
                Button("Quitar datos de ejemplo", role: .destructive) { DatosEjemplo.borrar(ctx: ctx) }
            } footer: {
                Text("Crea clientes, proveedores, compras, ventas, abonos y gastos de los últimos 20 días marcados como [ejemplo]. Quitarlos no toca los datos reales.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Pruebas")
    }
}
#endif

enum Preferencia {
    /// Lee un ajuste Sí/No; si nunca se ha cambiado, vale `porDefecto`.
    static func bool(_ clave: String, porDefecto: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: clave) as? Bool ?? porDefecto
    }
}
