import os, io, re

bad = []
for root, _, files in os.walk('TayoRide'):
    for f in files:
        if not f.endswith('.swift'):
            continue
        p = os.path.join(root, f)
        s = io.open(p, encoding='utf-8').read()
        if 'ObservableObject' in s and 'import Combine' not in s and 'import SwiftUI' not in s:
            bad.append(('no-combine', p))
        if re.search(r'id:\s*\\\.offset', s):
            bad.append(('tuple-keypath', p))
        if 'NavigationView' in s:
            bad.append(('NavigationView', p))
print('\n'.join(f'{a} {b}' for a, b in bad) or 'clean')
