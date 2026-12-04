import os, re, sys, io

def strip_code(src: str) -> str:
    out = []
    i = 0
    n = len(src)
    while i < n:
        c = src[i]
        if c == '/' and i + 1 < n and src[i+1] == '/':
            while i < n and src[i] != '\n':
                i += 1
        elif c == '/' and i + 1 < n and src[i+1] == '*':
            i += 2
            depth = 1
            while i < n and depth:
                if src[i] == '/' and i + 1 < n and src[i+1] == '*':
                    depth += 1; i += 2
                elif src[i] == '*' and i + 1 < n and src[i+1] == '/':
                    depth -= 1; i += 2
                else:
                    i += 1
        elif c == '"':
            i += 1
            while i < n:
                if src[i] == '\\':
                    i += 2
                elif src[i] == '"':
                    i += 1
                    break
                elif src[i] == '\n':
                    break
                else:
                    i += 1
            out.append('""')
        else:
            out.append(c)
            i += 1
    return ''.join(out)

problems = 0
for root, dirs, files in os.walk('TayoRide'):
    for f in files:
        if not f.endswith('.swift'):
            continue
        p = os.path.join(root, f)
        src = io.open(p, encoding='utf-8').read()
        code = strip_code(src)
        pairs = {'{': '}', '(': ')', '[': ']'}
        stack = []
        line = 1
        bad = None
        for ch in code:
            if ch == '\n':
                line += 1
            elif ch in pairs:
                stack.append((ch, line))
            elif ch in pairs.values():
                if not stack:
                    bad = f'unexpected {ch} at line {line}'
                    break
                op, ln = stack.pop()
                if pairs[op] != ch:
                    bad = f'mismatch {op} (line {ln}) vs {ch} (line {line})'
                    break
        if bad is None and stack:
            bad = f'unclosed {stack[-1][0]} at line {stack[-1][1]}'
        if bad:
            problems += 1
            print(f'{p}: {bad}')

print('files checked, problems =', problems)
