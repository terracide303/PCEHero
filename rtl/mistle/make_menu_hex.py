#!/usr/bin/env python3
"""make_menu_hex.py [pcehero.xml [pcehero_menu.hex]]: comments and white space out, gzip, one byte per line in hex (what sysctrl.v reads with $readmemh,
the same recipe as MiSTle-Dev/snescore: `gzip snes.xml; xxd -c1 -p`). Fails if the result does not fit sysctrl's 1024-byte ROM."""
import re, sys, gzip, io
src = sys.argv[1] if len(sys.argv) > 1 else "pcehero.xml"; out = sys.argv[2] if len(sys.argv) > 2 else "pcehero_menu.hex"
x = open(src, encoding="utf-8").read()
x = re.sub(r"<!--.*?-->", "", x, flags=re.S); x = re.sub(r">\s+<", "><", x).strip()
buf = io.BytesIO()
with gzip.GzipFile(fileobj=buf, mode="wb", mtime=0) as g: g.write(x.encode("utf-8"))
z = buf.getvalue()
assert len(z) <= 1024, "menu does not fit: %d bytes" % len(z)
open(out, "w").write("".join("%02x\n" % b for b in z))
assert gzip.decompress(z).decode() == x
print("%s: %d bytes of XML, %d gzipped, written to %s" % (src, len(x), len(z), out))
