//
//  BitacoraView.swift
//  Historial de todo lo que se hizo: quién, cuándo y qué.
//

import SwiftUI
import CoreData

struct BitacoraView: View {
    @FetchRequest(sortDescriptors: [SortDescriptor(\Bitacora.fecha, order: .reverse)], animation: .default)
    private var registros: FetchedResults<Bitacora>
    @FetchRequest(sortDescriptors: []) private var usuariosPerfil: FetchedResults<Usuario>
    @State private var busqueda = ""
    @State private var buscarAbierto = false
    @State private var nav = Navegacion.shared
    @State private var usuario = "Todos"
    @State private var accion = "Todas"
    @State private var limite = 200
    private var filtrando: Bool { usuario != "Todos" || accion != "Todas" }

    private var usuarios: [String] {
        ["Todos"] + Array(Set(registros.compactMap(\.usuario))).sorted()
    }

    private var filtrados: [Bitacora] {
        registros.filter { b in
            (usuario == "Todos" || b.usuario == usuario)
            && (accion == "Todas" || b.accion == accion)
            && (busqueda.isEmpty
                || (b.detalle ?? "").localizedCaseInsensitiveContains(busqueda)
                || (b.entidad ?? "").localizedCaseInsensitiveContains(busqueda)
                || (b.folio > 0 && Folios.candidatos(busqueda).contains(b.folio)))
        }
    }

    private var porDia: [(Date, [Bitacora])] {
        let lista = Array(filtrados.prefix(limite))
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
                if filtrados.count > limite {
                    Button("Cargar más") { limite += 200 }
                }
            }
            .searchable(text: $busqueda, isPresented: $buscarAbierto, prompt: "Buscar en el historial o folio")
            .fondoApp()
            .navigationTitle("Bitácora")
            .tituloCompacto()
            .onChange(of: nav.buscarPendiente) { _, pedir in
                // ⌘F abre el buscador si la sección visible es la bitácora.
                guard pedir, nav.seccion == .bitacora else { return }
                buscarAbierto = true
                nav.buscarPendiente = false
            }
            .onAppear {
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
                        if filtrando {
                            Divider()
                            Button("Quitar filtros", systemImage: "xmark") { usuario = "Todos"; accion = "Todas" }
                        }
                    } label: {
                        Label("Filtrar", systemImage: filtrando ? "line.3.horizontal.decrease.circle.fill"
                                                                : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .overlay {
                if registros.isEmpty {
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
            }
        }
        .padding(.vertical, 2)
    }
}
