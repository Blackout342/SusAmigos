//
//  AccesoView.swift
//  Pantalla de acceso: elegir perfil y escribir PIN. También el bloqueo automático.
//

import SwiftUI
import CoreData
import Combine

struct AccesoView: View {
    /// Se llama cuando el PIN es correcto.
    let alEntrar: () -> Void

    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @FetchRequest(sortDescriptors: [SortDescriptor(\Usuario.nombre)], predicate: NSPredicate(format: "activo == YES"))
    private var usuarios: FetchedResults<Usuario>
    @AppStorage("usuarioActualID") private var usuarioID = ""
    @State private var elegido: Usuario?
    @State private var crear = false
    @State private var mostrarAyuda = false

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            if let u = elegido {
                TecladoPIN(usuario: u, alAcertar: {
                    Perfiles.usar(u)
                    alEntrar()
                }, alCambiar: usuarios.count > 1 ? { elegido = nil } : nil)
            } else {
                selector
            }
        }
        .onAppear {
            if elegido == nil {
                elegido = usuarios.first { $0.id?.uuidString == usuarioID }
                    ?? (usuarios.count == 1 ? usuarios.first : nil)
            }
        }
        .sheet(isPresented: $crear) {
            PerfilFormView(usuario: nil) { nuevo in
                Perfiles.usar(nuevo)
                alEntrar()
            }
            .environment(\.managedObjectContext, ctx)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 2) {
                Button("Ayuda") { mostrarAyuda = true }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                BotonModoDemostracion(alEntrar: alEntrar)
            }
        }
        .sheet(isPresented: $mostrarAyuda) {
            ManualView()
        }
    }

    private var selector: some View {
        VStack(spacing: 18) {
            Text("¿Quién eres?").font(.largeTitle.bold())
            Text(usuarios.isEmpty ? "Crea tu perfil para empezar." : "Elige tu perfil y escribe tu PIN.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 16)], spacing: 16) {
                ForEach(usuarios) { u in
                    Button { elegido = u } label: {
                        VStack(spacing: 8) {
                            AvatarUsuario(usuario: u, tam: 84)
                            Text(u.nombre ?? "").font(.headline).lineLimit(1)
                            if let p = u.puesto, !p.isEmpty {
                                Text(p).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // Solo se puede crear perfil aquí si todavía no hay ninguno.
                // Después, las personas nuevas se agregan desde Ajustes (ya con sesión).
                if usuarios.isEmpty {
                    Button { crear = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 30, weight: .semibold))
                                .frame(width: 84, height: 84)
                                .background(Circle().strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6])))
                                .foregroundStyle(Color.accentColor)
                            Text("Crear mi perfil").font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 560)
        }
        .padding(36)
    }
}

/// Abre ejemplos en memoria, sin PIN ni código: no hay nada real que proteger.
/// Se confirma antes, para que nadie capture ahí una venta de verdad.
struct BotonModoDemostracion: View {
    var alEntrar: () -> Void = {}
    @State private var confirmar = false
    @State private var fallo = false

    var body: some View {
        Button("Modo demostración") { confirmar = true }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.bottom, 12)
            .efectoPuntero()
            .alert("Modo demostración", isPresented: $confirmar) {
                Button("Ver ejemplos") { Task { await entrar() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Son datos inventados para conocer la app. Nada de lo que captures aquí se guarda, y tu negocio no se toca.")
            }
            .alert("No se pudo abrir la demostración", isPresented: $fallo) {
                Button("Aceptar") {}
            }
    }

    private func entrar() async {
        if await PersistenceController.shared.entrarEnDemostracion() { alEntrar() } else { fallo = true }
    }
}

/// Avatar + 4 puntitos + teclado numérico. En Mac también se puede escribir con el teclado.
struct TecladoPIN: View {
    @ObservedObject var usuario: Usuario
    let alAcertar: () -> Void
    var alCambiar: (() -> Void)?

    @State private var pin = ""
    @State private var error = false
    @State private var espera = 0
    @State private var pinNuevo = false
    @State private var motivoRecuperar: String?
    @State private var pedirCodigo = false
    @State private var codigo = ""
    @FocusState private var enfocado: Bool
    private let reloj = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    @ViewBuilder
    private var contenido: some View {
        if PIN.falta(usuario) { crearPIN } else { teclado }
    }

