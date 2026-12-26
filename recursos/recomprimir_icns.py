"""Recomprime as imagens PNG de um .icns sem mudar nenhum pixel.

O iconutil grava os PNG com pouca compressão, mesmo quando os recebe bem
comprimidos. Por isso a troca é feita no .icns pronto.

Uso: python3 recomprimir_icns.py <arquivo.icns>
"""
import struct
import sys
import zlib
from pathlib import Path

ASSINATURA_PNG = b"\x89PNG\r\n\x1a\n"
CABECALHO = 8  # tipo e tamanho, com 4 bytes cada, no .icns e nos blocos do PNG
CRC = 4
COMPRESSAO_MAXIMA = 9


def separar_blocos(png):
    blocos = []
    posicao = len(ASSINATURA_PNG)
    while posicao < len(png):
        tamanho, tipo = struct.unpack_from(">I4s", png, posicao)
        inicio = posicao + CABECALHO
        blocos.append((tipo, png[inicio : inicio + tamanho]))
        posicao = inicio + tamanho + CRC
    return blocos


def montar_bloco(tipo, dados):
    tamanho = struct.pack(">I", len(dados))
    crc = struct.pack(">I", zlib.crc32(tipo + dados))
    return tamanho + tipo + dados + crc


def recomprimir_png(png):
    blocos = separar_blocos(png)
    comprimidos = b"".join(dados for tipo, dados in blocos if tipo == b"IDAT")
    imagem = zlib.compress(zlib.decompress(comprimidos), COMPRESSAO_MAXIMA)
    metadados = [
        (tipo, dados) for tipo, dados in blocos if tipo not in (b"IDAT", b"IEND")
    ]
    novos = [*metadados, (b"IDAT", imagem), (b"IEND", b"")]
    return ASSINATURA_PNG + b"".join(montar_bloco(*bloco) for bloco in novos)


def recomprimir_icns(icns):
    imagens = b""
    posicao = CABECALHO
    while posicao < len(icns):
        tipo, tamanho = struct.unpack_from(">4sI", icns, posicao)
        dados = icns[posicao + CABECALHO : posicao + tamanho]
        if dados.startswith(ASSINATURA_PNG):
            dados = recomprimir_png(dados)
        imagens += tipo + struct.pack(">I", CABECALHO + len(dados)) + dados
        posicao += tamanho
    return b"icns" + struct.pack(">I", CABECALHO + len(imagens)) + imagens


arquivo = Path(sys.argv[1])
arquivo.write_bytes(recomprimir_icns(arquivo.read_bytes()))
