//
//  Manual.swift
//  Texto del manual de uso. La vista solo lo muestra: aquí se edita.
//

import SwiftUI

/// Un bloque de un tema: para qué sirve, el paso a paso o los tips.
struct SeccionManual: Identifiable, Hashable {
    var subtitulo: String
    var pasos: [String]
    var tips: [String]
    var id: String { subtitulo }
}

/// Un tema del manual. `id` es el que abre el botón ? de cada sección.
struct TemaManual: Identifiable, Hashable {
    var id: String
    var titulo: String
    var icono: String
    var color: Color
    var secciones: [SeccionManual]
    var palabrasClave: [String]

    /// El buscador mira el título, los pasos, los tips y las palabras clave.
    func coincide(_ consulta: String) -> Bool {
        let q = consulta.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
        guard !q.isEmpty else { return true }
        let textos = [titulo] + palabrasClave + secciones.flatMap { $0.pasos + $0.tips }
        let blob = textos.joined(separator: "\n")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
        return blob.contains(q)
    }
}

/// Catálogo del manual. Nada de este texto vive en la vista.
enum Manual {
    static let temas: [TemaManual] = [
        primeros, navegacion, inicio, ventas, compras, gastos, deudas, caja, inventario,
        clientes, proveedores, reportes, preguntar, bitacora, ajustes,
        pagos, registros, impresion, cierre, whatsapp, siri, icloud, respaldo, seguridad, preguntas
    ]

    static func tema(_ id: String) -> TemaManual? { temas.first { $0.id == id } }
}

/// Arma las tres partes que pide cada tema.
private func tema(_ id: String, _ titulo: String, _ icono: String, _ color: Color,
                   _ claves: [String], paraQue: String, pasos: [String], tips: [String]) -> TemaManual {
    TemaManual(
        id: id, titulo: titulo, icono: icono, color: color,
        secciones: [
            SeccionManual(subtitulo: "Para qué sirve", pasos: [paraQue], tips: []),
            SeccionManual(subtitulo: "Paso a paso", pasos: pasos, tips: []),
            SeccionManual(subtitulo: "Tips", pasos: [], tips: tips)
        ],
        palabrasClave: claves
    )
}

private let primeros = tema(
    "primeros", "Primeros pasos", "flag.fill", .blue,
    ["empezar", "crear", "unirme", "perfil", "pin", "face id", "demostración", "demo"],
    paraQue: "Dejar el negocio listo en este dispositivo y entrar con tu perfil.",
    pasos: [
        "La primera vez elige «Crear el negocio en este dispositivo». Ese Apple ID queda como dueño de los datos.",
        "«Unirme a un negocio existente» sirve cuando el dueño ya te mandó una invitación de iCloud. Si el botón está apagado, esa versión de la app todavía no tiene iCloud.",
        "Después crea tu perfil: nombre, puesto si quieres, foto y un PIN de 4 números. El puesto es solo una etiqueta. El primer perfil queda como admin.",
        "Cada vez que se abre la app, o cuando se bloquea, eliges tu perfil y escribes el PIN.",
        "La primera vez en ese equipo siempre es con PIN. Si Face ID o Touch ID está disponible, las siguientes veces puedes entrar con él. Se enciende o se apaga en Ajustes → Seguridad, y es por perfil y por equipo.",
        "El botón «Modo demostración», abajo en la pantalla del PIN, abre ejemplos inventados, sin código. Los ejemplos se quedan en la memoria de esa sesión: no tocan el negocio real ni iCloud. «Salir», en la franja naranja, regresa a tus datos."
    ],
    tips: [
        "La app no trae ningún PIN de fábrica. Un perfil sin PIN crea el suyo al entrar, después de confirmar con Face ID o el código del equipo.",
        "Cinco PIN seguidos mal bloquean ese perfil 30 segundos. Si se sigue fallando, la espera crece hasta 15 minutos, aunque se cierre la app.",
        "En demostración no se pide PIN ni se bloquea sola."
    ]
)

