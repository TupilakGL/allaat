import os, hashlib

def oid(name):
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()

I = {k: oid(k) for k in """
project mainGroup productsGroup appSyncGroup kbdSyncGroup
appTarget kbdTarget appProduct kbdProduct
projCfgList appCfgList kbdCfgList
projDebug projRelease appDebug appRelease kbdDebug kbdRelease
appSources appFrameworks appResources appEmbed
kbdSources kbdFrameworks kbdResources
kbdDep kbdProxy
pkgRef pkgProdApp pkgProdKbd pkgBuildFileApp pkgBuildFileKbd
pkgProdAppUI pkgProdKbdUI pkgBuildFileAppUI pkgBuildFileKbdUI
pkgProdAppEnt pkgProdKbdEnt pkgBuildFileAppEnt pkgBuildFileKbdEnt
dfaFile frqFile bgFile dfaBuild frqBuild bgBuild kbdEmbedBuild
storekitFile storekitBuild
""".split()}

BUNDLE_APP = "com.allaat.app"
BUNDLE_KBD = BUNDLE_APP + ".keyboard"

def cfg(oid_, name, settings):
    body = "\n".join(f"\t\t\t\t{k} = {v};" for k, v in settings)
    return f"""\t\t{oid_} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{body}
\t\t\t}};
\t\t\tname = {name};
\t\t}};"""

