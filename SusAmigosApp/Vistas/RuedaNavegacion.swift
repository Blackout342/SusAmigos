//
//  RuedaNavegacion.swift
//  Navegación del iPhone: una rueda tipo reloj que se gira con el dedo.
//  La sección que queda arriba (en las 12) es la que se abre.
//

import SwiftUI

nonisolated enum Seccion: String, CaseIterable, Identifiable {
    case inicio, preguntar, ventas, compras, caja, gastos, clientes, proveedores, deudas, inventario, reportes, bitacora, ajustes
    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .inicio: "Inicio"
        case .preguntar: "Preguntar"
        case .ventas: "Ventas"
        case .compras: "Compras"
        case .caja: "Caja"
        case .gastos: "Gastos"
        case .clientes: "Clientes"
        case .proveedores: "Proveedores"
        case .deudas: "Deudas"
        case .inventario: "Inventario"
        case .reportes: "Reportes"
        case .bitacora: "Bitácora"
        case .ajustes: "Ajustes"
        }
    }

    var icono: String {
        switch self {
        case .inicio: "chart.bar.xaxis"
        case .preguntar: "sparkles"
        case .ventas: "cart"
        case .compras: "shippingbox"
        case .caja: "banknote"
        case .gastos: "fuelpump"
        case .clientes: "person.2"
        case .proveedores: "truck.box"
        case .deudas: "arrow.left.arrow.right.circle"
        case .inventario: "square.grid.2x2"
        case .reportes: "doc.text"
        case .bitacora: "clock.arrow.circlepath"
        case .ajustes: "gearshape"
        }
    }

    @MainActor
    @ViewBuilder
    var vista: some View {
        switch self {
        case .inicio: DashboardView()
        case .preguntar: PreguntarView()
        case .ventas: VentasView()
        case .compras: ComprasView()
        case .caja: CajaView()
        case .gastos: GastosView()
        case .clientes: ContactosView(tipo: .cliente)
        case .proveedores: ContactosView(tipo: .proveedor)
        case .deudas: DeudasView()
        case .inventario: InventarioView()
        case .reportes: ReportesView()
        case .bitacora: BitacoraView()
        case .ajustes: AjustesView()
        }
    }
}

/// Pantalla principal del iPhone: contenido arriba, rueda abajo.
struct PrincipalConRueda: View {
    @Bindable private var nav = Navegacion.shared
    /// La pantalla que se ve y la anterior (para animar el cambio).
    @State private var mostrada: Seccion = Navegacion.shared.seccion
    @State private var anterior: Seccion?
    /// Pantallas ya abiertas: se quedan vivas (ocultas) para que al volver aparezcan al instante,
    /// sin reconstruirse ni "brincar" mientras se acomodan.
    @State private var abiertas: [Seccion] = [Navegacion.shared.seccion]
    /// Hacia dónde giró la rueda: la pantalla nueva entra desde ese lado.
    @State private var direccion: CGFloat = 1

