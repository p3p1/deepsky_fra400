#!/usr/bin/env python3
"""Crea assets/cities.bin: tutte le località con almeno 1000 abitanti
(GeoNames, licenza CC BY 4.0), per stimare l'inquinamento luminoso sul
telefono senza rete e senza inviare la posizione a nessuno.

Formato: per ogni località 12 byte little-endian:
  float32 latitudine, float32 longitudine, uint32 popolazione.
"""
import io
import struct
import sys
import urllib.request
import zipfile

URL = 'https://download.geonames.org/export/dump/cities1000.zip'


def main():
    out = sys.argv[1]
    req = urllib.request.Request(URL, headers={'User-Agent': 'deepsky_fra400 (github.com/p3p1/deepsky_fra400)'})
    data = urllib.request.urlopen(req, timeout=300).read()
    zf = zipfile.ZipFile(io.BytesIO(data))
    rows = []
    with zf.open('cities1000.txt') as f:
        for line in io.TextIOWrapper(f, encoding='utf-8'):
            p = line.rstrip('\n').split('\t')
            try:
                lat, lon, pop = float(p[4]), float(p[5]), int(p[14] or 0)
            except (ValueError, IndexError):
                continue
            if pop >= 1000:
                rows.append((lat, lon, pop))
    rows.sort()
    with open(out, 'wb') as f:
        for lat, lon, pop in rows:
            f.write(struct.pack('<ffI', lat, lon, min(pop, 0xFFFFFFFF)))
    print(f'{len(rows)} località scritte in {out}')
    if len(rows) < 50000:
        sys.exit('Troppe poche località: qualcosa non va.')


if __name__ == '__main__':
    main()
