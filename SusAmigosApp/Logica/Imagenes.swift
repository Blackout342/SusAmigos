//
//  Imagenes.swift
//  Fotos: convertir Data <-> Image en iPhone y Mac, y reducir tamaño antes de guardar.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

enum Imagenes {
    /// Reduce la foto a máx. 600 px y la comprime a JPEG (para que iCloud no sufra).
    static func comprimir(_ data: Data, maximo: CGFloat = 600) -> Data? {
        guard let img = PlatformImage(data: data) else { return nil }
        let size = img.size
        let escala = min(1, maximo / max(size.width, size.height))
        let nuevo = CGSize(width: size.width * escala, height: size.height * escala)
        #if canImport(UIKit)
        let r = UIGraphicsImageRenderer(size: nuevo)
        let out = r.image { _ in img.draw(in: CGRect(origin: .zero, size: nuevo)) }
        return out.jpegData(compressionQuality: 0.7)
        #else
        let out = NSImage(size: nuevo)
        out.lockFocus()
        img.draw(in: NSRect(origin: .zero, size: nuevo))
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        #endif
    }

    static func imagen(_ data: Data?) -> Image? {
        guard let data, let img = PlatformImage(data: data) else { return nil }
        #if canImport(UIKit)
        return Image(uiImage: img)
        #else
        return Image(nsImage: img)
        #endif
    }
}

/// Círculo con la foto del contacto o sus iniciales.
struct Avatar: View {
    let foto: Data?
    let nombre: String
    var tam: CGFloat = 36
    var color: Color = .accentColor

    private var iniciales: String {
        nombre.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        Group {
            if let img = Imagenes.imagen(foto) {
                img.resizable().scaledToFill()
            } else {
                Text(iniciales.isEmpty ? "?" : iniciales)
                    .font(.system(size: tam * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(color.gradient)
            }
        }
        .frame(width: tam, height: tam)
        .clipShape(Circle())
    }
}