    var body: some View {
        // Contenido ARRIBA y rueda ABAJO en su propio bloque blanco: nada de la pantalla
        // (listas, barra de búsqueda, botones) queda debajo de la rueda.
        VStack(spacing: 0) {
            ZStack {
                ForEach(abiertas) { s in
                    let visible = s == mostrada
                    s.vista
                        .opacity(visible ? 1 : 0)
                        .offset(x: visible ? 0 : (s == anterior ? -14 : 22) * direccion)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .zIndex(visible ? 1 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .onChange(of: nav.seccion) { vieja, nueva in
                let todas = Seccion.allCases
                let i = todas.firstIndex(of: nueva) ?? 0, j = todas.firstIndex(of: vieja) ?? 0
                direccion = i >= j ? 1 : -1
                anterior = vieja
                let nueva_ = !abiertas.contains(nueva)
                if nueva_ {
                    // La primera vez se crea invisible y se deja acomodar (barra de título, listas)
                    // un instante antes de mostrarla: así no se ve el "brinco".
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { abiertas.append(nueva) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + (nueva_ ? 0.06 : 0)) {
                    guard nav.seccion == nueva else { return }
                    withAnimation(.smooth(duration: 0.3)) { mostrada = nueva }
                }
            }
            // zIndex alto: la burbuja de la rueda se dibuja encima de la pantalla.
            RuedaNavegacion(seleccion: $nav.seccion)
                .frame(maxWidth: .infinity)
                .zIndex(2)
        }
        // Fondo igual al de las listas: alrededor del disco no se ven "picos" de otro color.
        .background(Color.fondoRueda.ignoresSafeArea())
    }
}

extension Color {
    #if canImport(UIKit)
    static let fondoDisco = Color(uiColor: .secondarySystemGroupedBackground).opacity(0.7)
    #else
    static let fondoDisco = Color(nsColor: .controlBackgroundColor).opacity(0.7)
    #endif
    #if canImport(UIKit)
    static let fondoRueda = Color.fondoApp
    #else
    static let fondoRueda = Color.fondoApp
    #endif
}

struct RuedaNavegacion: View {
    @Binding var seleccion: Seccion

    private let secciones = Seccion.allCases
    private var paso: Double { 360 / Double(secciones.count) }

    /// Posición en "tics" (como el segundero): cada tic avanza exactamente una sección.
    /// Puede ser negativa o mayor que el número de secciones; se usa módulo.
    @State private var tic = 0
    @State private var ticAlEmpezar: Int?
    @State private var marcaActual = 0
    @AppStorage(Pref.vibracion) private var vibracion = true
    @State private var recorrido: Task<Void, Never>?
    @State private var confirmar: Task<Void, Never>?
    /// Dedo abajo o tics de inercia todavía corriendo. La burbuja depende de esto.
    @State private var girando = false
    /// Solo con el dedo apoyado: el alto crece y vuelve al soltar.
    @State private var arrastrando = false
    /// La burbuja se queda un instante después de que la rueda ya se detuvo.
    @State private var mostrarBurbuja = false
    @State private var ocultarBurbuja: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Giro en grados que se dibuja (siempre múltiplo exacto de un paso).
    private var giro: Double { Double(tic) * paso }

    /// Todos los movimientos usan exactamente la misma animación: un tic de reloj.
    private let animacionTic = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.22)
    /// Tiempo entre tic y tic cuando la rueda recorre varias secciones.
    private let ritmo: UInt64 = 140_000_000
    /// Cuántos puntos hay que arrastrar el dedo para avanzar un tic.
    private let distanciaTic: CGFloat = 46

    static let alto: CGFloat = 118
    /// Alto quieto, o más alto mientras el dedo arrastra (salvo Reduce Motion).
    private var altoVisible: CGFloat { arrastrando && !reduceMotion ? 150 : Self.alto }
    /// Sección que quedaría en las 12 si la rueda se soltara ahora.
    private var seccionPrevista: Seccion { secciones[indice(para: giro)] }

    var body: some View {
        GeometryReader { geo in
            // Radio más chico: los íconos de los lados caben en la pantalla.
            let radio = max(geo.size.width * 0.48, 180)
            let centro = CGPoint(x: geo.size.width / 2, y: radio + 44)

            ZStack {
                // Disco claro, casi del color del fondo, con borde fino.
                Circle()
                    .fill(Color.fondoDisco)
                    .frame(width: radio * 2 + 70, height: radio * 2 + 70)
                    .position(centro)
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                    .frame(width: radio * 2 + 70, height: radio * 2 + 70)
                    .position(centro)

                // Marcas de reloj
                ForEach(0..<(secciones.count * 4), id: \.self) { i in
                    marca(i, radio: radio, centro: centro)
                }

                // Íconos
                ForEach(Array(secciones.enumerated()), id: \.element) { i, s in
                    icono(i, s, radio: radio, centro: centro)
                }

                // Marca fija en las 12: no gira. Señala cuál ícono queda elegido.
                indicadorDoce
                    .position(x: geo.size.width / 2, y: 8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        recorrido?.cancel()
                        if ticAlEmpezar == nil {
                            ticAlEmpezar = tic
                            arrastrando = true
                            empezarGiro()
                        }
                        // Arrastrar a la izquierda avanza (sentido de las manecillas)
                        let pasos = Int((-v.translation.width / distanciaTic).rounded(.towardZero))
                        let destino = (ticAlEmpezar ?? tic) + pasos
                        if destino != tic { mover(a: destino) }
                    }
                    .onEnded { _ in
                        ticAlEmpezar = nil
                        arrastrando = false
                        programarSeleccion()
                    }
            )
        }
        .frame(height: altoVisible)
        // El alto solo anima al apoyar o soltar el dedo. Los tics siguen con su curva.
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86), value: arrastrando)
        // Sin recorte abajo: el disco sigue hasta el borde de la pantalla (antes quedaba una franja blanca).
        .mask(Rectangle().padding(.bottom, -200))
        // La burbuja va fuera de la máscara para no recortarse y quedar sobre la pantalla.
        .overlay(alignment: .top) { burbujaSeleccion }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: vibracion ? marcaActual : -1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sección")
        .accessibilityValue(seccionPrevista.titulo)
        .accessibilityHint(girando ? "Girando" : "Desliza hacia arriba o abajo para cambiar de sección")
        .accessibilityAdjustableAction { direccion in
            switch direccion {
            case .increment: cambiarPorVoz(1)
            case .decrement: cambiarPorVoz(-1)
            @unknown default: break
            }
        }
        .onAppear {
            if let i = secciones.firstIndex(of: seleccion) { tic = i; marcaActual = i }
        }
        .onChange(of: seleccion) { _, nueva in
            // Si otra pantalla nos mandó a una sección (ej. tocar una tarjeta), la rueda gira hasta ella.
            guard let i = secciones.firstIndex(of: nueva), indice(para: giro) != i else { return }
            irA(i)
        }
    }

    private func marca(_ i: Int, radio: CGFloat, centro: CGPoint) -> some View {
        let principal = i % 4 == 0
        let grados: Double = Double(i) * paso / 4 - giro
        return Capsule()
            .fill(Color.primary.opacity(principal ? 0.25 : 0.1))
            .frame(width: principal ? 2.5 : 1.5, height: principal ? 10 : 6)
            .offset(y: -(radio + 29))
            .rotationEffect(.degrees(grados))
            .position(centro)
    }

    @ViewBuilder
    private func icono(_ i: Int, _ s: Seccion, radio: CGFloat, centro: CGPoint) -> some View {
        let angulo: Double = normalizar(Double(i) * paso - giro)
        if abs(angulo) < 70 {
            let rad: Double = angulo * .pi / 180
            let cerca: Double = max(0, 1 - abs(angulo) / paso)  // 1 en las 12, 0 a un paso
            let x: CGFloat = centro.x + radio * CGFloat(sin(rad))
            let y: CGFloat = centro.y - radio * CGFloat(cos(rad))
            Button { irA(i) } label: {
                EtiquetaRueda(seccion: s, cerca: cerca, angulo: angulo)
            }
            .buttonStyle(.plain)
            .position(x: x, y: y)
            .accessibilityLabel(s.titulo)
        }
    }

    /// Lleva un ángulo a -180...180
    private func normalizar(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 360)
        if x > 180 { x -= 360 }
        if x < -180 { x += 360 }
        return x
    }

