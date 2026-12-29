//
//  DeudasView.swift
//  Deuda global: lo que NOS DEBEN todos los clientes y lo que LES DEBEMOS a todos los proveedores,
//  ordenado de mayor a menor. Es el acumulado de todos los tiempos (notas − abonos).
//

import SwiftUI
import CoreData

struct DeudasView: View {
    @FetchRequest(sortDescriptors: [SortDescriptor(\Contacto.nombre)], predicate: NSPredicate(format: "activo == YES"))
    private var contactos: FetchedResults<Contacto>
    @State private var lado: TipoContacto = .cliente
    @State private var imprimir = false
    @State private var formato: FormatoPDF = .carta
    @State private var mostrarAlCorriente = false

    private struct Fila: Identifiable {
        let contacto: Contacto
        let saldo: Decimal
        var id: NSManagedObjectID { contacto.objectID }
    }

    /// Se calcula una vez por cambio en contactos (los saldos recorren notas y abonos).
    private var filas: (clientes: [Fila], proveedores: [Fila]) {
        var cl: [Fila] = [], pr: [Fila] = []
        for c in contactos {
            if c.esAmbos {
                // Cliente y proveedor: va del lado de su neto (nunca en los dos).
                if c.saldo >= 0 { cl.append(Fila(contacto: c, saldo: c.saldo)) }
                else { pr.append(Fila(contacto: c, saldo: -c.saldo)) }
            } else if c.tipoContacto == .cliente {
                cl.append(Fila(contacto: c, saldo: c.saldo))
            } else {
                pr.append(Fila(contacto: c, saldo: c.saldo))
            }
        }
        return (cl.sorted { $0.saldo > $1.saldo }, pr.sorted { $0.saldo > $1.saldo })
    }

    var body: some View {
        let f = filas
        let nosDeben = f.clientes.reduce(Decimal(0)) { $0 + max($1.saldo, 0) }
        let debemos = f.proveedores.reduce(Decimal(0)) { $0 + max($1.saldo, 0) }
        let lista = lado == .cliente ? f.clientes : f.proveedores
        let conDeuda = lista.filter { $0.saldo > 0 }
        let totalLado = lado == .cliente ? nosDeben : debemos

        return NavigationStack {
            List {
                resumen(nosDeben: nosDeben, debemos: debemos,
                        deudores: f.clientes.filter { $0.saldo > 0 }.count,
                        acreedores: f.proveedores.filter { $0.saldo > 0 }.count)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                Picker("", selection: $lado) {
                    Text("Nos deben").tag(TipoContacto.cliente)
                    Text("Les debemos").tag(TipoContacto.proveedor)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if conDeuda.isEmpty {
                    FilaVacia(titulo: lado == .cliente ? "Nadie nos debe" : "No le debemos a nadie",
                              icono: "checkmark.seal")
                }
                ForEach(Array(conDeuda.enumerated()), id: \.element.id) { i, fila in
                    NavigationLink(value: fila.contacto) {
                        FilaDeuda(lugar: i + 1, contacto: fila.contacto, saldo: fila.saldo,
                                  total: totalLado, color: lado == .cliente ? .red : .orange)
                    }
                    .filaTarjeta()
                }

                let otros = lista.filter { $0.saldo <= 0 }
                if !otros.isEmpty {
                    Button {
                        withAnimation { mostrarAlCorriente.toggle() }
                    } label: {
                        Label(mostrarAlCorriente ? "Ocultar los que están al corriente" : "Ver \(otros.count) al corriente",
                              systemImage: mostrarAlCorriente ? "chevron.up" : "chevron.down")
                            .font(.subheadline)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    if mostrarAlCorriente {
                        ForEach(otros) { fila in
                            NavigationLink(value: fila.contacto) {
                                HStack {
                                    Avatar(foto: fila.contacto.foto, nombre: fila.contacto.nombre ?? "", tam: 32)
                                    Text(fila.contacto.nombre ?? "")
                                    Spacer()
                                    Text(fila.saldo < 0 ? "A favor \((-fila.saldo).dinero)" : "Al corriente")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .filaTarjeta()
                        }
                    }
                }
            }
            .listStyle(.plain)
            .fondoApp()
            .navigationTitle("Deudas")
            .tituloCompacto()
            .botonAyuda("deudas")
            .navigationDestination(for: Contacto.self) { ContactoDetalleView(contacto: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { imprimir = true } label: { Label("Imprimir", systemImage: "printer") }
                        .efectoPuntero()
                }
            }
            .sheet(isPresented: $imprimir) {
                HojaImpresion(titulo: lado == .cliente ? "Lo que nos deben" : "Lo que debemos",
                              reporte: Reportes.saldos(lado, ctx: PersistenceController.shared.contextoActivo),
                              formato: $formato)
            }
        }
    }

    private func resumen(nosDeben: Decimal, debemos: Decimal, deudores: Int, acreedores: Int) -> some View {
        let balance = nosDeben - debemos
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Nos deben", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.red)
                    Text(nosDeben.dinero).font(.system(.title2, design: .rounded).bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(deudores) clientes").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Divider().frame(height: 56).padding(.horizontal, 10)
                VStack(alignment: .leading, spacing: 2) {
                    Label("Les debemos", systemImage: "arrow.up.circle.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.orange)
                    Text(debemos.dinero).font(.system(.title2, design: .rounded).bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(acreedores) proveedores").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Text("Balance").font(.subheadline.weight(.medium))
                Spacer()
                Text(balance.dinero).font(.headline).monospacedDigit()
                    .foregroundStyle(balance >= 0 ? .green : .red)
            }
            Text(balance >= 0 ? "Nos deben más de lo que debemos." : "Debemos más de lo que nos deben.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.tarjeta))
    }
}

private struct FilaDeuda: View {
    let lugar: Int
    @ObservedObject var contacto: Contacto
    let saldo: Decimal
    let total: Decimal
    let color: Color

    private var fraccion: Double { total > 0 ? min(1, (saldo / total).double) : 0 }

    var body: some View {
        HStack(spacing: 12) {
            Text("\(lugar)").font(.caption.bold().monospacedDigit()).foregroundStyle(.secondary).frame(width: 18)
            Avatar(foto: contacto.foto, nombre: contacto.nombre ?? "", tam: 40)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(contacto.nombre ?? "").font(.body.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(saldo.dinero).font(.body.bold()).monospacedDigit().foregroundStyle(color)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.12))
                        Capsule().fill(color.opacity(0.75)).frame(width: max(4, g.size.width * fraccion))
                    }
                }
                .frame(height: 5)
                HStack {
                    Text("\(Int((fraccion * 100).rounded()))% del total")
                    Spacer()
                    if let u = contacto.ultimoAbono {
                        Text("Último abono \(u.formatted(.dateTime.day().month(.abbreviated)))")
                    } else {
                        Text(contacto.tipoContacto == .cliente ? "Nunca ha abonado" : "Sin pagos")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
