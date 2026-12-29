//
//  CompraFormView.swift
//  Captura de una compra a proveedor, con la misma mecánica que la venta.
//

import SwiftUI
import CoreData

struct CompraFormView: View {
    let compra: Compra?
    var proveedorInicial: Contacto? = nil
    /// Renglones ya llenados (por ejemplo, los que preparó el asistente).
    var renglonesIniciales: [RenglonBorrador] = []
    /// Se llama solo si el guardado sí se escribió. Desde otras pantallas queda en nil.
    var alGuardar: ((NSManagedObject) -> Void)? = nil
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss

    @State private var cliente: Contacto?
    @State private var fecha = Date()
    @State private var renglones: [RenglonBorrador] = []
    @State private var notas = ""
    @State private var forma: FormaPago = .efectivo
    @State private var confirmarSobra = false
    @State private var errorGuardar: String?
    @State private var guardada = false
    @State private var versionLeida: Int64?
    @State private var elegirCliente = false
    @State private var pago: Decimal = 0
    @State private var otraDespues = false
    @State private var aviso: String?
    @FocusState private var foco: UUID?

    private var total: Decimal { renglones.reduce(0) { $0 + $1.importe } }
    private var totalKilos: Decimal { renglones.reduce(0) { $0 + $1.kilos } }
    private var totalCuartos: Int { renglones.filter { $0.producto.usaCuartos }.reduce(0) { $0 + $1.cuartos } }
    private var valida: Bool {
        cliente != nil && pago >= 0 && !renglones.isEmpty && renglones.allSatisfy {
            $0.kilos > 0 && $0.precioKilo > 0
                && ($0.producto != .otro || !$0.nombreOtro.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var pagoAnterior: Decimal {
        guard let c = compra else { return 0 }
        return PagosNota.suma(PagosNota.activos(c))
    }

    /// Lo que le quedaríamos a deber al proveedor después de guardar.
    private var quedaria: Decimal {
        guard let c = cliente else { return 0 }
        let propia = compra?.proveedor == c
        return c.saldoEn(.proveedor) + total - pago - (propia ? (compra?.total.valor ?? 0) - pagoAnterior : 0)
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
                        SelectorFormaPago(forma: $forma)
                        TextField("Comentarios", text: $notas, axis: .vertical)
                            .lineLimit(1...4)
                            .textFieldStyle(.roundedBorder)
                        ResumenPagoNota(total: total, pago: pago, saldoDespues: quedaria,
                                        saldoTitulo: "Le quedamos a deber en total",
                                        hayContacto: cliente != nil)
                    }
                    .padding(12)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { barraTotal }
            .navigationTitle(compra == nil ? "Nueva compra" : "Editar folio \(compra?.folioTexto ?? "")")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
            .sheet(isPresented: $elegirCliente) { SelectorContacto(tipo: .proveedor, seleccion: $cliente) }
            .onAppear(perform: cargar)
            .alertaGuardado($errorGuardar)
            .confirmationDialog("Pago mayor al total", isPresented: $confirmarSobra) {
                Button("Guardar") { commit() }
                Button("Volver", role: .cancel) {}
            } message: {
                Text("Pagamos más que el total: la diferencia (\((pago - total).dinero)) queda a nuestro favor")
            }
            .onChange(of: cliente) { _, nuevo in
                // Precio sugerido: el último que se le dio a este cliente.
                guard let c = nuevo, Preferencia.bool(Pref.sugerirPrecio) else { return }
                for i in renglones.indices where renglones[i].precioKilo == 0 {
                    if let p = c.ultimoPrecio(renglones[i].producto) { renglones[i].precioKilo = p }
                }
            }
        }
        .formularioCentrado()
        .tamanoMac(600, 720)
    }

    // MARK: - Partes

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
                        Text(c.saldoEn(.proveedor) < 0 ? "Nos debe \((-c.saldoEn(.proveedor)).dinero)" : "Le debemos \(c.saldoEn(.proveedor).dinero)")
                            .font(.caption)
                            .foregroundStyle(c.saldoEn(.proveedor) > 0 ? .red : .secondary)
                    }
                } else {
                    Image(systemName: "person.crop.circle.badge.plus").font(.title2)
                    Text("Elegir proveedor").font(.headline)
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

    private var campoPago: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text("Pagamos").font(.caption).foregroundStyle(.secondary)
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

    /// Botones de guardar. `ancho`: en el teléfono ocupan todo el ancho, con el mismo tamaño.
    private func botonesGuardar(ancho: Bool) -> some View {
        HStack(spacing: 10) {
            if compra == nil && !ancho && alGuardar == nil {   // solo en Mac/iPad; desde Preguntar es una sola nota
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
                botonesGuardar(ancho: false)
            }
            // Teléfono: total, luego pago + impresora, y abajo los botones a todo lo ancho.
            VStack(spacing: 10) {
                HStack { resumenTotal; Spacer(minLength: 0) }
                HStack(alignment: .bottom) {
                    campoPago
                    Spacer()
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
        guard let v = compra else {
            if cliente == nil { cliente = proveedorInicial }
            if renglones.isEmpty {
                if renglonesIniciales.isEmpty { agregar(.cuartoRes) } else { renglones = renglonesIniciales }
            }
            // Lo primero en una nota nueva es el cliente: se abre el buscador solo (se puede apagar en Ajustes).
            if cliente == nil && Preferencia.bool(Pref.abrirCliente) { elegirCliente = true }
            return
        }
        cliente = v.proveedor
        versionLeida = v.versionRegistro
        fecha = v.fecha ?? .now
        notas = v.notas ?? ""
        let ligados = PagosNota.activos(v)
        pago = PagosNota.suma(ligados)
        forma = PagosNota.forma(ligados, respaldo: v.formaPago)
        renglones = v.lineasArray.sorted { $0.orden < $1.orden }.map(\.borrador)
    }

    private func guardar() {
        guard valida else { return }
        if pago > total { confirmarSobra = true; return }
        commit()
    }

    private func commit() {
        guard !guardada, let c = cliente else { return }
        let datos = DatosNota(contacto: c, fecha: fecha, renglones: renglones, notas: notas, pago: pago, forma: forma, versionLeida: versionLeida)
        let v: Compra
        do {
            v = try OperacionesNota.guardar(compra: compra, datos, repo: repo)
        } catch {
            errorGuardar = error.localizedDescription
            return
        }
        alGuardar?(v)
        AvisoBreve.shared.mostrar("✓ Compra guardada")
        if otraDespues && compra == nil && alGuardar == nil {
            aviso = "Folio \(v.folioTexto) guardado · \(v.total.valor.dinero)"
            cliente = nil
            renglones = []
            notas = ""
            pago = 0
            forma = .efectivo
            fecha = .now
            agregar(.cuartoRes)
            elegirCliente = Preferencia.bool(Pref.abrirCliente)
        } else {
            guardada = true
            dismiss()
        }
    }
}
