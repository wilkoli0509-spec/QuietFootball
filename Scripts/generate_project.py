#!/usr/bin/env python3
"""Generate a deterministic Xcode project with no third-party build dependencies."""
from pathlib import Path
import hashlib
import json
root = Path(__file__).resolve().parents[1]
objects = {}
def uid(value): return hashlib.sha256(value.encode()).hexdigest()[:24].upper()
def quoted(value): return json.dumps(str(value), ensure_ascii=False)
def rawlist(values): return '(' + ', '.join(values) + (',' if values else '') + ')'
def add(name, body):
    key = uid(name)
    objects[key] = body
    return key
app_sources = sorted(p.relative_to(root).as_posix() for p in (root/'iOS').rglob('*.swift') if 'Tests' not in p.parts and 'UITests' not in p.parts)
test_sources = ['iOS/Tests/ViewModelTests.swift']
file_refs = []
def source_phase(label, paths):
    builds=[]
    for path in paths:
        ref=add(path, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quoted(path)}; sourceTree = SOURCE_ROOT;')
        file_refs.append(ref)
        builds.append(add('build:'+path, f'isa = PBXBuildFile; fileRef = {ref};'))
    return add(label, f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {rawlist(builds)}; runOnlyForDeploymentPostprocessing = 0;')
app_src = source_phase('app-sources', app_sources)
test_src = source_phase('test-sources', test_sources)
ui_src = source_phase('ui-sources', ['iOS/UITests/NativeAcceptanceTests.swift'])
package = add('local-package', 'isa = XCLocalSwiftPackageReference; relativePath = .;')
product = add('core-product', f'isa = XCSwiftPackageProductDependency; package = {package}; productName = FootballCore;')
product_test = add('core-test-product', f'isa = XCSwiftPackageProductDependency; package = {package}; productName = FootballCore;')
core_link = add('link-core', f'isa = PBXBuildFile; productRef = {product};')
core_test_link = add('link-core-test', f'isa = PBXBuildFile; productRef = {product_test};')
def frameworks(name, links): return add(name, f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = {rawlist(links)}; runOnlyForDeploymentPostprocessing = 0;')
app_fw = frameworks('app-frameworks', [core_link])
test_fw = frameworks('test-frameworks', [core_test_link])
ui_fw = frameworks('ui-frameworks', [])
assets_path = 'iOS/Assets.xcassets'
assets_ref = add(assets_path, f'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = {quoted(assets_path)}; sourceTree = SOURCE_ROOT;')
assets_build = add('build:'+assets_path, f'isa = PBXBuildFile; fileRef = {assets_ref};')
privacy_path = 'iOS/PrivacyInfo.xcprivacy'
privacy_ref = add(privacy_path, f'isa = PBXFileReference; lastKnownFileType = text.xml; path = {quoted(privacy_path)}; sourceTree = SOURCE_ROOT;')
privacy_build = add('build:'+privacy_path, f'isa = PBXBuildFile; fileRef = {privacy_ref};')
resources = add('resources', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({assets_build},{privacy_build},); runOnlyForDeploymentPostprocessing = 0;')
app_product = add('app-product', 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = QuietFootball.app; sourceTree = BUILT_PRODUCTS_DIR;')
test_product = add('test-product', 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = QuietFootballTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
ui_product = add('ui-product', 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = QuietFootballUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
products = add('products-group', f'isa = PBXGroup; children = {rawlist([app_product,test_product,ui_product])}; name = Products; sourceTree = "<group>";')
main_group = add('main-group', f'isa = PBXGroup; children = {rawlist(file_refs+[assets_ref,privacy_ref,products])}; sourceTree = "<group>";')
def configurations(label, settings):
    ids=[]
    for config in ['Debug','Release']:
        combined=dict(settings)
        if label=='project':
            combined.update({'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if config=='Debug' else '-O', 'DEBUG_INFORMATION_FORMAT':'dwarf' if config=='Debug' else 'dwarf-with-dsym'})
            # Match SwiftPM's active simulator architecture during Debug builds.
            # Release retains the default full architecture set for distribution.
            if config=='Debug': combined.update({'ENABLE_TESTABILITY':'YES', 'SWIFT_ACTIVE_COMPILATION_CONDITIONS':'DEBUG', 'ONLY_ACTIVE_ARCH':'YES'})
        content=' '.join(f'{k} = {quoted(v)};' for k,v in combined.items())
        ids.append(add(label+config, f'isa = XCBuildConfiguration; buildSettings = {{ {content} }}; name = {config};'))
    return add(label+'config-list', f'isa = XCConfigurationList; buildConfigurations = {rawlist(ids)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
project_cfg = configurations('project', {'SDKROOT':'iphoneos','IPHONEOS_DEPLOYMENT_TARGET':'17.0', 'SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','SWIFT_STRICT_CONCURRENCY':'complete'})
app_cfg = configurations('app', {'PRODUCT_NAME':'$(TARGET_NAME)','PRODUCT_BUNDLE_IDENTIFIER':'com.example.quietfootball','GENERATE_INFOPLIST_FILE':'YES','INFOPLIST_KEY_CFBundleDisplayName':'静球','INFOPLIST_KEY_LSApplicationCategoryType':'public.app-category.sports','INFOPLIST_KEY_UILaunchScreen_Generation':'YES','INFOPLIST_KEY_UIApplicationSceneManifest_Generation':'YES','INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents':'YES','INFOPLIST_KEY_UISupportedInterfaceOrientations':'UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight UIInterfaceOrientationPortraitUpsideDown','TARGETED_DEVICE_FAMILY':'1,2','MARKETING_VERSION':'0.1.1','CURRENT_PROJECT_VERSION':'1','ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon','CODE_SIGN_STYLE':'Automatic','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator','SUPPORTS_MACCATALYST':'NO'})
test_cfg = configurations('tests', {'PRODUCT_NAME':'$(TARGET_NAME)','PRODUCT_BUNDLE_IDENTIFIER':'com.example.quietfootball.tests','GENERATE_INFOPLIST_FILE':'YES','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/QuietFootball.app/QuietFootball','BUNDLE_LOADER':'$(TEST_HOST)','TARGETED_DEVICE_FAMILY':'1,2','CODE_SIGN_STYLE':'Automatic'})
ui_cfg = configurations('ui-tests', {'PRODUCT_NAME':'$(TARGET_NAME)','PRODUCT_BUNDLE_IDENTIFIER':'com.example.quietfootball.uitests','GENERATE_INFOPLIST_FILE':'YES','TEST_TARGET_NAME':'QuietFootball','TARGETED_DEVICE_FAMILY':'1,2','CODE_SIGN_STYLE':'Automatic'})
app_target = add('app-target', f'isa = PBXNativeTarget; buildConfigurationList = {app_cfg}; buildPhases = {rawlist([app_src,app_fw,resources])}; buildRules = (); dependencies = (); name = QuietFootball; packageProductDependencies = ({product},); productName = QuietFootball; productReference = {app_product}; productType = "com.apple.product-type.application";')
proxy = add('app-proxy', f'isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {app_target}; remoteInfo = QuietFootball;')
dependency = add('app-test-dependency', f'isa = PBXTargetDependency; target = {app_target}; targetProxy = {proxy};')
test_target = add('test-target', f'isa = PBXNativeTarget; buildConfigurationList = {test_cfg}; buildPhases = {rawlist([test_src,test_fw])}; buildRules = (); dependencies = ({dependency},); name = QuietFootballTests; packageProductDependencies = ({product_test},); productName = QuietFootballTests; productReference = {test_product}; productType = "com.apple.product-type.bundle.unit-test";')
ui_target = add('ui-target', f'isa = PBXNativeTarget; buildConfigurationList = {ui_cfg}; buildPhases = {rawlist([ui_src,ui_fw])}; buildRules = (); dependencies = ({dependency},); name = QuietFootballUITests; productName = QuietFootballUITests; productReference = {ui_product}; productType = \"com.apple.product-type.bundle.ui-testing\";')
project = add('project', f'isa = PBXProject; attributes = {{ LastUpgradeCheck = 1500; TargetAttributes = {{ {app_target} = {{ CreatedOnToolsVersion = 15.0; }}; {test_target} = {{ CreatedOnToolsVersion = 15.0; TestTargetID = {app_target}; }}; }}; }}; buildConfigurationList = {project_cfg}; compatibilityVersion = "Xcode 14.0"; developmentRegion = "zh-Hans"; hasScannedForEncodings = 0; knownRegions = ("zh-Hans", Base,); mainGroup = {main_group}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; packageReferences = ({package},); targets = ({app_target}, {test_target}, {ui_target},);')
project_dir = root/'QuietFootball.xcodeproj'; project_dir.mkdir(exist_ok=True)
text = '// !$*UTF8*$!\n{\n archiveVersion = 1;\n classes = {};\n objectVersion = 56;\n objects = {\n'
text += '\n'.join(f'  {key} = {{ {body} }};' for key, body in objects.items())
text += f'\n }};\n rootObject = {project};\n}}\n'
(project_dir/'project.pbxproj').write_text(text)
scheme_dir = project_dir/'xcshareddata/xcschemes'; scheme_dir.mkdir(parents=True, exist_ok=True)
def ref(target,name,product): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{product}" BlueprintName="{name}" ReferencedContainer="container:QuietFootball.xcodeproj"/>'
app_ref=ref(app_target,'QuietFootball','QuietFootball.app'); test_ref=ref(test_target,'QuietFootballTests','QuietFootballTests.xctest')
ui_ref=ref(ui_target,'QuietFootballUITests','QuietFootballUITests.xctest')
(scheme_dir/'QuietFootball.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1500" version="1.3">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
  <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{app_ref}</BuildActionEntry>
  <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{test_ref}</BuildActionEntry>
  <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{ui_ref}</BuildActionEntry>
 </BuildActionEntries></BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{test_ref}</TestableReference><TestableReference skipped="NO">{ui_ref}</TestableReference></Testables></TestAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(f'Generated {len(app_sources)} app sources, {len(test_sources)} unit-test source and 1 UI-test source.')