private let navegacion = tema(
    "navegacion", "Navegación", "circle.circle", .indigo,
    ["rueda", "barra", "atajo", "teclado", "burbuja", "ipad", "mac"],
    paraQue: "Moverte entre las secciones en el teléfono, el iPad y la Mac.",
    pasos: [
        "En el iPhone, y en el iPad cuando la ventana está angosta, abajo está la rueda. Arrástrala para girar. Suelta y se acomoda en la sección de las 12.",
        "También puedes tocar el ícono de una sección: la rueda gira hasta dejarlo arriba.",
        "Mientras giras, o mientras todavía se mueve sola, una burbuja muestra el ícono y el nombre de la sección que quedaría arriba. Se esconde un momento después de detenerse.",
        "En iPad a pantalla ancha y en Mac, la misma lista está en la barra de la izquierda. En Contactos abre Clientes; Proveedores está en el renglón de abajo.",
        "Con teclado: ⌘N abre una venta nueva. ⌘⇧N abre una compra nueva. ⌘F abre el buscador (en Ventas, Clientes, Proveedores o Bitácora; si estás en otra sección, te lleva a Ventas). ⌘R abre Reportes.",
        "En la vista previa de un reporte, ⌘P imprime. En los formularios, ⌘↩ guarda. En una venta o compra nueva, en iPad o Mac, ⌘⇧↩ es «Guardar y otra».",
        "En Gastos, con el periodo en Día, las flechas izquierda y derecha del teclado cambian el día en iPad y Mac.",
        "En Preguntar, Retorno manda la pregunta."
    ],
    tips: [
        "Con Reducir movimiento, la rueda no sigue girando sola ni crece al tocarla. La burbuja sí aparece.",
        "Con VoiceOver, la rueda se ajusta: subir o bajar cambia de sección."
    ]
)

private let inicio = tema(
    "inicio", "Inicio", "chart.bar.xaxis", .blue,
    ["dashboard", "hoy", "avisos", "deudores"],
    paraQue: "Ver cómo va el día: ventas, lo que se debe y los avisos.",
    pasos: [
        "Abre Inicio desde la rueda o la barra.",
        "Arriba está el resumen del día. Las ventas y compras canceladas no entran en las cifras.",
        "El panel de avisos marca clientes atrasados, inventario bajo o folios repetidos. Si todo está bien, dice «Todo en orden».",
        "Desde un aviso de cobranza puedes abrir el mensaje para ese cliente.",
        "Más abajo están las últimas ventas y quién debe más."
    ],
    tips: [
        "El botón ? de esta pantalla abre este tema.",
        "En Mac, el botón + de la barra abre una venta nueva. En el teléfono, ⌘N hace lo mismo si hay teclado."
    ]
)

private let ventas = tema(
    "ventas", "Ventas", "cart", .green,
    ["nota", "folio", "cliente", "kilos", "cuartos"],
    paraQue: "Registrar lo que se le vende a un cliente y, si paga en el momento, anotarlo.",
    pasos: [
        "Toca + o usa ⌘N. Elige el cliente, la fecha y los renglones: producto, cuartos si aplica, kilos y precio por kilo.",
        "Si el cliente ya compró ese producto, la app puede proponer el último precio. Se enciende en Ajustes → Ventas y captura.",
        "«Notas (opcional)» es un comentario de esa nota. No es la forma de pago.",
        "En una venta nueva, «Pagó» anota un abono al momento, con la forma de pago que elijas. «Todo» copia el total.",
        "El interruptor de la impresora imprime el ticket al guardar, si está encendido.",
        "En iPad y Mac, «Guardar y otra» (⌘⇧↩) guarda y deja el formulario listo para la siguiente nota.",
        "El buscador de la lista busca por folio o cliente. ⌘F lo abre."
    ],
    tips: [
        "Abre un folio para editarlo, imprimir el ticket o cancelarlo.",
        "Cancelar no borra la nota: deja de sumar y queda en la bitácora."
    ]
)

