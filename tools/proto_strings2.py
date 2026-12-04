import sys
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
keys = sys.argv[1:] or ['*BT', '*UL', '*PK', '*EC', '*OTA', '*MD', '*VR']
for k in keys:
    print('#' * 10, k)
    n = 0
    for l in lines:
        if k in l and len(l) < 400:
            print(repr(l))
            n += 1
            if n > 60:
                print('...')
                break