    /// Perfil sin PIN: nuevo, de una versión vieja o restablecido por otra persona.
    private var crearPIN: some View {
        VStack(spacing: 18) {
            AvatarUsuario(usuario: usuario, tam: 96)
            Text(usuario.nombre ?? "").font(.title.bold())
            Text("Este perfil todavía no tiene PIN. Confirma que este equipo es tuyo y crea el tuyo.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Crear mi PIN") { Task { await recuperar() } }
                .buttonStyle(.borderedProminent).controlSize(.large)
            if let motivoRecuperar {
                Text(motivoRecuperar).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if let alCambiar {
                Button("No soy \(usuario.nombre ?? ""), cambiar de usuario", action: alCambiar)
                    .buttonStyle(.borderless)
            }
        }
        .padding(30)
        .frame(maxWidth: 420)
    }

    private var teclado: some View {
        VStack(spacing: 18) {
            AvatarUsuario(usuario: usuario, tam: 96)
            Text(usuario.nombre ?? "").font(.title.bold())
            Text(espera > 0 ? "Demasiados intentos. Espera \(espera) s." : (error ? "PIN incorrecto" : "Escribe tu PIN"))
                .foregroundStyle(error || espera > 0 ? .red : .secondary)

            HStack(spacing: 16) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < pin.count ? Color.primary : Color.clear)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.4), lineWidth: 1.5))
                        .frame(width: 16, height: 16)
                }
            }
            .modifier(Sacudida(veces: error ? 1 : 0))
            .animation(.default, value: error)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 14), count: 3), spacing: 14) {
                ForEach(1...9, id: \.self) { n in tecla("\(n)") }
                Color.clear.frame(width: 76, height: 76)
                tecla("0")
                Button { if !pin.isEmpty { pin.removeLast() } } label: {
                    Image(systemName: "delete.left").font(.title2)
                        .frame(width: 76, height: 76)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .disabled(espera > 0)

            if puedeBiometria {
                Button { Task { await probarBiometria() } } label: {
                    Label("Entrar con \(Biometria.nombre)", systemImage: Biometria.icono)
                }
                .buttonStyle(.bordered)
                .disabled(espera > 0)
            } else if Biometria.disponible && Biometria.activa(usuario) && !Biometria.yaUsoPIN(usuario) {
                Text("La primera vez se entra con PIN; después podrás usar \(Biometria.nombre).")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }

            Button("Olvidé mi PIN") { Task { await recuperar() } }
                .buttonStyle(.borderless)
            if let motivoRecuperar {
                Text(motivoRecuperar).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if let alCambiar {
                Button("No soy \(usuario.nombre ?? ""), cambiar de usuario", action: alCambiar)
                    .buttonStyle(.borderless)
            }
        }
        .padding(30)
    }

    var body: some View {
        // En un teléfono chico, o con letra grande, se puede deslizar y nada queda encimado.
        ViewThatFits(in: .vertical) {
            contenido
            ScrollView { contenido.frame(maxWidth: .infinity) }
        }
        .focusable()
        .focused($enfocado)
        .focusEffectDisabled()
        .onKeyPress(characters: .decimalDigits) { k in
            escribir(String(k.characters.prefix(1)))
            return .handled
        }
        .onKeyPress(.delete) {
            if !pin.isEmpty { pin.removeLast() }
            return .handled
        }
        .onChange(of: pedirCodigo) { _, abierta in enfocado = !abierta }
        .onAppear { enfocado = true; espera = PIN.bloqueadoPor(usuario) }
        // Si ya entró antes con PIN y tiene Face ID activado, se pide la cara de una vez.
        .task(id: usuario.objectID) {
            if Sesion.shared.bloqueoAMano { Sesion.shared.bloqueoAMano = false; return }
            if Biometria.debeUsar(usuario) { await probarBiometria() }
        }
        .alert("Código de recuperación", isPresented: $pedirCodigo) {
            TextField("Código", text: $codigo)
            Button("Continuar", action: revisarCodigo)
            Button("No tengo el código", action: pedirEspera)
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("\(usuario.nombre ?? "") es admin. Escribe el código que se anotó al proteger los respaldos.")
        }
        .sheet(isPresented: $pinNuevo) {
            PINNuevoView(usuario: usuario) {
                PIN.retirarSolicitud(usuario)
                PIN.limpiarFallos(usuario)
                Biometria.marcarPIN(usuario)
                alAcertar()
            }
        }
        .onReceive(reloj) { _ in if espera > 0 { espera = PIN.bloqueadoPor(usuario) } }
    }

    private var puedeBiometria: Bool { Biometria.debeUsar(usuario) }

    /// Quien conoce el código de este equipo puede poner un PIN nuevo. Queda en la bitácora.
    private func recuperar() async {
        let r = await Biometria.confirmarDueno()
        motivoRecuperar = r.motivo
        guard r.ok else { return }
        // El admin tiene un paso más, solo si ya existe el código de recuperación.
        // Si no tiene PIN es porque otro admin lo restableció o se restauró un respaldo: ya se confirmó antes.
        if usuario.rol == Perfiles.dueno, !PIN.falta(usuario), CofreRespaldo.codigo != nil, !PIN.solicitudLista(usuario) {
            codigo = ""
            pedirCodigo = true
        } else {
            pinNuevo = true
        }
    }

    private func revisarCodigo() {
        if CofreRespaldo.limpiar(codigo) == CofreRespaldo.codigo {
            Task { try? await Task.sleep(for: .milliseconds(500)); pinNuevo = true }
        } else { motivoRecuperar = "Ese no es el código de recuperación." }
        codigo = ""
    }

    private func pedirEspera() {
        PIN.solicitar(usuario)
        let cuando = (PIN.solicitud(usuario) ?? .now).addingTimeInterval(PIN.esperaDueno)
        motivoRecuperar = "Podrás poner un PIN nuevo a partir del \(cuando.corta), en este equipo. Si otro admin puede entrar, él lo restablece ahora mismo."
    }

    /// Entró con su PIN o su cara: si alguien pidió cambiarlo, se le avisa y se cancela.
    private func entrar() {
        if PIN.solicitud(usuario) != nil {
            PIN.retirarSolicitud(usuario)
            AvisoError.shared.texto = "Alguien pidió recuperar tu PIN en este equipo. La solicitud quedó cancelada. Si no fuiste tú, cambia el código del equipo."
        }
        alAcertar()
    }

    private func probarBiometria() async {
        if await Biometria.autenticar(usuario) {
            PIN.limpiarFallos(usuario)
            entrar()
        }
    }

    private func tecla(_ d: String) -> some View {
        Button { escribir(d) } label: {
            Text(d).font(.system(size: 30, weight: .medium))
                .frame(width: 76, height: 76)
                .background(Circle().fill(Color.secondary.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func escribir(_ d: String) {
        guard !PIN.falta(usuario), espera == 0, pin.count < 4 else { return }
        error = false
        pin += d
        guard pin.count == 4 else { return }
        if PIN.verificar(pin, de: usuario) {
            PIN.limpiarFallos(usuario)
            Biometria.marcarPIN(usuario)
            entrar()
        } else {
            PIN.registrarFallo(usuario)
            espera = PIN.bloqueadoPor(usuario)
            error = true
            pin = ""
        }
    }
}

/// Pequeña sacudida cuando el PIN es incorrecto.
struct Sacudida: GeometryEffect {
    var veces: CGFloat
    var animatableData: CGFloat {
        get { veces }
        set { veces = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(veces * .pi * 4), y: 0))
    }
}

/// PIN nuevo después de confirmar el código del equipo.
struct PINNuevoView: View {
    @ObservedObject var usuario: Usuario
    let alGuardar: () -> Void
    @Environment(\.repositorio) private var repo
    @Environment(\.dismiss) private var dismiss
    @State private var nuevo = ""
    @State private var confirmar = ""
    @State private var error: String?

    private var listo: Bool { PIN.valido(nuevo) && nuevo == confirmar }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("PIN nuevo (4 números)", text: $nuevo)
                    SecureField("Confirmar PIN nuevo", text: $confirmar)
                } footer: {
                    if !confirmar.isEmpty && nuevo != confirmar {
                        Text("Los PIN no coinciden").foregroundStyle(.red)
                    } else {
                        Text("Será el PIN de \(usuario.nombre ?? "este perfil") en todos los equipos.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("PIN nuevo")
            .tecladoConListo()
            .alertaGuardado($error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: guardar).disabled(!listo) }
            }
        }
        .tamanoMac(380, 260)
    }

    private func guardar() {
        PIN.asignar(nuevo, a: usuario)
        Registro.anotar(repo.contexto, accion: "editó", entidad: "Usuario", referencia: usuario.id,
                        detalle: "PIN nuevo de \(usuario.nombre ?? "") con el código del equipo", autor: usuario.nombre)
        if let motivo = repo.errorAlGuardar() { error = motivo; return }
        dismiss()
        alGuardar()
    }
}

/// Cambiar el PIN propio (pide el actual).
struct CambiarPINView: View {
    @ObservedObject var usuario: Usuario
    @Environment(\.repositorio) private var repo
    private var ctx: NSManagedObjectContext { repo.contexto }
    @Environment(\.dismiss) private var dismiss
    @State private var actual = ""
    @State private var nuevo = ""
    @State private var confirmar = ""
    @State private var mensaje: String?

    private var listo: Bool { PIN.valido(nuevo) && nuevo == confirmar && actual.count == 4 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("PIN actual", text: $actual)
                    SecureField("PIN nuevo (4 números)", text: $nuevo)
                    SecureField("Confirmar PIN nuevo", text: $confirmar)
                } footer: {
                    if let mensaje { Text(mensaje).foregroundStyle(.red) }
                    else if !confirmar.isEmpty && nuevo != confirmar { Text("Los PIN no coinciden").foregroundStyle(.red) }
                    else { Text("Usa 4 números que no sean fáciles de adivinar (no 1234 ni tu año de nacimiento).") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Cambiar PIN")
            .tecladoConListo()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: guardar).disabled(!listo) }
            }
        }
        .tamanoMac(380, 300)
    }

    private func guardar() {
        guard PIN.verificar(actual, de: usuario) else { mensaje = "El PIN actual no es correcto"; return }
        guard PIN.valido(nuevo) else { mensaje = "El PIN debe ser de 4 números"; return }
        PIN.asignar(nuevo, a: usuario)
        Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: usuario.id,
                        detalle: "\(usuario.nombre ?? "") cambió su PIN")
        if let motivo = repo.errorAlGuardar() { mensaje = "No se guardó: \(motivo)"; return }
        dismiss()
    }
}