private let compras = tema(
    "compras", "Compras", "shippingbox", .orange,
    ["proveedor", "mercancía", "cuartos"],
    paraQue: "Registrar la mercancía que entra y, si se paga en el momento, anotarlo.",
    pasos: [
        "Toca + o usa ⌘⇧N. Elige el proveedor, la fecha y los renglones.",
        "«Notas (opcional)» es un comentario de esa compra.",
        "En una compra nueva, «Pagó» anota un pago al proveedor, con la forma de pago que elijas.",
        "⌘↩ guarda. En iPad y Mac, ⌘⇧↩ es «Guardar y otra».",
        "La lista es del día elegido. Abre una compra para verla, editarla o cancelarla."
    ],
    tips: [
        "Los cuartos de estas compras, menos los vendidos, son la existencia de Inventario.",
        "Una compra cancelada no suma ni mete cuartos."
    ]
)

private let gastos = tema(
    "gastos", "Gastos", "fuelpump", .red,
    ["día", "semana", "mes", "diésel", "luz", "categoría"],
    paraQue: "Anotar lo que se gasta y verlo por día, semana o mes.",
    pasos: [
        "Arriba elige Día, Semana o Mes. La app recuerda el último que usaste.",
        "En Día, las flechas cambian de fecha y «Hoy» regresa. No se puede pasar de hoy. Con teclado en iPad o Mac, las flechas izquierda y derecha hacen lo mismo.",
        "El total del día es el mismo que usa el cierre. Abajo se compara con el mismo día de la semana pasada.",
        "En Semana se ve de lunes a domingo, comparado con la semana anterior. En Mes, el mes completo contra el mes pasado.",
        "Las pastillas de categoría filtran la lista. El + sigue sirviendo con el filtro puesto.",
        "Al crear un gasto eliges categoría, concepto, monto y forma de pago: Efectivo, Tarjeta, Transferencia, Cheque u Otro. Si estás en Día y no es hoy, el gasto queda en el día que estás viendo.",
        "En iPad y Mac a pantalla ancha, a la derecha hay una gráfica de los últimos siete días."
    ],
    tips: [
        "El gasto no tiene un campo de comentarios aparte: el texto es el concepto.",
        "Un gasto cancelado se ve tachado y no entra en el total."
    ]
)

private let deudas = tema(
    "deudas", "Deudas", "arrow.left.arrow.right.circle", .purple,
    ["cobrar", "pagar", "saldo", "abono"],
    paraQue: "Ver a quién se le debe y quién debe, y registrar cobros o pagos.",
    pasos: [
        "La pantalla separa lo que te deben los clientes y lo que tú debes a proveedores.",
        "Abre a la persona para ver su saldo y sus movimientos.",
        "Registra un cobro o un pago con el monto, la forma de pago y, si quieres, una nota.",
        "El saldo baja con los abonos y sube con las ventas o compras que quedan a crédito."
    ],
    tips: [
        "El pago escrito en una venta o compra también es un abono y baja la deuda.",
        "Desde el cliente puedes armar el mensaje de WhatsApp."
    ]
)

private let caja = tema(
    "caja", "Caja", "banknote", .mint,
    ["efectivo", "fondo", "cuadre", "debería haber"],
    paraQue: "Saber cuánto efectivo debería haber en el cajón ese día.",
    pasos: [
        "Elige el día. Escribe «Con cuánto se abrió»: es el fondo con el que empezó la caja. Se guarda por día y es el mismo para todos los equipos del negocio.",
        "«Efectivo que debería haber» suma el fondo, más los cobros en efectivo, menos los pagos en efectivo y menos los gastos en efectivo.",
        "«Por forma de pago» muestra lo que entró y salió con efectivo, tarjeta, transferencia y cheque. Solo el efectivo está en el cajón.",
        "Tarjeta, transferencia, cheque y «Otro» se listan, pero no entran en ese efectivo.",
        "«Ver cierre del día» abre el resumen para imprimirlo o activar el aviso."
    ],
    tips: [
        "Si la caja no cuadra, revisa el fondo y que el dinero de transferencia no lo estés contando como billete.",
        "Lo cancelado no suma. Una nota cancelada no se puede reactivar: si fue un error, captura otra."
    ]
)

