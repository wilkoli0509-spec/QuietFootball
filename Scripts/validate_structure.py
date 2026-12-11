#!/usr/bin/env python3
"""Static delivery checks only. This does not compile or type-check Swift."""
from pathlib import Path
import json
import re
import struct
import xml.etree.ElementTree as ET
root = Path(__file__).resolve().parents[1]
text = (root/'QuietFootball.xcodeproj/project.pbxproj').read_text()
# Read the OpenStep property-list subset emitted by our generator.
tokens = re.findall(r'//[^\n]*|"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,]+', text)
tokens = [t for t in tokens if not t.startswith('//')]
index = 0
def take(expected=None):
    global index
    token=tokens[index]; index += 1
    if expected is not None: assert token == expected, (token, expected)
    return json.loads(token) if token.startswith('"') else token
def value():
    if tokens[index]=='{':
        take('{'); result={}
        while tokens[index]!='}':
            key=take();take('=');result[key]=value();take(';')
        take('}');return result
    if tokens[index]=='(':
        take('(');result=[]
        while tokens[index]!=')':
            result.append(value())
            if tokens[index]==',':take(',')
        take(')');return result
    return take()
project=value(); assert index == len(tokens)
objects=project['objects']
assert project['rootObject'] in objects
for key in re.findall(r'\b[A-F0-9]{24}\b', text): assert key in objects, key
references={key: obj for key,obj in objects.items() if obj['isa']=='PBXFileReference'}
source_paths={obj['path'] for obj in references.values() if obj.get('lastKnownFileType')=='sourcecode.swift'}
actual={p.relative_to(root).as_posix() for p in (root/'iOS').rglob('*.swift')}
assert source_paths==actual, (source_paths-actual,actual-source_paths)
for path in source_paths: assert (root/path).is_file(), path
built=[]
for obj in objects.values():
    if obj['isa']=='PBXSourcesBuildPhase':
        built += [references[objects[item]['fileRef']]['path'] for item in obj['files']]
assert sorted(built)==sorted(actual)
assert len(built)==len(set(built))
assets=root/'iOS/Assets.xcassets/AppIcon.appiconset'
icon_data=(assets/'AppIcon.png').read_bytes()
assert icon_data[:8]==b'\x89PNG\r\n\x1a\n'
assert struct.unpack('>II',icon_data[16:24])==(1024,1024)
assert json.loads((assets/'Contents.json').read_text())['images'][0]['filename']=='AppIcon.png'
assert 'ASSETCATALOG_COMPILER_APPICON_NAME' in text
scheme=ET.parse(root/'QuietFootball.xcodeproj/xcshareddata/xcschemes/QuietFootball.xcscheme')
assert len(scheme.findall('.//TestableReference'))==2
for ref in scheme.findall('.//BuildableReference'): assert ref.attrib['BlueprintIdentifier'] in objects
all_swift='\n'.join(p.read_text() for p in root.rglob('*.swift'))
production_swift='\n'.join(p.read_text() for p in root.rglob('*.swift') if not {'Tests', 'UITests'}.intersection(p.relative_to(root).parts))
assert all(token not in production_swift for token in ['api-sports.io', 'api-football.com', 'x-apisports-key'])
assert '.iOS(.v17)' in (root/'Package.swift').read_text()
assert all_swift.count('#Preview(')==6
shell=(root/'iOS/Views/AppShell.swift').read_text()
phone_tabs = re.findall(r'\.tabItem\s*\{\s*Label\("([^"]+)"[^}]+\}\s*\.tag\(Page\.(\w+)\)', shell)
assert phone_tabs == [('比分', 'scores'), ('关注球队', 'following'), ('积分榜', 'standings'), ('更多', 'more')], phone_tabs
assert shell.count('.tabItem') == len(phone_tabs)
assert [obj for obj in objects.values() if obj['isa']=='PBXNativeTarget'].__len__()==3
core=(root/'Sources/FootballCore/Models.swift').read_text()
assert 'case premierLeague = 1, laLiga, bundesliga, serieA, ligue1' in core
assert 'case championsLeague = 6, chineseSuperLeague, chineseFACup' in core
assert 'Asia/Shanghai' in (root/'Sources/FootballCore/FootballDataProvider.swift').read_text()
tests=sum(len(re.findall(r'func test\w+\(', p.read_text())) for p in root.rglob('*Tests.swift'))
assert tests>=17, tests
print(f'PASS: PBX/Scheme references; {len(actual)} iOS sources; local Swift package; 4 top-level tabs; 8 competitions; no direct API-Football connection in production Swift; 6 Preview declarations; {tests} test declarations.')
print('NOT VERIFIED: Swift compilation, XCTest execution, Preview rendering, simulator behavior.')
