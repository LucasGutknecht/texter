// Uso: rasterizar <entrada.svg> <saida.png> <lado em pixels>
import AppKit

func falhar(_ mensagem: String) -> Never {
    FileHandle.standardError.write("rasterizar: \(mensagem)\n".data(using: .utf8)!)
    exit(1)
}

let argumentos = CommandLine.arguments
guard argumentos.count == 4, let lado = Int(argumentos[3]), lado > 0 else {
    falhar("uso: rasterizar <entrada.svg> <saida.png> <lado>")
}
let (entrada, saida) = (argumentos[1], argumentos[2])

guard let imagem = NSImage(contentsOfFile: entrada) else {
    falhar("não foi possível ler \(entrada)")
}
guard let mapa = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: lado, pixelsHigh: lado,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
    falhar("não foi possível criar um bitmap de \(lado)x\(lado)")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: mapa)
NSGraphicsContext.current?.imageInterpolation = .high
imagem.draw(in: NSRect(x: 0, y: 0, width: lado, height: lado))
NSGraphicsContext.restoreGraphicsState()

guard let png = mapa.representation(using: .png, properties: [:]) else {
    falhar("não foi possível codificar \(saida) como PNG")
}
do {
    try png.write(to: URL(fileURLWithPath: saida))
} catch {
    falhar("não foi possível gravar \(saida): \(error.localizedDescription)")
}