private let inventario = tema(
    "inventario", "Inventario", "square.grid.2x2", .brown,
    ["cuartos", "existencia", "canales", "kilos"],
    paraQue: "Ver cuántos cuartos quedan, sin llevar un inventario pieza por pieza.",
    pasos: [
        "La existencia de cuartos es lo comprado menos lo vendido.",
        "Las compras y ventas canceladas no cuentan.",
        "El resto de productos se ve por los kilos de las notas, no por una existencia aparte."
    ],
    tips: [
        "Si el número no te late, revisa una compra o una venta cancelada que todavía esperabas ver sumada.",
        "Preguntar entiende «¿Cuántos cuartos hay?»."
    ]
)

private let clientes = tema(
    "clientes", "Clientes", "person.2", .teal,
    ["contacto", "teléfono", "foto", "saldo", "buscar"],
    paraQue: "Guardar a quién le vendes: nombre, teléfono, dirección, correo, foto y saldo.",
    pasos: [
        "En la barra del iPad o la Mac, Clientes aparece como Contactos. En la rueda es Clientes.",
        "Toca + para dar de alta. El buscador mira nombre, negocio, teléfono y ciudad. ⌘F lo abre.",
        "La foto sale de Fotos, si das permiso.",
        "Dentro del cliente ves el saldo, las ventas y los cobros. «Mensaje» arma el texto de WhatsApp.",
        "Puedes editar los datos o desactivar el contacto. Desactivar lo quita de las listas; el historial se queda."
    ],
    tips: [
        "Proveedores es la misma pantalla, con el otro tipo.",
        "La foto pide permiso de Fotos la primera vez."
    ]
)

private let proveedores = tema(
    "proveedores", "Proveedores", "truck.box", .orange,
    ["contacto", "compra", "pagar"],
    paraQue: "Guardar a quién le compras y cuánto se le debe.",
    pasos: [
        "Abre Proveedores. Es la misma lista de contactos, filtrada a proveedores.",
        "Da de alta con +, busca con el campo de arriba o con ⌘F, y abre a la persona para ver su saldo.",
        "Una compra nueva le aumenta lo que le debes. Un pago se lo resta.",
        "La foto y el teléfono se usan igual que en clientes. El teléfono hace falta para mandar un mensaje por WhatsApp."
    ],
    tips: [
        "En el asistente, «le pagamos 10000 a Carnes del Norte» prepara un pago a proveedor. No se guarda hasta que tocas Guardar."
    ]
)

private let reportes = tema(
    "reportes", "Reportes", "doc.text", .blue,
    ["pdf", "imprimir", "csv", "estado de cuenta"],
    paraQue: "Armar un PDF o un CSV del periodo que elijas, verlo e imprimirlo.",
    pasos: [
        "Elige el tipo: ventas del día, compras y ventas, por cliente, por proveedor, estado de cuenta, utilidad, por cobrar, por pagar o gastos.",
        "Ajusta el día, el mes o el rango, y el contacto cuando el reporte lo pide.",
        "La vista previa es el PDF de verdad. Desde ahí se imprime (⌘P) o se comparte el PDF y el CSV.",
        "El formato de hoja o ticket de 80 mm se elige en la vista previa y también queda en Ajustes → Impresión y tickets."
    ],
    tips: [
        "⌘R abre esta sección desde cualquier pantalla.",
        "El nombre, la dirección y el teléfono de arriba salen de Ajustes → Datos del negocio. La dirección y el teléfono de esa pantalla son para el ticket; no son el domicilio del aviso de privacidad."
    ]
)

