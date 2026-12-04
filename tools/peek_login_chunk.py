import io
import re

s = io.open('analysis/out/h5_login.js', encoding='utf-8', errors='replace').read()
print('size', len(s))
print(s)
