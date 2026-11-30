#!/usr/bin/env python3
"""Mockups fieles (PIL) de la sección de descarga en portada y de descargar.html.
Uso: python3 mockups_descarga.py "<tamano APK, ej. 56,6 MB>" <dir_salida>"""
import sys
from PIL import Image, ImageDraw, ImageFont

SIZE = sys.argv[1] if len(sys.argv) > 1 else "— MB"
OUT = sys.argv[2] if len(sys.argv) > 2 else "/tmp"
WEB = "/home/hatch/workspace/projects/onechat/web"

FD = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FB = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

def f(sz, bold=False):
    return ImageFont.truetype(FB if bold else FD, sz)

INK = (23, 35, 59); MUTED = (91, 107, 138); BG = (244, 247, 255)
TURQ = (0, 194, 168); BLUE = (79, 140, 255); DARK = (18, 18, 18)
CARD = (255, 255, 255)

def wrap(d, text, font, maxw):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=font) <= maxw:
            cur = t
        else:
            lines.append(cur); cur = w
    if cur: lines.append(cur)
    return lines

def para(d, xy, text, font, color, maxw, lh=1.35):
    x, y = xy
    for ln in wrap(d, text, font, maxw):
        d.text((x, y), ln, font=font, fill=color)
        y += int(font.size * lh)
    return y

def rr(d, box, r, **kw):
    d.rounded_rectangle(box, radius=r, **kw)

# ============ 1) Sección «Descarga la app» en la portada (ancho web) ============
W = 1120
img = Image.new("RGB", (W, 480), BG)
d = ImageDraw.Draw(img)
d.text((0, 8), "— Así se vería en la portada, justo bajo el encabezado principal —",
       font=f(19), fill=MUTED)
rr(d, (0, 60, W, 392), 26, fill=DARK)
logo = Image.open(f"{WEB}/assets/logo_onechat.jpg").convert("RGB").resize((76, 76))
img.paste(logo, (34, 96))
d.text((134, 92), "Descarga la app para Android", font=f(33, True), fill=(255, 255, 255))
para(d, (134, 140),
     "ONEchat como aplicación en tu celular: entra a las salas sin abrir el navegador. "
     "Descarga directa y gratuita, antes de su llegada a Play Store.",
     f(21), (201, 212, 239), 640)
rr(d, (134, 236, 400, 288), 26, fill=TURQ)
d.text((160, 250), "⬇ Descargar APK", font=f(21, True), fill=(255, 255, 255))
rr(d, (416, 236, 640, 288), 26, outline=(255, 255, 255), width=2)
d.text((446, 250), "Cómo instalarla", font=f(21), fill=(255, 255, 255))
para(d, (34, 306),
     "Solo Android por ahora: iPhone no permite instalar aplicaciones desde la web (en iOS seguiremos "
     "en el navegador y, más adelante, en App Store). La versión web sigue funcionando igual, sin instalar nada.",
     f(18), (147, 165, 204), W - 68)
img.save(f"{OUT}/mockup-seccion-portada.png")
print("ok seccion")

# ============ 2) Página descargar.html (vista móvil) ============
W2, H2 = 860, 2260
img = Image.new("RGB", (W2, H2), BG)
d = ImageDraw.Draw(img)
d.rectangle((0, 0, W2, 108), fill=CARD)
lg = Image.open(f"{WEB}/assets/logo_letras.png").convert("RGBA")
lg.thumbnail((300, 64))
img.paste(lg, (28, 24), lg)
rr(d, (600, 26, 832, 82), 26, fill=BLUE)
d.text((636, 40), "Entrar al chat", font=f(23, True), fill=(255, 255, 255))
y = 150
d.text((28, y), "ONEchat en tu celular 📱", font=f(38, True), fill=INK); y += 62
y = para(d, (28, y),
         "La aplicación oficial de ONEchat para Android, en descarga directa mientras preparamos "
         "su llegada a Play Store. Es la misma app que ya conoces: tus salas, tu nickname y tu "
         "cuenta funcionan igual.", f(24), MUTED, W2 - 56) + 26
rr(d, (28, y, W2 - 28, y + 560), 26, fill=CARD)
d.text((56, y + 28), "Descargar para Android", font=f(31, True), fill=INK)
d.text((56, y + 78), f"Versión 2026.11.28.1 · Tamaño: {SIZE} · Android 7 o superior · Gratis",
       font=f(21), fill=MUTED)
rr(d, (56, y + 122, 470, y + 196), 37, fill=TURQ)
d.text((96, y + 144), "⬇ Descargar la APK", font=f(26, True), fill=(255, 255, 255))
para(d, (56, y + 222),
     "Al ser una descarga directa (fuera de Play Store), Android te pedirá un permiso especial "
     "la primera vez. Es normal: sigue los 3 pasos de más abajo.", f(21), MUTED, 500)
qr = Image.open(f"{WEB}/assets/qr-descarga.png").convert("RGB").resize((240, 240))
img.paste(qr, (W2 - 300, y + 110))
para(d, (W2 - 310, y + 362),
     "¿Estás en el computador? Escanea este código con tu celular y la descarga parte sola.",
     f(18), MUTED, 260)
y += 600
d.text((28, y), "Instálala en 3 pasos", font=f(33, True), fill=INK); y += 56
steps = [
    ("Descarga la APK",
     "Toca el botón «Descargar la APK» desde el navegador de tu celular Android. El archivo onechat.apk se guardará en tus descargas."),
    ("Permite la instalación",
     "Al abrir el archivo, Android avisará que el navegador no tiene permiso para instalar aplicaciones. Toca Ajustes en ese mismo aviso y activa «Permitir de esta fuente»."),
    ("Instala y entra",
     "Vuelve atrás y toca Instalar. Al terminar, abre ONEchat desde tu pantalla de aplicaciones y entra con tu nickname de siempre."),
]
for i, (t, body) in enumerate(steps, 1):
    rr(d, (28, y, W2 - 28, y + 208), 20, fill=CARD)
    d.ellipse((56, y + 26, 106, y + 76), fill=TURQ)
    d.text((72, y + 36), str(i), font=f(26, True), fill=(255, 255, 255))
    d.text((124, y + 30), t, font=f(26, True), fill=INK)
    para(d, (124, y + 76), body, f(21), MUTED, W2 - 180)
    y += 232
rr(d, (28, y, W2 - 28, y + 300), 20, fill=(255, 248, 230), outline=(240, 212, 138), width=2)
d.text((56, y + 24), "🍎 ¿Y en iPhone?", font=f(27, True), fill=(107, 85, 16))
para(d, (56, y + 72),
     "Siendo honestos: iOS no permite instalar aplicaciones desde una página web, así que en "
     "iPhone no hay descarga como esta. Mientras tanto, ONEchat funciona completo en el navegador "
     "de tu iPhone — y puedes agregarlo a tu pantalla de inicio desde Safari. La versión para "
     "iPhone llegará por la vía oficial de Apple (TestFlight y App Store) más adelante.",
     f(22), (107, 85, 16), W2 - 112)
img = img.crop((0, 0, W2, y + 340))
img.save(f"{OUT}/mockup-pagina-descargar.png")
print("ok pagina")
