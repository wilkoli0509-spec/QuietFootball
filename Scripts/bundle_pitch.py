import json, sys
from pathlib import Path

root = Path(sys.argv[1])
files = sorted(root.glob("*.json"), key=lambda f: json.loads(f.read_bytes())["kickoffEpoch"], reverse=True)
if len(files) < 30:
    raise ValueError("Insufficient validated samples")

def bundle(name, value):
    if not value:
        return
    asset = Path(f'iOS/Assets.xcassets/{name}.dataset')
    asset.mkdir()
    (asset / 'value').write_text(value)
    (asset / 'Contents.json').write_text(json.dumps({
        'info': {'version': 1, 'author': 'xcode'},
        'data': [{'idiom': 'universal', 'filename': 'value'}]
    }))

for file in files[:140]:
    data = file.read_text()
    assert file.stem.isdecimal() and file.stem == str(json.loads(data)["matchID"])
    assert len(data.encode()) < 180_000
    bundle("PitchFixture" + file.stem, data)
print("REPORT bundled", min(len(files), 140))