private let preguntar = tema(
    "preguntar", "Preguntar", "sparkles", .purple,
    ["asistente", "siri no", "preguntas", "borrador"],
    paraQue: "Preguntar con palabras cómo va el negocio, o pedirle que deje un borrador listo para guardar.",
    pasos: [
        "Escribe y manda con el botón o con Retorno. Nada se guarda solo: si arma una venta, un gasto, un abono o un contacto, tú tocas Guardar.",
        "Al guardar, la tarjeta se pone verde y dice el folio. Si cierras sin guardar, sigue pendiente. Descartar la apaga. Si después cancelas esa nota en otra pantalla, la tarjeta lo dice.",
        "Si el equipo tiene Apple Intelligence, responde con el modelo de Apple dentro del dispositivo. Si no, usa el modo básico por palabras clave. El pie de la pantalla lo dice.",
        "Estas preguntas sí las entiende el modo básico: «¿Cuánto me debe Pablo?», «¿Quién me debe más?», «deuda total», «ventas de hoy», «ventas de ayer», «ventas del lunes», «¿cuántos cuartos hay?», «utilidad del mes», «¿cómo vamos comparado con ayer?», «¿a cómo le cobro a Pablo?», «¿qué se vende más?», «clientes que no han venido».",
        "Estas órdenes arman un borrador: «abre inventario», «llévame a caja», «cierre del día», «agrega un cliente nuevo Juan Pérez 8112345678», «gasté 1200 de diésel», «compra a Carnes del Norte de 4 cuartos 380 kg a 95», «Pablo abonó 5000», «le pagamos 10000 a Carnes del Norte», «mándale mensaje a Pablo», «registra venta a Pablo 2 cuartos 90 kg a 120», «imprime el ticket del folio 12», «hoja del estado de cuenta de Pablo».",
        "Si faltan el nombre o el monto, el asistente pregunta y espera la respuesta. «No» o «cancela» deja el borrador."
    ],
    tips: [
        "Una pregunta de saldo no anota nada. Una orden de venta solo llena el formulario.",
        "Las preguntas no salen del equipo."
    ]
)

private let bitacora = tema(
    "bitacora", "Bitácora", "clock.arrow.circlepath", .gray,
    ["historial", "quién", "folio", "auditoría"],
    paraQue: "Ver quién creó, editó, canceló o restauró algo, y cuándo.",
    pasos: [
        "Cada alta, cambio, cancelación y restauración deja un renglón con la persona, el dispositivo, la acción y el folio si tiene.",
        "El filtro por dispositivo separa, por ejemplo, el iPad del mostrador y la Mac de la oficina. Los registros viejos salen como «—».",
        "El buscador mira el texto y el folio. ⌘F lo abre cuando estás en esta sección.",
        "«Cargar más» trae los renglones siguientes.",
        "Lo que se anota desde Siri queda con el autor «Siri»."
    ],
    tips: [
        "Sirve para revisar un cuadre: quién canceló una nota o quién restableció un PIN.",
        "No se borra desde esta pantalla."
    ]
)

private let ajustes = tema(
    "ajustes", "Ajustes", "gearshape", .gray,
    ["negocio", "seguridad", "respaldo", "apariencia", "personas"],
    paraQue: "Configurar el negocio, las personas, la seguridad, la impresión, iCloud y el respaldo.",
    pasos: [
        "Datos del negocio: el nombre, y la dirección y el teléfono que salen en tickets y reportes. Más abajo, el responsable, el domicilio y el correo del aviso de privacidad.",
        "Personas: perfiles, foto y PIN. Desde el perfil de otra persona se puede restablecer su PIN.",
        "Seguridad: a los cuántos minutos se bloquea, Face ID o Touch ID, y bloquear ahora.",
        "Arriba también están Bloquear y Cambiar usuario. Cambiar usuario cierra el perfil y vuelve a la lista de personas.",
        "Impresión y tickets, respaldo, iCloud y compartir, y esta ayuda están en la misma lista.",
        "Apariencia y Ventas y captura cambian cómo se ve y cómo se propone el precio."
    ],
    tips: [
        "La versión de la app está al final de la lista.",
        "Ayuda y legal abre este manual y la privacidad."
    ]
)

private let pagos = tema(
    "pagos", "Formas de pago y comentarios", "creditcard", .green,
    ["efectivo", "transferencia", "cheque", "notas", "comentarios"],
    paraQue: "Dejar claro con qué se pagó y anotar un comentario cuando la pantalla lo tiene.",
    pasos: [
        "En un gasto eliges la forma de pago: Efectivo, Tarjeta, Transferencia, Cheque u Otro.",
        "En un cobro o un pago a proveedor pasa lo mismo, y además hay «Notas (opcional)».",
        "En una venta o una compra, «Notas (opcional)» es el comentario. La forma de pago se elige junto a «Pagó».",
        "Si no eliges otra forma, el pago queda como efectivo.",
        "La caja solo mete al efectivo lo que quedó como efectivo."
    ],
    tips: [
        "Un gasto no tiene notas aparte del concepto.",
        "Con Otro, explica en los comentarios cómo se pagó."
    ]
)

