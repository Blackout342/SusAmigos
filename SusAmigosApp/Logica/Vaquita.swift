//
//  Vaquita.swift
//  Logo de vaquita (dibujo original, vectorial) para tickets y hojas.
//  Línea negra gruesa: se imprime bien en impresora térmica (blanco y negro).
//

import CoreGraphics
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum Vaquita {
    /// Dibuja la cabeza de la vaca dentro de `rect` (contexto con origen arriba-izquierda).
    /// `color`: hocico rosita (hoja); en ticket va en blanco y negro.
    static func dibujar(en rect: CGRect, color: Bool) {
        #if canImport(UIKit)
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        #else
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        #endif
        let lado = min(rect.width, rect.height)
        let e = lado / 100
        let o = CGPoint(x: rect.midX - lado / 2, y: rect.midY - lado / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * e, y: o.y + y * e) }
        func r(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: o.x + (cx - w / 2) * e, y: o.y + (cy - h / 2) * e, width: w * e, height: h * e)
        }
        // Solo la silueta, toda en negro (sin detalles): se ve limpia y se imprime perfecto en térmica.
        _ = color
        let negro = CGColor(gray: 0, alpha: 1)
        ctx.saveGState()
        ctx.setFillColor(negro)
        ctx.setStrokeColor(negro)
        ctx.setLineCap(.round)

        // Cuernos (trazo grueso)
        ctx.setLineWidth(7 * e)
        for lado in [-1.0, 1.0] as [CGFloat] {
            let cuerno = CGMutablePath()
            cuerno.move(to: p(50 + lado * 15, 24))
            cuerno.addQuadCurve(to: p(50 + lado * 28, 5), control: p(50 + lado * 29, 19))
            ctx.addPath(cuerno)
            ctx.strokePath()
        }
        // Orejas inclinadas
        for lado in [-1.0, 1.0] as [CGFloat] {
            ctx.saveGState()
            let c = p(50 + lado * 35, 37)
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: lado * 0.35)
            ctx.fillEllipse(in: CGRect(x: -15 * e, y: -7.5 * e, width: 30 * e, height: 15 * e))
            ctx.restoreGState()
        }
        // Cabeza
        ctx.addPath(CGPath(roundedRect: r(50, 47, 54, 62), cornerWidth: 25 * e, cornerHeight: 27 * e, transform: nil))
        ctx.fillPath()
        // Hocico (más ancho que la cabeza, como en la silueta clásica)
        ctx.fillEllipse(in: r(50, 73, 50, 30))
        ctx.restoreGState()
    }
}
