//
//  BitacoraView.swift
//  Historial de todo lo que se hizo: quién, cuándo y qué.
//

import SwiftUI
import CoreData

struct BitacoraView: View {
    @FetchRequest private var registros: FetchedResults<Bitacora>
    @Environment(\.repositorio) private var repo
    @FetchRequest(sortDescriptors: []) private var usuariosPerfil: FetchedResults<Usuario>
    @State private var busqueda = ""
    @State private var buscarAbierto = false
    @State private var nav = Navegacion.shared
    @State private var usuario = "Todos"
    @State private var accion = "Todas"
    @State private var dispositivo = "Todos"
    @State private var limite = 200
    private var filtrando: Bool { usuario != "Todos" || accion != "Todas" || dispositivo != "Todos" }

    @State private var usuarios = ["Todos"]
    /// Equipos que ya aparecen en el historial. "—" son los registros viejos, sin dispositivo.
    @State private var dispositivos = ["Todos"]

    init() {
        // Por lotes: el historial crece sin límite y no hace falta tenerlo entero en memoria.
        let r = Bitacora.fetchRequest()
        r.sortDescriptors = [NSSortDescriptor(key: "fecha", ascending: false)]
        r.fetchBatchSize = 100
        _registros = FetchRequest(fetchRequest: r, animation: .default)
    }

    private var filtro: NSPredicate? {
        var p: [NSPredicate] = []
        if usuario != "Todos" { p.append(NSPredicate(format: "usuario == %@", usuario)) }
        if accion != "Todas" { p.append(NSPredicate(format: "accion == %@", accion)) }
        if dispositivo == "—" { p.append(NSPredicate(format: "dispositivo == nil OR dispositivo == ''")) }
        else if dispositivo != "Todos" { p.append(NSPredicate(format: "dispositivo == %@", dispositivo)) }
        let t = busqueda.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty {
            let folios = Folios.candidatos(t).map { NSNumber(value: $0) }
            p.append(NSPredicate(format: "detalle CONTAINS[cd] %@ OR entidad CONTAINS[cd] %@ OR (folio > 0 AND folio IN %@)", t, t, folios))
        }
        return p.isEmpty ? nil : NSCompoundPredicate(andPredicateWithSubpredicates: p)
    }

    private func cargarOpciones() {
        usuarios = ["Todos"] + Dispositivo.distintos("usuario", ctx: repo.contexto).compactMap { $0 }.sorted()
        dispositivos = ["Todos"] + Dispositivo.usados(ctx: repo.contexto)
    }

    private var porDia: [(Date, [Bitacora])] {
        let lista = Array(registros.prefix(limite))
        let grupos = Dictionary(grouping: lista) { Calendar.current.startOfDay(for: $0.fecha ?? .distantPast) }
        return grupos.sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(porDia, id: \.0) { dia, lista in
                    Section(dia.formatted(.dateTime.weekday(.wide).day().month(.wide)).primeraMayuscula) {
                        ForEach(lista) { b in fila(b) }
                    }
                }
                if registros.count > limite {
                    Button("Cargar más") { limite += 200 }
                }
            }
            .searchable(text: $busqueda, isPresented: $buscarAbierto, prompt: "Buscar en el historial o folio")
            .fondoApp()
            .navigationTitle("Bitácora")
            .tituloCompacto()
            .botonAyuda("bitacora")
            .onChange(of: nav.buscarPendiente) { _, pedir in
                // ⌘F abre el buscador si la sección visible es la bitácora.
                guard pedir, nav.seccion == .bitacora else { return }
                buscarAbierto = true
                nav.buscarPendiente = false
            }
            .onChange(of: "\(usuario)|\(accion)|\(dispositivo)|\(busqueda)") { _, _ in
                registros.nsPredicate = filtro
                limite = 200
            }
            .onAppear {
                cargarOpciones()
                if nav.buscarPendiente && nav.seccion == .bitacora {
                    buscarAbierto = true
                    nav.buscarPendiente = false
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker(selection: $usuario) {
                            ForEach(usuarios, id: \.self) { u in
                                Label(u == "Todos" ? "Todos los usuarios" : u,
                                      systemImage: u == "Todos" ? "person.2" : "person").tag(u)
                            }
                        } label: { Label("Usuario", systemImage: "person") }
                        .pickerStyle(.inline)
                        Picker(selection: $accion) {
                            Label("Todas las acciones", systemImage: "list.bullet").tag("Todas")
                            Label("Creó", systemImage: "plus.circle").tag("creó")
                            Label("Editó", systemImage: "pencil").tag("editó")
                            Label("Canceló", systemImage: "xmark.circle").tag("canceló")
                        } label: { Label("Acción", systemImage: "bolt") }
                        .pickerStyle(.inline)
                        Picker(selection: $dispositivo) {
                            ForEach(dispositivos, id: \.self) { d in
                                Label(d == "Todos" ? "Todos los dispositivos" : d,
                                      systemImage: d == "Todos" ? "ipad.and.iphone" : "desktopcomputer").tag(d)
                            }
                        } label: { Label("Dispositivo", systemImage: "ipad.and.iphone") }
                        .pickerStyle(.inline)
                        if filtrando {
                            Divider()
                            Button("Quitar filtros", systemImage: "xmark") {
                                usuario = "Todos"; accion = "Todas"; dispositivo = "Todos"
                            }
                        }
                    } label: {
                        Label("Filtrar", systemImage: filtrando ? "line.3.horizontal.decrease.circle.fill"
                                                                : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .overlay {
                if registros.isEmpty && !filtrando && busqueda.isEmpty {
                    ContentUnavailableView("Sin movimientos", systemImage: "clock.arrow.circlepath",
                                           description: Text("Aquí aparece cada cosa que se registra, edita o cancela."))
                }
            }
        }
    }

    private func fila(_ b: Bitacora) -> some View {
        let (icono, color): (String, Color) = {
            switch b.accion {
            case "editó": return ("pencil.circle.fill", .orange)
            case "canceló": return ("xmark.circle.fill", .red)
            default: return ("plus.circle.fill", .green)
            }
        }()
        let perfil = usuariosPerfil.first { $0.nombre == b.usuario }
        return HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                Avatar(foto: perfil?.foto, nombre: b.usuario ?? "", tam: 32, color: ColorPerfil.de(perfil?.color))
                Image(systemName: icono).foregroundStyle(color).font(.caption)
                    .background(Circle().fill(.background))
                    .offset(x: 3, y: 3)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(b.usuario ?? "—").fontWeight(.semibold)
                    Text("\(b.accion ?? "") \(b.entidad?.lowercased() ?? "")\(b.folio > 0 ? " #\(b.folioTexto)" : "")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text((b.fecha ?? .now).formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(b.detalle ?? "").font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(Dispositivo.visible(b.dispositivo)).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}