private let registros = tema(
    "registros", "Cancelar y editar", "pencil.slash", .red,
    ["cancelar", "editar", "borrar", "folio"],
    paraQue: "Corregir una nota sin perder el rastro.",
    pasos: [
        "Abre la venta, la compra, el gasto o el abono.",
        "Editar cambia los datos, marca el registro como editado y anota el antes y el después en la bitácora.",
        "Cancelar pide confirmación. El registro no se borra: queda cancelado, deja de sumar y se anota quién lo canceló.",
        "Desactivar un contacto lo quita de las listas y conserva su historial."
    ],
    tips: [
        "No hay un botón de borrar el registro. Cancelar es la forma de sacarlo de los totales.",
        "La bitácora es donde se revisa quién lo hizo."
    ]
)

private let impresion = tema(
    "impresion", "Tickets e impresión", "printer", .blue,
    ["airprint", "ticket", "80", "carta", "⌘P"],
    paraQue: "Imprimir un ticket de 80 mm o una hoja, con una impresora AirPrint.",
    pasos: [
        "En una venta, enciende el ícono de la impresora antes de guardar si quieres el ticket en ese momento.",
        "Desde el folio también se puede volver a imprimir el ticket.",
        "En Reportes, abre la vista previa, elige hoja o ticket, e imprime. ⌘P imprime esa vista.",
        "Compartir manda el PDF a WhatsApp, Mail u otra app. Tú eliges a quién.",
        "El ancho del ticket, el mensaje del pie y los datos de arriba se cambian en Ajustes → Impresión y tickets y en Datos del negocio."
    ],
    tips: [
        "La impresora tiene que estar en la misma red y ser compatible con AirPrint.",
        "En Mac se abre el diálogo de impresión del sistema."
    ]
)

private let cierre = tema(
    "cierre", "Cierre del día", "moon.stars", .indigo,
    ["notificación", "aviso", "hora", "caja"],
    paraQue: "Recibir un aviso con lo vendido, lo cobrado y lo que debería haber en caja.",
    pasos: [
        "En Caja, toca «Ver cierre del día».",
        "Enciende «Mandar el cierre del día». La app explica el aviso y, si aceptas, pide el permiso de notificaciones. No lo pide al abrir la app.",
        "Elige la hora. A esa hora llega la notificación.",
        "Al tocarla se abre el cierre completo, listo para imprimirlo.",
        "Apagar el interruptor cancela el aviso."
    ],
    tips: [
        "El texto del aviso usa las mismas cifras que Caja: solo el efectivo entra en «debería haber».",
        "En Preguntar, «cierre del día» o «cómo nos fue» arma ese resumen."
    ]
)

private let whatsapp = tema(
    "whatsapp", "Avisos por WhatsApp", "message", .green,
    ["mensaje", "cobro", "teléfono"],
    paraQue: "Armar un mensaje de cobro o de saldo y mandarlo tú, desde WhatsApp.",
    pasos: [
        "Abre el cliente o el proveedor y toca «Mensaje». También puedes llegar desde un aviso de Inicio o pidiéndoselo a Preguntar.",
        "La app escribe el texto según el saldo. Puedes leerlo antes de enviarlo.",
        "«Mandar por WhatsApp» abre WhatsApp con ese texto, si el contacto tiene teléfono.",
        "Si no tiene teléfono, la pantalla pide agregarlo."
    ],
    tips: [
        "El mensaje lo inicia el negocio. La app no manda publicidad ni escribe sola.",
        "Sin la app de WhatsApp, el botón no tiene a dónde abrir."
    ]
)