    private func indice(para g: Double) -> Int {
        let n = secciones.count
        let i = Int((g / paso).rounded()) % n
        return i < 0 ? i + n : i
    }

    /// Un tic hacia el destino, siempre con la misma animación.
    /// Con Reduce Motion salta directo: no hay cola de tics.
    private func mover(a destino: Int) {
        if reduceMotion {
            recorrido?.cancel()
            saltar(a: destino)
            return
        }
        let paso1 = destino > tic ? 1 : -1
        withAnimation(animacionTic) { tic += paso1 }
        marcaActual = indice(para: giro)
        // Si el dedo fue más rápido, los tics restantes siguen al mismo ritmo.
        if tic != destino {
            recorrido?.cancel()
            recorrido = Task { @MainActor in
                while tic != destino, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: ritmo)
                    if Task.isCancelled { return }
                    withAnimation(animacionTic) { tic += paso1 }
                    marcaActual = indice(para: giro)
                }
            }
        }
    }

    /// La pantalla cambia cuando la rueda se queda quieta (no en cada tic).
    private func programarSeleccion() {
        confirmar?.cancel()
        let pendiente = recorrido
        confirmar = Task { @MainActor in
            await pendiente?.value
            if Task.isCancelled { return }
            // La rueda ya no se mueve. La burbuja espera 0.25 s y se va.
            detenerGiro()
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            let s = secciones[indice(para: giro)]
            if s != seleccion { seleccion = s }
        }
    }

    /// Tocar un ícono: la rueda avanza tic por tic (por el camino más corto) hasta él.
    private func irA(_ i: Int) {
        let n = secciones.count
        var diferencia = (i - indice(para: giro)) % n
        if diferencia > n / 2 { diferencia -= n }
        if diferencia < -n / 2 { diferencia += n }
        guard diferencia != 0 else { return }
        let destino = tic + diferencia
        recorrido?.cancel()
        confirmar?.cancel()
        empezarGiro()
        if reduceMotion {
            saltar(a: destino)
            let s = secciones[indice(para: giro)]
            if s != seleccion { seleccion = s }
            detenerGiro()
            return
        }
        recorrido = Task { @MainActor in
            let paso1 = diferencia > 0 ? 1 : -1
            while tic != destino, !Task.isCancelled {
                withAnimation(animacionTic) { tic += paso1 }
                marcaActual = indice(para: giro)
                try? await Task.sleep(nanoseconds: ritmo)
            }
            if !Task.isCancelled {
                let s = secciones[indice(para: giro)]
                if s != seleccion { seleccion = s }
                detenerGiro()
            }
        }
    }

    /// VoiceOver: un paso arriba o abajo. Reduce Motion salta; si no, gira como un toque.
    private func cambiarPorVoz(_ delta: Int) {
        let n = secciones.count
        let destino = (indice(para: giro) + delta + n) % n
        irA(destino)
    }

    /// Pone el tic en el destino sin animar. Solo se usa con Reduce Motion.
    private func saltar(a destino: Int) {
        var transaccion = Transaction()
        transaccion.disablesAnimations = true
        withTransaction(transaccion) { tic = destino }
        marcaActual = indice(para: giro)
    }

    /// Muestra la burbuja. Si ya estaba despidiéndose, se queda.
    private func empezarGiro() {
        girando = true
        ocultarBurbuja?.cancel()
        mostrarBurbuja = true
    }

    /// Programa el cierre de la burbuja 0.25 s después de que la rueda se detiene.
    private func detenerGiro() {
        girando = false
        ocultarBurbuja?.cancel()
        ocultarBurbuja = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            mostrarBurbuja = false
        }
    }

    /// Triángulo fijo en las 12. No recibe toques.
    private var indicadorDoce: some View {
        Image(systemName: "arrowtriangle.down.fill")
            .font(.system(size: 9))
            .foregroundStyle(Color.accentColor)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Cápsula con el ícono y el nombre de la sección que va a quedar arriba.
    private var burbujaSeleccion: some View {
        let seccion = seccionPrevista
        return HStack(spacing: 8) {
            Image(systemName: seccion.icono)
                .font(.system(size: 28, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
            Text(seccion.titulo)
                .font(.headline)
                .contentTransition(.numericText())
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .scaleEffect(mostrarBurbuja ? 1 : 0.85)
        .opacity(mostrarBurbuja ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: mostrarBurbuja)
        .offset(y: -58)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .zIndex(50)
    }
}

private struct EtiquetaRueda: View {
    let seccion: Seccion
    let cerca: Double
    let angulo: Double

    var body: some View {
        // cerca va de 1 (en las 12) a 0 (a un paso). Tamaño, color y fondo salen de ese
        // número, sin un umbral ni una animación extra que haga parpadear la etiqueta.
        let tinta = Color.primary.opacity(0.75).mix(with: Color.accentColor, by: cerca)
        VStack(spacing: 3) {
            Image(systemName: seccion.icono)
                .font(.system(size: 22 + 4 * cerca, weight: .medium))
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.accentColor.opacity(0.14 * cerca)))
            Text(seccion.titulo)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(tinta)
        .opacity(max(0.55, 1 - abs(angulo) / 140))
    }
}
