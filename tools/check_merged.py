import io
import os
import re

pat = re.compile(r'["\)\}]\s{2,}(public|private|internal|static|let|var|func|struct|class|import)\b')
for root, dirs, files in os.walk('TayoRide'):
    for f in files:
        if not f.endswith('.swift'):
            continue
        p = os.path.join(root, f)
        for i, line in enumerate(io.open(p, encoding='utf-8'), 1):
            if pat.search(line):
                print(f'{p}:{i}: {line.strip()[:120]}')
print('done')
