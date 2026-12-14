//
//  VentaFormView.swift
//  Captura rápida de una venta: botones para agregar renglones,
//  cuartos con un toque y kilos/precio en una sola línea.
//

import SwiftUI
import CoreData

struct VentaFormView: View {
    let venta: Venta?
    var clienteInicial: Contacto? = nil
    /// Renglones ya llenados (por ejemplo, los que preparó el asistente).
    var renglonesIniciales: [RenglonBorrador] = []
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var cliente: Contacto?
    @State private var fecha = Date()
    @State private var renglones: [RenglonBorrador] = []
    @State private var notas = ""
    @State private var elegirCliente = false
    @State private var pago: Decimal = 0
    @State private var otraDespues = false
    @State private var aviso: String?
    // IMPRESION_INICIO
    @AppStorage("imprimirTicketAlGuardar") private var imprimirAlGuardar = false
    // IMPRESION_FIN
    @FocusState private var foco: UUID?

    private var total: Decimal { renglones.reduce(0) { $0 + $1.importe } }
    private var totalKilos: Decimal { renglones.reduce(0) { $0 + $1.kilos } }
    private var totalCuartos: Int { renglones.filter { $0.producto.usaCuartos }.reduce(0) { $0 + $1.cuartos } }
    private var valida: Bool {
        cliente != nil && !renglones.isEmpty && renglones.allSatisfy {
            $0.kilos > 0 && $0.precioKilo > 0
                && ($0.producto != .otro || !$0.nombreOtro.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                    VStack(spacing: 10) {
                        if let aviso {
                            Label(aviso, systemImage: "checkmark.circle.fill")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.12)))
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        encabezado
                        if let aviso = avisoCredito {
                            Label(aviso, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption).foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        botonesAgregar
                        ForEach($renglones) { $r in
                            RenglonCard(renglon: $r, numero: (renglones.firstIndex(of: r) ?? 0) + 1,
                                        foco: $foco) {
                                renglones.removeAll { $0.id == r.id }
                            }
                        }
                        if renglones.isEmpty {
                            Text("Agrega un renglón con los botones de arriba")
                                .font(.callout).foregroundStyle(.secondary).padding(.vertical, 20)
                        }
                        TextField("Notas (opcional)", text: $notas, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(12)
            }
            // La barra queda encima del teclado: el scroll se encoge y los campos no quedan tapados.
            .safeAreaInset(edge: .bottom, spacing: 0) { barraTotal }
            .navigationTitle(venta == nil ? "Nueva venta" : "Editar folio \(venta?.folioTexto ?? "")")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
            .sheet(isPresented: $elegirCliente) { SelectorContacto(tipo: .cliente, seleccion: $cliente) }
            .onAppear(perform: cargar)
            .onChange(of: cliente) { _, nuevo in
                // Precio sugerido: el último que se le dio a este cliente.
                guard let c = nuevo, Preferencia.bool(Pref.sugerirPrecio) else { return }
                for i in renglones.indices where renglones[i].precioKilo == 0 {
                    if let p = c.ultimoPrecio(renglones[i].producto) { renglones[i].precioKilo = p }
                }
            }
        }
        .formularioCentrado()
        .tamanoMac(560, 540)
    }

    // MARK: - Partes

    private var avisoCredito: String? {
        guard let c = cliente, c.limiteCredito.valor > 0 else { return nil }
        let quedaria = c.saldo + total - pago - (venta?.total.valor ?? 0)
        guard quedaria > c.limiteCredito.valor else { return nil }
        return "Con esta nota quedaría en \(quedaria.dinero); su límite es \(c.limiteCredito.valor.dinero)"
    }

    private var encabezado: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                botonCliente.frame(minWidth: 300)
                BotonFecha(fecha: $fecha, conHora: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                botonCliente
                BotonFecha(fecha: $fecha, conHora: true)
            }
        }
    }

    private var botonCliente: some View {
        Button { elegirCliente = true } label: {
            HStack(spacing: 10) {
                if let c = cliente {
                    Avatar(foto: c.foto, nombre: c.nombre ?? "", tam: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.nombre ?? "").font(.headline)
                        Text("Debe \(c.saldo.dinero)").font(.caption)
                            .foregroundStyle(c.saldo > 0 ? .red : .secondary)
                    }
                } else {
                    Image(systemName: "person.crop.circle.badge.plus").font(.title2)
                    Text("Elegir cliente").font(.headline)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Botón grande: agrega un cuarto de res. El de al lado: res suelta o puerco por kilo.
    private var botonesAgregar: some View {
        HStack(spacing: 8) {
            Button { agregar(.cuartoRes) } label: {
                Label("Agregar cuarto de res", systemImage: "plus.circle.fill")
                    .font(.callout.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Menu {
                Button { agregar(.kilosRes) } label: { Label("Res suelta (kg)", systemImage: "scalemass") }
                Button { agregar(.puerco) } label: { Label("Puerco (kg)", systemImage: "scalemass.fill") }
                Button { agregar(.otro) } label: { Label("Otro: cabrito, borrego… (kg)", systemImage: "square.and.pencil") }
            } label: {
                Label("Por kilo", systemImage: "scalemass")
                    .font(.callout.weight(.semibold))
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .fixedSize()
        }
    }

    private var resumenTotal: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Total").font(.caption).foregroundStyle(.secondary)
                Text(total.dinero).font(.title.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("\(cuartosTexto(totalCuartos)) · \(Canales.texto(totalCuartos))").font(.caption)
                Text("\(totalKilos.formatted(.number.precision(.fractionLength(0...2)))) kg").font(.caption)
            }
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var campoPago: some View {
        if venta == nil {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("Pagó").font(.caption).foregroundStyle(.secondary)
                    Button("Todo") { pago = total }
                        .font(.caption).buttonStyle(.borderless)
                        .disabled(total <= 0)
                }
                HStack(spacing: 2) {
                    Text("$").foregroundStyle(.secondary)
                    CampoDecimal(valor: $pago)
                        .textFieldStyle(.plain)
                        .font(.body.monospacedDigit())
                        .frame(width: 90)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1)))
            }
        }
    }

    // IMPRESION_INICIO
    private var botonImprimir: some View {
        Toggle(isOn: $imprimirAlGuardar) {
            Image(systemName: imprimirAlGuardar ? "printer.fill" : "printer")
        }
        .toggleStyle(.button)
        .help("Imprimir ticket al guardar")
    }
    // IMPRESION_FIN

    /// Botones de guardar. `ancho`: en el teléfono ocupan todo el ancho, con el mismo tamaño.
    private func botonesGuardar(ancho: Bool) -> some View {
        HStack(spacing: 10) {
            if venta == nil && !ancho {   // solo en Mac/iPad
                // Para capturar muchas notas seguidas: guarda y deja el formulario listo para la siguiente.
                Button { otraDespues = true; guardar() } label: {
                    Text("Guardar y otra")
                        .lineLimit(1).fixedSize()
                        .frame(maxWidth: ancho ? .infinity : nil)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(!valida)
                .keyboardShortcut(.return, modifiers: [.command, .shift])
            }
            Button { otraDespues = false; guardar() } label: {
                Text("Guardar").font(.headline)
                    .lineLimit(1).fixedSize()
                    .frame(maxWidth: ancho ? .infinity : nil)
                    .padding(.horizontal, ancho ? 0 : 18).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!valida)
            .keyboardShortcut(.return, modifiers: .command)
        }
    }

    private var barraTotal: some View {
        ViewThatFits(in: .horizontal) {
            // Mac / iPad: todo en una línea.
            HStack(alignment: .center, spacing: 16) {
                resumenTotal
                Spacer()
                campoPago
                // IMPRESION_INICIO
                botonImprimir
                // IMPRESION_FIN
                botonesGuardar(ancho: false)
            }
            // Teléfono: total, luego pago + impresora, y abajo los botones a todo lo ancho.
            VStack(spacing: 10) {
                HStack { resumenTotal; Spacer(minLength: 0) }
                HStack(alignment: .bottom) {
                    campoPago
                    Spacer()
                    // IMPRESION_INICIO
                    botonImprimir
                    // IMPRESION_FIN
                }
                botonesGuardar(ancho: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Acciones

    private func agregar(_ p: Producto) {
        var r = RenglonBorrador(producto: p)
        // Reusar el último precio del mismo producto para capturar más rápido.
        if let previo = renglones.last(where: { $0.producto == p }) {
            r.precioKilo = previo.precioKilo
        } else if Preferencia.bool(Pref.sugerirPrecio), let c = cliente, let ultimo = c.ultimoPrecio(p) {
            r.precioKilo = ultimo
        }
        renglones.append(r)
        foco = r.id
    }

    private func cargar() {
        guard let v = venta else {
            if cliente == nil { cliente = clienteInicial }
            if renglones.isEmpty {
                if renglonesIniciales.isEmpty { agregar(.cuartoRes) } else { renglones = renglonesIniciales }
            }
            // Lo primero en una nota nueva es el cliente: se abre el buscador solo (se puede apagar en Ajustes).
            if cliente == nil && Preferencia.bool(Pref.abrirCliente) { elegirCliente = true }
            return
        }
        cliente = v.cliente
        fecha = v.fecha ?? .now
        notas = v.notas ?? ""
        renglones = ((v.lineas as? Set<Linea>) ?? []).sorted { $0.orden < $1.orden }.map(\.borrador)
    }

    private func guardar() {
        guard valida else { return }
        let v: Venta
        var antes = ""
        if let existente = venta {
            v = existente
            let viejos = ((existente.lineas as? Set<Linea>) ?? []).sorted { $0.orden < $1.orden }.map(\.borrador)
            antes = "\(existente.total.valor.dinero) [\(resumenRenglones(viejos))]"
            for l in (existente.lineas as? Set<Linea>) ?? [] { repo.eliminar(l) }
            v.estado = Estado.editada
            v.modificadoPor = UsuarioActual.nombre
            v.modificadoEn = .now
        } else {
            v = repo.nuevaVenta()
            v.id = UUID()
            v.folio = Folios.siguiente("Venta", ctx: ctx)
            v.estado = Estado.activa
            v.creadoPor = UsuarioActual.nombre
            v.creadoEn = .now
        }
        v.cliente = cliente
        v.fecha = fecha
        v.notas = notas
        v.total = NSDecimalNumber(decimal: total)

        for (i, r) in renglones.enumerated() {
            let l = repo.nuevaLinea()
            l.id = UUID()
            l.orden = Int16(i)
            l.producto = r.productoGuardado
            l.cuartos = r.producto.usaCuartos ? Int16(r.cuartos) : 0
            l.kilos = NSDecimalNumber(decimal: r.kilos)
            l.precioKilo = NSDecimalNumber(decimal: r.precioKilo)
            l.importe = NSDecimalNumber(decimal: r.importe)
            l.venta = v
        }

        let despues = "\(total.dinero) [\(resumenRenglones(renglones))]"
        if venta == nil {
            Registro.anotar(ctx, accion: "creó", entidad: "Venta", referencia: v.id, folio: v.folio,
                            detalle: "Venta a \(cliente?.nombre ?? ""): \(despues)")
            if pago > 0, let c = cliente {
                let a = repo.nuevoAbono()
                a.id = UUID()
                a.contacto = c
                a.monto = NSDecimalNumber(decimal: pago)
                a.direccion = "cobro"
                a.formaPago = FormaPago.efectivo.rawValue
                a.fecha = fecha
                a.notas = "Pago en nota folio \(v.folioTexto)"
                a.estado = Estado.activa
                a.creadoPor = UsuarioActual.nombre
                a.creadoEn = .now
                Registro.anotar(ctx, accion: "creó", entidad: "Abono", referencia: a.id, folio: v.folio,
                                detalle: "Pago al momento de \(c.nombre ?? ""): \(pago.dinero)")
            }
        } else {
            Registro.anotar(ctx, accion: "editó", entidad: "Venta", referencia: v.id, folio: v.folio,
                            detalle: "Antes: \(antes) → Después: \(despues)")
        }
        try? repo.guardar()
        // IMPRESION_INICIO
        if imprimirAlGuardar {
            let data = GeneradorPDF.generar(Reportes.ticket(v), formato: .ticket,
                                            negocio: PersistenceController.shared.nombreVisible)
            Impresora.imprimir(data, nombre: "Venta \(v.folioTexto)", formato: .ticket)
        }
        // IMPRESION_FIN
        if otraDespues && venta == nil {
            aviso = "Folio \(v.folioTexto) guardado · \(total.dinero)"
            cliente = nil
            renglones = []
            notas = ""
            pago = 0
            agregar(.cuartoRes)
            elegirCliente = Preferencia.bool(Pref.abrirCliente)
        } else {
            dismiss()
        }
    }
}

// MARK: - Componentes

struct BotonAgregar: View {
    let titulo: String
    let icono: String
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            Label(titulo, systemImage: icono)
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
    }
}

/// Un renglón compacto: producto, cuartos con un toque, kilos, precio e importe.
struct RenglonCard: View {
    @Binding var renglon: RenglonBorrador
    let numero: Int
    var foco: FocusState<UUID?>.Binding
    let quitar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    encabezadoRenglon
                    if renglon.producto.usaCuartos { SelectorCuartos(cuartos: $renglon.cuartos) }
                    botonQuitar
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { encabezadoRenglon; botonQuitar }
                    if renglon.producto.usaCuartos { SelectorCuartos(cuartos: $renglon.cuartos) }
                }
            }
            if renglon.producto == .otro {
                TextField("¿Qué es? (cabrito, borrego, barbacoa…)", text: $renglon.nombreOtro)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
            }
            HStack(spacing: 8) {
                CampoNumero(titulo: "Kilos", sufijo: "kg", valor: $renglon.kilos)
                    .focused(foco, equals: renglon.id)
                Text("×").foregroundStyle(.secondary).padding(.top, 14)
                CampoNumero(titulo: "Precio/kg", sufijo: "$", valor: $renglon.precioKilo)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Importe").font(.caption2).foregroundStyle(.secondary)
                    Text(renglon.importe.dinero).font(.body.bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(minWidth: 84, alignment: .trailing)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.background))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.35)))
    }

    private var color: Color { renglon.producto.color }

    private var encabezadoRenglon: some View {
        HStack(spacing: 8) {
            Text("\(numero)").font(.caption.bold()).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Circle().fill(color))
            Menu {
                Picker("Producto", selection: $renglon.producto) {
                    ForEach(Producto.allCases) { Text($0.titulo).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 3) {
                    Text(renglon.producto == .otro ? renglon.nombreMostrado : renglon.producto.titulo)
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer(minLength: 4)
        }
    }

    private var botonQuitar: some View {
        Button(role: .destructive, action: quitar) {
            Image(systemName: "trash").foregroundStyle(.red)
        }
        .buttonStyle(.borderless)
    }
}

/// Contador de cuartos: − [ 6 ] +  (se puede escribir el número directo). Muestra los canales.
struct SelectorCuartos: View {
    @Binding var cuartos: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(Canales.texto(cuartos)).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                Button { if cuartos > 1 { cuartos -= 1 } } label: {
                    Image(systemName: "minus").frame(width: 28, height: 28)
                }
                .disabled(cuartos <= 1)
                CampoEntero(placeholder: "1", valor: $cuartos)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .font(.body.bold().monospacedDigit())
                    .frame(width: 36)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Button { cuartos += 1 } label: {
                    Image(systemName: "plus").frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.borderless)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.12)))
            Text(cuartos == 1 ? "cuarto" : "cuartos").font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: cuartos) { _, n in if n < 1 { cuartos = 1 } }
    }
}

/// Campo numérico compacto con título pequeño arriba.
struct CampoNumero: View {
    let titulo: String
    let sufijo: String
    @Binding var valor: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                if sufijo == "$" { Text("$").foregroundStyle(.secondary) }
                CampoDecimal(valor: $valor)
                    .textFieldStyle(.plain)
                    .font(.body.monospacedDigit())
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                if sufijo != "$" { Text(sufijo).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.1)))
        }
        .frame(maxWidth: .infinity)
    }
}