private let siri = tema(
    "siri", "Siri y Atajos", "mic", .pink,
    ["atajo", "frase", "desbloquear", "shortcuts"],
    paraQue: "Consultar o anotar con la voz, y abrir el manual, usando las frases registradas en la app.",
    pasos: [
        "Di la frase con el nombre de la app al final. Si falta un dato, como el cliente, Siri lo pregunta.",
        #"«¿Cuánto me debe Pablo en Sus Amigos?» Responde cuánto debe ese cliente. Con un proveedor, dice cuánto le debes. Pide desbloquear el dispositivo."#,
        #"«Ventas de hoy en Sus Amigos» Responde los kilos y el total vendido hoy. Pide desbloquear."#,
        #"«Nueva venta en Sus Amigos» Abre el formulario de una venta."#,
        #"«Registra un gasto en Sus Amigos» Pide el monto y el concepto, confirma y lo guarda con el autor Siri. Pide desbloquear."#,
        #"«¿A quién le debo en Sus Amigos?» Resume las deudas con proveedores. Pide desbloquear."#,
        #"«Abre Inventario en Sus Amigos» Abre esa sección: Inicio, Ventas, Compras u otra."#,
        #"«Abre el manual en Sus Amigos» Abre este manual, también desde la pantalla del PIN."#,
        "Si el negocio todavía no está configurado, o estás en demostración, los atajos que leen o escriben datos contestan: «Abre Sus Amigos para configurarla».",
        "Para verlas en la app Atajos, usa el botón de abajo o abre Atajos y busca Sus Amigos."
    ],
    tips: [
        "Un gasto por Siri no se guarda hasta que confirmas el diálogo.",
        "El manual no lee datos del negocio, por eso se puede abrir sin haber entrado."
    ]
)

private let icloud = tema(
    "icloud", "iCloud y compartir", "icloud", .cyan,
    ["dueño", "invitado", "sin internet", "pendientes", "invitar"],
    paraQue: "Saber quién manda en los datos y qué pasa cuando no hay señal.",
    pasos: [
        "Quien toca «Crear el negocio en este dispositivo» es el dueño. Los invitados ven el mismo negocio y no administran las invitaciones.",
        "El dueño invita en Ajustes → Usuarios → Invitaciones. La otra persona acepta con su Apple ID y, en su equipo, elige «Unirme a un negocio existente».",
        "Quitar a alguien es el botón Quitar en esa misma pantalla de invitaciones. Si eres invitado, no puedes quitarte tú: lo hace el dueño.",
        "Sin internet se puede seguir vendiendo y comprando. Arriba, o en Inicio y Ventas, verás que no hay señal y cuántos registros faltan por subir. Al volver la conexión se suben solos.",
        "Mientras falte algo por subir, la app guarda un archivo extra, pendientes-sin-subir.json. Se comparte desde Ajustes → iCloud y compartir, y se restaura en Respaldo.",
        "Si Ajustes dice que iCloud está apagado, los datos se quedan en ese equipo y los botones de invitar y de unirse no se pueden usar."
    ],
    tips: [
        "Cada quien entra con su perfil y su PIN. La invitación de iCloud no sustituye el PIN.",
        "En demostración no se sincroniza nada."
    ]
)

private let respaldo = tema(
    "respaldo", "Respaldo", "externaldrive", .blue,
    ["json", "csv", "exportar", "importar", "automático"],
    paraQue: "Sacar una copia de los datos y volver a meterla si hace falta.",
    pasos: [
        "Ajustes → Respaldo → «Guardar respaldo en un archivo…» escribe un JSON. Tú eliges la carpeta: USB, Archivos, Drive o correo.",
        "«Restaurar desde un respaldo…» lee un JSON y te dice cuántos registros va a agregar antes de hacerlo. Solo agrega lo que falta: no borra, no duplica y no deshace cambios.",
        "«Preparar JSON y CSV para compartir» deja listos el JSON completo y un CSV de ventas, compras y gastos, para mandarlos con el botón de compartir.",
        "En Ajustes → Respaldo elige una carpeta de iCloud Drive o una USB. La app copia ahí sola al abrir, al cerrar y cada 4 horas si hubo cambios. En el equipo también quedan los últimos 15 días. Si alguien borra la carpeta, Inicio te avisa.",
        "En Mac, «Abrir carpeta de respaldos automáticos» muestra esa carpeta.",
        "«Proteger los respaldos con un código» los cifra. Anota las 24 letras en papel y guárdalas fuera del equipo: sin ellas nadie puede abrir esos archivos.",
        "En un equipo nuevo, en la primera pantalla toca «Ya tengo un respaldo: restaurarlo aquí» y elige el archivo.",
        "Guardar el archivo a mano marca el paso de respaldo de los primeros pasos."
    ],
    tips: [
        "El JSON y el CSV salen de este equipo. Compartirlos es decisión de quien los exporta.",
        "El respaldo no trae los PIN: al restaurar en otro equipo, cada persona crea el suyo."
    ]
)

