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
        .overlay(alignment: .bottom) {
            BotonModoDemostracion(alEntrar: alEntrar)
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

/// El revisor entra con el código fijo, sin PIN. Los ejemplos quedan en memoria.
struct BotonModoDemostracion: View {
    var alEntrar: () -> Void = {}
    @State private var pedirDemo = false
    @State private var codigoDemo = ""
    @State private var errorDemo: String?

    var body: some View {
        Button("Modo demostración") { pedirDemo = true }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.bottom, 12)
            .efectoPuntero()
            .alert("Modo demostración", isPresented: $pedirDemo) {
                TextField("Código", text: $codigoDemo)
                Button("Entrar") { Task { await entrarDemo() } }
                Button("Cancelar", role: .cancel) { codigoDemo = "" }
            } message: {
                Text(errorDemo ?? "Escribe el código. Los ejemplos se quedan en memoria y no tocan tus datos ni iCloud.")
            }
            .alert("Código incorrecto", isPresented: Binding(
                get: { errorDemo != nil },
                set: { if !$0 { errorDemo = nil } }
            )) {
                Button("Aceptar") { errorDemo = nil }
            } message: {
                Text(errorDemo ?? "")
            }
    }

    /// Abre el contenedor en memoria si el código coincide.
    private func entrarDemo() async {
        let escrito = codigoDemo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard escrito.caseInsensitiveCompare(AccesoDemo.codigo) == .orderedSame else {
            errorDemo = "Ese código no abre la demostración."
            codigoDemo = ""
            return
        }
        if await PersistenceController.shared.entrarEnDemostracion() {
            alEntrar()
        } else {
            errorDemo = "No se pudo abrir la demostración."
        }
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
    @FocusState private var enfocado: Bool
    private let reloj = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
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

            if let alCambiar {
                Button("No soy \(usuario.nombre ?? ""), cambiar de usuario", action: alCambiar)
                    .buttonStyle(.borderless)
            }
        }
        .padding(30)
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
        .onAppear { enfocado = true; espera = PIN.bloqueadoPor(usuario) }
        // Si ya entró antes con PIN y tiene Face ID activado, se pide la cara de una vez.
        .task(id: usuario.objectID) {
            if Biometria.debeUsar(usuario) { await probarBiometria() }
        }
        .onReceive(reloj) { _ in if espera > 0 { espera = PIN.bloqueadoPor(usuario) } }
    }

    private var puedeBiometria: Bool { Biometria.debeUsar(usuario) }

    private func probarBiometria() async {
        if await Biometria.autenticar(usuario) {
            PIN.limpiarFallos(usuario)
            alAcertar()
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
        guard espera == 0, pin.count < 4 else { return }
        error = false
        pin += d
        guard pin.count == 4 else { return }
        if PIN.verificar(pin, de: usuario) {
            PIN.limpiarFallos(usuario)
            Biometria.marcarPIN(usuario)
            // 3430 solo sirve para entrar la primera vez.
            Sesion.shared.debeCambiarPIN = pin == PIN.porDefecto
            alAcertar()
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

/// Cambiar el PIN propio (pide el actual).
struct CambiarPINView: View {
    @ObservedObject var usuario: Usuario
    /// Si es true, no se puede cerrar hasta elegir un PIN distinto del de fábrica.
    var obligatorio = false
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
            .interactiveDismissDisabled(obligatorio)
            .toolbar {
                if !obligatorio {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: guardar).disabled(!listo) }
            }
        }
        .tamanoMac(380, 300)
    }

    private func guardar() {
        guard PIN.verificar(actual, de: usuario) else { mensaje = "El PIN actual no es correcto"; return }
        guard PIN.valido(nuevo) else { mensaje = "El PIN debe ser de 4 números"; return }
        if obligatorio && nuevo == PIN.porDefecto {
            mensaje = "Elige un PIN distinto del que trae la app."
            return
        }
        PIN.asignar(nuevo, a: usuario)
        Registro.anotar(ctx, accion: "editó", entidad: "Usuario", referencia: usuario.id,
                        detalle: "\(usuario.nombre ?? "") cambió su PIN")
        try? repo.guardar()
        if obligatorio { Sesion.shared.debeCambiarPIN = false }
        dismiss()
    }
}
