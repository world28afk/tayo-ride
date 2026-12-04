import io, os, sys

root = r'TayoRide'
targets = [
    r'Services\Storage\SessionStore.swift',
    r'Services\Storage\FuelStore.swift',
    r'Services\API\APIService.swift',
    r'Features\Home\HomeViewModel.swift',
    r'Features\Firmware\FirmwareViewModel.swift',
    r'Services\OTA\FirmwareDownloader.swift',
    r'Services\OTA\DashboardFlasher.swift',
    r'Services\OTA\WiFiOTAClient.swift',
    r'Services\BLE\BLEManager.swift',
    r'Features\Navigation\NavigationSession.swift',
]

for rel in targets:
    path = os.path.join(root, rel)
    text = io.open(path, encoding='utf-8').read()
    if 'import Combine' in text:
        print('skip', rel)
        continue
    if 'import Foundation' in text:
        text = text.replace('import Foundation', 'import Foundation\nimport Combine', 1)
    else:
        text = 'import Combine\n' + text
    io.open(path, 'w', encoding='utf-8', newline='\n').write(text)
    print('patched', rel)