COMMON = [
    ("ALWAYS_SEARCH_USER_PATHS", "NO"),
    ("CLANG_ENABLE_MODULES", "YES"),
    ("CLANG_ENABLE_OBJC_ARC", "YES"),
    ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
    ("IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
    ("SDKROOT", "iphoneos"),
    ("SWIFT_VERSION", "6.0"),
    ("TARGETED_DEVICE_FAMILY", '"1,2"'),
    ("CODE_SIGN_STYLE", "Automatic"),
    ("DEVELOPMENT_TEAM", "FF36743JY3"),  # Kristian Kuluk Frederiksen (Personal Team)
    ("ENABLE_USER_SCRIPT_SANDBOXING", "YES"),
]
proj_debug = COMMON + [("SWIFT_OPTIMIZATION_LEVEL", '"-Onone"'),
                       ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"),
                       ("GCC_OPTIMIZATION_LEVEL", "0"),
                       ("ONLY_ACTIVE_ARCH", "YES"),
                       ("DEBUG_INFORMATION_FORMAT", "dwarf")]
proj_release = COMMON + [("SWIFT_OPTIMIZATION_LEVEL", '"-O"'),
                         ("SWIFT_COMPILATION_MODE", "wholemodule"),
                         ("GCC_OPTIMIZATION_LEVEL", "s"),
                         ("DEBUG_INFORMATION_FORMAT", '"dwarf-with-dsym"'),
                         ("VALIDATE_PRODUCT", "YES")]

app_settings = [
    ("PRODUCT_BUNDLE_IDENTIFIER", BUNDLE_APP),
    ("PRODUCT_NAME", '"$(TARGET_NAME)"'),
    ("INFOPLIST_FILE", "Support/App-Info.plist"),
    ("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"),
    ("INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad",
     '"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"'),
    ("INFOPLIST_KEY_CFBundleDisplayName", "Allaat"),
    ("INFOPLIST_KEY_UIApplicationSceneManifest_Generation", "YES"),
    ("INFOPLIST_KEY_UILaunchScreen_Generation", "YES"),
    ("INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone",
     '"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"'),
    ("GENERATE_INFOPLIST_FILE", "YES"),
    ("CURRENT_PROJECT_VERSION", "29"),
    ("MARKETING_VERSION", "1.0"),
    ("SWIFT_EMIT_LOC_STRINGS", "YES"),
    ("CODE_SIGN_ENTITLEMENTS", "Support/App.entitlements"),
]
kbd_settings = [
    ("PRODUCT_BUNDLE_IDENTIFIER", BUNDLE_KBD),
    ("PRODUCT_NAME", '"$(TARGET_NAME)"'),
    ("INFOPLIST_FILE", "Support/Keyboard-Info.plist"),
    ("GENERATE_INFOPLIST_FILE", "YES"),
    ("CURRENT_PROJECT_VERSION", "29"),
    ("MARKETING_VERSION", "1.0"),
    ("SKIP_INSTALL", "YES"),
    ("SWIFT_EMIT_LOC_STRINGS", "YES"),
    ("CODE_SIGN_ENTITLEMENTS", "Support/Keyboard.entitlements"),
]

out = []
A = out.append
A("// !$*UTF8*$!")
A("{")
A("\tarchiveVersion = 1;")
A("\tclasses = {\n\t};")
A("\tobjectVersion = 77;")
A("\tobjects = {")

# --- build files
A("\n/* Begin PBXBuildFile section */")
A(f"\t\t{I['dfaBuild']} /* kal.dfa in Resources */ = {{isa = PBXBuildFile; fileRef = {I['dfaFile']} /* kal.dfa */; }};")
A(f"\t\t{I['frqBuild']} /* kal.frq in Resources */ = {{isa = PBXBuildFile; fileRef = {I['frqFile']} /* kal.frq */; }};")
A(f"\t\t{I['bgBuild']} /* kal.bg in Resources */ = {{isa = PBXBuildFile; fileRef = {I['bgFile']} /* kal.bg */; }};")
A(f"\t\t{I['storekitBuild']} /* Kukkuniiaat.storekit in Resources */ = {{isa = PBXBuildFile; fileRef = {I['storekitFile']} /* Kukkuniiaat.storekit */; }};")
A(f"\t\t{I['pkgBuildFileApp']} /* KalaallisutEngine in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdApp']} /* KalaallisutEngine */; }};")
A(f"\t\t{I['pkgBuildFileKbd']} /* KalaallisutEngine in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdKbd']} /* KalaallisutEngine */; }};")
A(f"\t\t{I['pkgBuildFileAppUI']} /* KeyboardUI in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdAppUI']} /* KeyboardUI */; }};")
A(f"\t\t{I['pkgBuildFileKbdUI']} /* KeyboardUI in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdKbdUI']} /* KeyboardUI */; }};")
A(f"\t\t{I['pkgBuildFileAppEnt']} /* Entitlement in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdAppEnt']} /* Entitlement */; }};")
A(f"\t\t{I['pkgBuildFileKbdEnt']} /* Entitlement in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgProdKbdEnt']} /* Entitlement */; }};")
A(f"\t\t{I['kbdEmbedBuild']} /* KukkuniiaatKeyboard.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {I['kbdProduct']} /* KukkuniiaatKeyboard.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")
A("/* End PBXBuildFile section */")

# --- container proxy
A("\n/* Begin PBXContainerItemProxy section */")
A(f"""\t\t{I['kbdProxy']} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {I['project']} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {I['kbdTarget']};
\t\t\tremoteInfo = KukkuniiaatKeyboard;
\t\t}};""")
A("/* End PBXContainerItemProxy section */")

# --- copy files (embed extension)
A("\n/* Begin PBXCopyFilesBuildPhase section */")
A(f"""\t\t{I['appEmbed']} /* Embed Foundation Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{I['kbdEmbedBuild']} /* KukkuniiaatKeyboard.appex in Embed Foundation Extensions */,
\t\t\t);
\t\t\tname = "Embed Foundation Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
A("/* End PBXCopyFilesBuildPhase section */")

# --- file references
A("\n/* Begin PBXFileReference section */")
A(f"\t\t{I['appProduct']} /* Kukkuniiaat.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Kukkuniiaat.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
A(f"\t\t{I['kbdProduct']} /* KukkuniiaatKeyboard.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = KukkuniiaatKeyboard.appex; sourceTree = BUILT_PRODUCTS_DIR; }};")
A(f"\t\t{I['dfaFile']} /* kal.dfa */ = {{isa = PBXFileReference; lastKnownFileType = file; name = kal.dfa; path = ../build/kal.dfa; sourceTree = \"<group>\"; }};")
A(f"\t\t{I['frqFile']} /* kal.frq */ = {{isa = PBXFileReference; lastKnownFileType = file; name = kal.frq; path = ../build/kal.frq; sourceTree = \"<group>\"; }};")
A(f"\t\t{I['bgFile']} /* kal.bg */ = {{isa = PBXFileReference; lastKnownFileType = file; name = kal.bg; path = ../build/kal.bg; sourceTree = \"<group>\"; }};")
A(f"\t\t{I['storekitFile']} /* Kukkuniiaat.storekit */ = {{isa = PBXFileReference; lastKnownFileType = text.json; name = Kukkuniiaat.storekit; path = Support/Kukkuniiaat.storekit; sourceTree = \"<group>\"; }};")
A("/* End PBXFileReference section */")

# --- synchronized folders (Xcode 16+: no need to list every source file)
A("\n/* Begin PBXFileSystemSynchronizedRootGroup section */")
A(f"\t\t{I['appSyncGroup']} /* App */ = {{isa = PBXFileSystemSynchronizedRootGroup; exceptions = (); path = App; sourceTree = \"<group>\"; }};")
A(f"\t\t{I['kbdSyncGroup']} /* Keyboard */ = {{isa = PBXFileSystemSynchronizedRootGroup; exceptions = (); path = Keyboard; sourceTree = \"<group>\"; }};")
A("/* End PBXFileSystemSynchronizedRootGroup section */")

# --- frameworks phases
A("\n/* Begin PBXFrameworksBuildPhase section */")
for t, bf, bfui, bfent in ((I['appFrameworks'], I['pkgBuildFileApp'], I['pkgBuildFileAppUI'], I['pkgBuildFileAppEnt']),
                           (I['kbdFrameworks'], I['pkgBuildFileKbd'], I['pkgBuildFileKbdUI'], I['pkgBuildFileKbdEnt'])):
    A(f"""\t\t{t} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{bf} /* KalaallisutEngine in Frameworks */,
\t\t\t\t{bfui} /* KeyboardUI in Frameworks */,
\t\t\t\t{bfent} /* Entitlement in Frameworks */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
A("/* End PBXFrameworksBuildPhase section */")

# --- groups
A("\n/* Begin PBXGroup section */")
A(f"""\t\t{I['mainGroup']} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['appSyncGroup']} /* App */,
\t\t\t\t{I['kbdSyncGroup']} /* Keyboard */,
\t\t\t\t{I['dfaFile']} /* kal.dfa */,
\t\t\t\t{I['frqFile']} /* kal.frq */,
\t\t\t\t{I['bgFile']} /* kal.bg */,
\t\t\t\t{I['storekitFile']} /* Kukkuniiaat.storekit */,
\t\t\t\t{I['productsGroup']} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};""")
A(f"""\t\t{I['productsGroup']} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['appProduct']} /* Kukkuniiaat.app */,
\t\t\t\t{I['kbdProduct']} /* KukkuniiaatKeyboard.appex */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};""")
A("/* End PBXGroup section */")

# --- targets
A("\n/* Begin PBXNativeTarget section */")
A(f"""\t\t{I['appTarget']} /* Kukkuniiaat */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['appCfgList']} /* Build configuration list for PBXNativeTarget "Kukkuniiaat" */;
\t\t\tbuildPhases = (
\t\t\t\t{I['appSources']} /* Sources */,
\t\t\t\t{I['appFrameworks']} /* Frameworks */,
\t\t\t\t{I['appResources']} /* Resources */,
\t\t\t\t{I['appEmbed']} /* Embed Foundation Extensions */,
\t\t\t);
\t\t\tbuildRules = ();
\t\t\tdependencies = (
\t\t\t\t{I['kbdDep']} /* PBXTargetDependency */,
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['appSyncGroup']} /* App */,
\t\t\t);
\t\t\tname = Kukkuniiaat;
\t\t\tpackageProductDependencies = (
\t\t\t\t{I['pkgProdApp']} /* KalaallisutEngine */,
\t\t\t\t{I['pkgProdAppUI']} /* KeyboardUI */,
\t\t\t\t{I['pkgProdAppEnt']} /* Entitlement */,
\t\t\t);
\t\t\tproductName = Kukkuniiaat;
\t\t\tproductReference = {I['appProduct']} /* Kukkuniiaat.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};""")
A(f"""\t\t{I['kbdTarget']} /* KukkuniiaatKeyboard */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['kbdCfgList']} /* Build configuration list for PBXNativeTarget "KukkuniiaatKeyboard" */;
\t\t\tbuildPhases = (
\t\t\t\t{I['kbdSources']} /* Sources */,
\t\t\t\t{I['kbdFrameworks']} /* Frameworks */,
\t\t\t\t{I['kbdResources']} /* Resources */,
\t\t\t);
\t\t\tbuildRules = ();
\t\t\tdependencies = ();
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['kbdSyncGroup']} /* Keyboard */,
\t\t\t);
\t\t\tname = KukkuniiaatKeyboard;
\t\t\tpackageProductDependencies = (
\t\t\t\t{I['pkgProdKbd']} /* KalaallisutEngine */,
\t\t\t\t{I['pkgProdKbdUI']} /* KeyboardUI */,
\t\t\t\t{I['pkgProdKbdEnt']} /* Entitlement */,
\t\t\t);
\t\t\tproductName = KukkuniiaatKeyboard;
\t\t\tproductReference = {I['kbdProduct']} /* KukkuniiaatKeyboard.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};""")
A("/* End PBXNativeTarget section */")

# --- project
A("\n/* Begin PBXProject section */")
A(f"""\t\t{I['project']} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 2700;
\t\t\t\tLastUpgradeCheck = 2700;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{I['appTarget']} = {{ CreatedOnToolsVersion = 27.0; }};
\t\t\t\t\t{I['kbdTarget']} = {{ CreatedOnToolsVersion = 27.0; }};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {I['projCfgList']} /* Build configuration list for PBXProject "Kukkuniiaat" */;
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tkl,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {I['mainGroup']};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpackageReferences = (
\t\t\t\t{I['pkgRef']} /* XCLocalSwiftPackageReference "../KalaallisutEngine" */,
\t\t\t);
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {I['productsGroup']} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{I['appTarget']} /* Kukkuniiaat */,
\t\t\t\t{I['kbdTarget']} /* KukkuniiaatKeyboard */,
\t\t\t);
\t\t}};""")
A("/* End PBXProject section */")

# --- resources
A("\n/* Begin PBXResourcesBuildPhase section */")
A(f"""\t\t{I['appResources']} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{I['storekitBuild']} /* Kukkuniiaat.storekit in Resources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
A(f"""\t\t{I['kbdResources']} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{I['dfaBuild']} /* kal.dfa in Resources */,
\t\t\t\t{I['frqBuild']} /* kal.frq in Resources */,
\t\t\t\t{I['bgBuild']} /* kal.bg in Resources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
A("/* End PBXResourcesBuildPhase section */")

# --- sources
A("\n/* Begin PBXSourcesBuildPhase section */")
for t in (I['appSources'], I['kbdSources']):
    A(f"""\t\t{t} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ();
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
A("/* End PBXSourcesBuildPhase section */")

# --- dependency
A("\n/* Begin PBXTargetDependency section */")
A(f"""\t\t{I['kbdDep']} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {I['kbdTarget']} /* KukkuniiaatKeyboard */;
\t\t\ttargetProxy = {I['kbdProxy']} /* PBXContainerItemProxy */;
\t\t}};""")
A("/* End PBXTargetDependency section */")

# --- build configurations
A("\n/* Begin XCBuildConfiguration section */")
A(cfg(I['projDebug'], "Debug", proj_debug))
A(cfg(I['projRelease'], "Release", proj_release))
A(cfg(I['appDebug'], "Debug", app_settings))
A(cfg(I['appRelease'], "Release", app_settings))
A(cfg(I['kbdDebug'], "Debug", kbd_settings))
A(cfg(I['kbdRelease'], "Release", kbd_settings))
A("/* End XCBuildConfiguration section */")

A("\n/* Begin XCConfigurationList section */")
for lid, name, d, r in ((I['projCfgList'], 'PBXProject "Kukkuniiaat"', I['projDebug'], I['projRelease']),
                        (I['appCfgList'], 'PBXNativeTarget "Kukkuniiaat"', I['appDebug'], I['appRelease']),
                        (I['kbdCfgList'], 'PBXNativeTarget "KukkuniiaatKeyboard"', I['kbdDebug'], I['kbdRelease'])):
    A(f"""\t\t{lid} /* Build configuration list for {name} */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{d} /* Debug */,
\t\t\t\t{r} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};""")
A("/* End XCConfigurationList section */")

A("\n/* Begin XCLocalSwiftPackageReference section */")
A(f"""\t\t{I['pkgRef']} /* XCLocalSwiftPackageReference "../KalaallisutEngine" */ = {{
\t\t\tisa = XCLocalSwiftPackageReference;
\t\t\trelativePath = ../KalaallisutEngine;
\t\t}};""")
A("/* End XCLocalSwiftPackageReference section */")

A("\n/* Begin XCSwiftPackageProductDependency section */")
for pid, prod in ((I['pkgProdApp'], "KalaallisutEngine"), (I['pkgProdKbd'], "KalaallisutEngine"),
                  (I['pkgProdAppUI'], "KeyboardUI"), (I['pkgProdKbdUI'], "KeyboardUI"),
                  (I['pkgProdAppEnt'], "Entitlement"), (I['pkgProdKbdEnt'], "Entitlement")):
    A(f"""\t\t{pid} /* {prod} */ = {{
\t\t\tisa = XCSwiftPackageProductDependency;
\t\t\tproductName = {prod};
\t\t}};""")
A("/* End XCSwiftPackageProductDependency section */")

A("\t};")
A(f"\trootObject = {I['project']} /* Project object */;")
A("}")

os.makedirs("ios/Kukkuniiaat.xcodeproj", exist_ok=True)
open("ios/Kukkuniiaat.xcodeproj/project.pbxproj", "w").write("\n".join(out) + "\n")
print("project.pbxproj written")

# ---- shared schemes ----
SCHEMES = "ios/Kukkuniiaat.xcodeproj/xcshareddata/xcschemes"
os.makedirs(SCHEMES, exist_ok=True)

def buildable(tid, name, product, is_ext):
    ftype = "wrapper.app-extension" if is_ext else "wrapper.application"
    return (f'<BuildableReference BuildableIdentifier="primary" '
            f'BlueprintIdentifier="{tid}" BuildableName="{product}" '
            f'BlueprintName="{name}" ReferencedContainer="container:Kukkuniiaat.xcodeproj">'
            f'</BuildableReference>')

def scheme(tid, name, product, is_ext, launch_tid=None, launch_name=None, launch_product=None, storekit=None):
    br = buildable(tid, name, product, is_ext)
    run_br = br if launch_tid is None else buildable(launch_tid, launch_name, launch_product, False)
    sk = f'''
      <StoreKitConfigurationFileReference
         identifier = "{storekit}">
      </StoreKitConfigurationFileReference>''' if storekit else ""
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            {br}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
      <Testables></Testables>
   </TestAction>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">{sk}
      <BuildableProductRunnable runnableDebuggingMode="0">
         {run_br}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {run_br}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"></ArchiveAction>
</Scheme>
'''

open(f"{SCHEMES}/Kukkuniiaat.xcscheme", "w").write(
    scheme(I['appTarget'], "Kukkuniiaat", "Kukkuniiaat.app", False,
           storekit="../../Support/Kukkuniiaat.storekit"))
open(f"{SCHEMES}/KukkuniiaatKeyboard.xcscheme", "w").write(
    scheme(I['kbdTarget'], "KukkuniiaatKeyboard", "KukkuniiaatKeyboard.appex", True,
           launch_tid=I['appTarget'], launch_name="Kukkuniiaat", launch_product="Kukkuniiaat.app"))
print("schemes written")