private let seguridad = tema(
    "seguridad", "Seguridad", "lock", .red,
    ["pin", "bloqueo", "face id", "sesión", "olvidé"],
    paraQue: "Que el negocio no se quede abierto y que cada quien entre con su PIN.",
    pasos: [
        "Al abrir la app siempre pide el PIN. En Ajustes → Seguridad, «Pedir PIN si no se usa» puede ser 1, 5, 15 o 30 minutos, o nunca. El valor de fábrica es 5 minutos. «Nunca» no quita el PIN al abrir.",
        "«Bloquear ahora», o el botón Bloquear de Ajustes, vuelve a la pantalla del PIN sin cerrar el perfil.",
        "«Cambiar usuario» cierra el perfil y muestra la lista de personas.",
        "Face ID o Touch ID se activa por perfil en Seguridad. La primera vez en ese equipo es con PIN.",
        "Si a otra persona se le olvida el PIN, el admin abre su perfil en Ajustes → Personas y toca «Restablecer su PIN». El PIN anterior deja de servir, se anota en la bitácora y al entrar crea uno nuevo.",
        "Si se te olvida el tuyo, toca «Olvidé mi PIN» en la pantalla de entrada. Te pide el código o la contraseña del equipo y pones uno nuevo. Queda en la bitácora. Al admin se le pide además el código de recuperación, si los respaldos están protegidos. Si lo perdió, puede poner otro PIN después de 24 horas."
    ],
    tips: [
        "El admin (corona naranja) agrega personas, restablece PIN, hace y restaura respaldos, invita y cambia los datos del negocio. Los demás capturan y consultan.",
        "Conviene tener dos admins: si uno olvida su PIN, el otro se lo restablece.",
        "El modo demostración no usa estos bloqueos."
    ]
)

private let preguntas = tema(
    "preguntas", "Preguntas frecuentes", "questionmark.circle", .blue,
    ["no aparecen", "olvidé", "iphone nuevo", "no cuadra", "imprimir"],
    paraQue: "Salir de los cinco problemas que más se repiten.",
    pasos: [
        "«No me aparecen los datos de otro dispositivo.» Los dos equipos tienen que usar el negocio del dueño: el otro entra con la invitación, no creando un negocio nuevo. Sin señal, los cambios se quedan en el equipo que los capturó hasta que vuelve el internet. En Ajustes → iCloud y compartir se ve cuántos faltan por subir.",
        "«Se me olvidó el PIN.» Toca «Olvidé mi PIN» en la pantalla de entrada, confirma con el código o la contraseña del equipo y pon uno nuevo. El admin también puede restablecerlo desde Ajustes → Personas.",
        "«Cambié de iPhone.» Con iCloud activo, entra con el Apple ID del dueño o acepta la invitación. Mientras iCloud esté apagado, en el equipo viejo guarda el JSON desde Ajustes → Respaldo y en el nuevo usa «Restaurar desde un respaldo…». Restaurar agrega; no borra lo que ya hubiera.",
        "«La caja no cuadra.» «Debería haber» solo cuenta efectivo: fondo con el que se abrió, más cobros en efectivo, menos pagos y gastos en efectivo. Una transferencia no es un billete en el cajón. Revisa también que el fondo del día sea el correcto y que no estés contando una nota cancelada.",
        "«Cómo imprimo.» En la venta, enciende la impresora antes de guardar, o abre el folio e imprime el ticket. Para una hoja, ve a Reportes, abre la vista previa e imprime, o usa ⌘P. La impresora tiene que ser AirPrint. El formato se cambia en esa vista o en Ajustes → Impresión y tickets."
    ],
    tips: [
        "El botón ? de cada sección abre el tema de esa pantalla.",
        "Desde el PIN, el enlace Ayuda abre este manual sin entrar al negocio."
    ]
)
