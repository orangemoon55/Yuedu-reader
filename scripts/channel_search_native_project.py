#!/usr/bin/env python3
"""Generate a dependency-free app-hosted XCTest Xcode project (stdlib only).

XML property lists are used deliberately: Xcode accepts this pbxproj format and
Linux can independently parse the entire project object graph with plistlib.
Only the actual field, actual XCTest file and minimal UIApplication source are
copied; no SwiftPM test runner, source rewriting, package downloads or stubs.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import xml.etree.ElementTree as ET

PROJECT_NAME = "ChannelSearchNativeHarness"
PROJECT_FILE = PROJECT_NAME + ".xcodeproj"
HOST_NAME = "ChannelSearchNativeHost"
HOST_ID = "org.readcc.ChannelSearchNativeHost"
MODULE_NAME = "IDJNativeUI"
TEST_TARGET = "ChannelPanelSearchEditingTests"
HARNESS_KIND = "APP_HOSTED_UIKIT_XCTEST"
FIELD_REL = "Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/ChannelPanelSearchField.swift"
TEST_REL = "Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift"
HOST_REL = "scripts/fixtures/ChannelSearchNativeHost.swift"
GENERATOR_REL = "scripts/channel_search_native_project.py"
HOST_MARKER = "CHANNEL_SEARCH_NATIVE_HOST_LAUNCHED: " + HOST_ID
TEST_HOST = "$(BUILT_PRODUCTS_DIR)/" + HOST_NAME + ".app/" + HOST_NAME


def oid(label: str) -> str:
    return hashlib.sha256(label.encode()).hexdigest()[:24].upper()


def project() -> dict:
    objects = {}
    def add(label, isa, **values):
        key = oid(label)
        if key in objects:
            raise ValueError("duplicate project object " + label)
        objects[key] = dict(isa=isa, **values)
        return key
    def ref(label, path, kind, tree="<group>"):
        return add(label, "PBXFileReference", lastKnownFileType=kind, path=path, sourceTree=tree)
    field = ref("field", "Sources/ChannelPanelSearchField.swift", "sourcecode.swift")
    host = ref("host", "Host/ChannelSearchNativeHost.swift", "sourcecode.swift")
    test = ref("test", "Tests/ChannelPanelSearchEditingTests.swift", "sourcecode.swift")
    products = {}
    for name, ext, kind in ((MODULE_NAME, "framework", "wrapper.framework"),
                            (HOST_NAME, "app", "wrapper.application"),
                            (TEST_TARGET, "xctest", "wrapper.cfbundle")):
        products[name] = add(name + ".product", "PBXFileReference", explicitFileType=kind,
                             includeInIndex="0", path=name + "." + ext, sourceTree="BUILT_PRODUCTS_DIR")
    product_group = add("products", "PBXGroup", children=list(products.values()), name="Products", sourceTree="<group>")
    main_group = add("main", "PBXGroup", children=[field, host, test, product_group], sourceTree="<group>")
    def build(label, file, **extra):
        return add(label, "PBXBuildFile", fileRef=file, **extra)
    def phase(label, isa, files, **extra):
        return add(label, isa, buildActionMask="2147483647", files=files,
                   runOnlyForDeploymentPostprocessing="0", **extra)
    def configs(label, settings):
        configs = []
        for name in ("Debug", "Release"):
            configs.append(add(label + "." + name, "XCBuildConfiguration", name=name,
                               buildSettings=dict(settings)))
        return add(label + ".configs", "XCConfigurationList", buildConfigurations=configs,
                   defaultConfigurationIsVisible="0", defaultConfigurationName="Debug")
    common = dict(SDKROOT="iphoneos", SUPPORTED_PLATFORMS="iphoneos iphonesimulator",
                  IPHONEOS_DEPLOYMENT_TARGET="17.0", SWIFT_VERSION="5.0",
                  CLANG_ENABLE_MODULES="YES", SWIFT_OPTIMIZATION_LEVEL="-Onone",
                  ENABLE_TESTABILITY="YES", CODE_SIGNING_ALLOWED="NO",
                  CODE_SIGNING_REQUIRED="NO", CODE_SIGN_IDENTITY="", DEVELOPMENT_TEAM="",
                  TARGETED_DEVICE_FAMILY="1", ONLY_ACTIVE_ARCH="YES")
    project_configs = configs("project", common)
    def dependency(owner, target):
        proxy = add(owner + ".proxy." + target, "PBXContainerItemProxy", containerPortal=oid("project"),
                    proxyType="1", remoteGlobalIDString=oid(target), remoteInfo=target)
        return add(owner + ".depends." + target, "PBXTargetDependency", target=oid(target), targetProxy=proxy)
    for name, file, product_type in ((MODULE_NAME, field, "framework"),
                                    (HOST_NAME, host, "application"),
                                    (TEST_TARGET, test, "bundle.unit-test")):
        sources = phase(name + ".sources", "PBXSourcesBuildPhase", [build(name + ".source", file)])
        frameworks = phase(name + ".frameworks", "PBXFrameworksBuildPhase",
                           [] if name == MODULE_NAME else [build(name + ".link", products[MODULE_NAME])])
        resources = phase(name + ".resources", "PBXResourcesBuildPhase", [])
        phases = [sources, frameworks, resources]
        dependencies = [] if name == MODULE_NAME else [dependency(name, MODULE_NAME)]
        settings = dict(PRODUCT_NAME="$(TARGET_NAME)", PRODUCT_BUNDLE_IDENTIFIER="org.readcc." + name,
                        GENERATE_INFOPLIST_FILE="YES", MARKETING_VERSION="1.0", CURRENT_PROJECT_VERSION="1",
                        LD_RUNPATH_SEARCH_PATHS=["$(inherited)", "@executable_path/Frameworks", "@loader_path/Frameworks"])
        if name == MODULE_NAME:
            settings.update(DEFINES_MODULE="YES", SKIP_INSTALL="YES", DYLIB_INSTALL_NAME_BASE="@rpath")
        elif name == HOST_NAME:
            settings.update(PRODUCT_BUNDLE_IDENTIFIER=HOST_ID,
                            INFOPLIST_FILE="Host/Info.plist", GENERATE_INFOPLIST_FILE="NO")
            embed = build("host.embed.framework", products[MODULE_NAME], settings={"ATTRIBUTES": ["CodeSignOnCopy", "RemoveHeadersOnCopy"]})
            phases.append(phase("host.embed", "PBXCopyFilesBuildPhase", [embed], dstPath="", dstSubfolderSpec="10", name="Embed Frameworks"))
        else:
            settings.update(TEST_HOST=TEST_HOST, BUNDLE_LOADER="$(TEST_HOST)", SKIP_INSTALL="YES")
            dependencies.append(dependency(name, HOST_NAME))
        add(name, "PBXNativeTarget", name=name, productName=name,
            productType="com.apple.product-type." + product_type, productReference=products[name],
            buildConfigurationList=configs(name, settings), buildPhases=phases,
            buildRules=[], dependencies=dependencies)
    add("project", "PBXProject", attributes={"LastUpgradeCheck": "1600", "TargetAttributes": {
            oid(TEST_TARGET): {"TestTargetID": oid(HOST_NAME)}}},
        buildConfigurationList=project_configs, compatibilityVersion="Xcode 14.0",
        developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "Base"],
        mainGroup=main_group, productRefGroup=product_group, projectDirPath="", projectRoot="",
        targets=[oid(MODULE_NAME), oid(HOST_NAME), oid(TEST_TARGET)])
    return dict(archiveVersion="1", classes={}, objectVersion="56", objects=objects, rootObject=oid("project"))


def scheme() -> bytes:
    root = ET.Element("Scheme", LastUpgradeVersion="1600", version="1.3")
    def reference(parent, target, suffix):
        return ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary",
                             BlueprintIdentifier=oid(target), BuildableName=target + suffix,
                             BlueprintName=target, ReferencedContainer="container:" + PROJECT_FILE)
    build = ET.SubElement(root, "BuildAction", parallelizeBuildables="NO", buildImplicitDependencies="YES")
    entries = ET.SubElement(build, "BuildActionEntries")
    for target, suffix in ((HOST_NAME, ".app"), (TEST_TARGET, ".xctest")):
        entry = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES" if target == HOST_NAME else "NO",
                              buildForProfiling="NO", buildForArchiving="NO", buildForAnalyzing="YES")
        reference(entry, target, suffix)
    action = ET.SubElement(root, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                           selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
    reference(ET.SubElement(action, "MacroExpansion"), HOST_NAME, ".app")
    tests = ET.SubElement(action, "Testables")
    reference(ET.SubElement(tests, "TestableReference", skipped="NO", parallelizable="NO"), TEST_TARGET, ".xctest")
    launch = ET.SubElement(root, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                           selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO",
                           ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES", debugServiceExtension="internal", allowLocationSimulation="YES")
    reference(ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"), HOST_NAME, ".app")
    ET.SubElement(root, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(root, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True) + b"\n"


def source_bytes(root: Path, relative: str) -> bytes:
    path = root
    for part in Path(relative).parts:
        path = path / part
        if path.is_symlink():
            raise ValueError("symlink input forbidden: " + relative)
    if not path.is_file():
        raise ValueError("missing real harness source: " + relative)
    return path.read_bytes()


def expected_files(root: Path) -> dict[str, bytes]:
    info = dict(CFBundleDevelopmentRegion="en", CFBundleExecutable="$(EXECUTABLE_NAME)",
                CFBundleIdentifier="$(PRODUCT_BUNDLE_IDENTIFIER)", CFBundleInfoDictionaryVersion="6.0",
                CFBundleName="$(PRODUCT_NAME)", CFBundlePackageType="APPL",
                CFBundleShortVersionString="1.0", CFBundleVersion="1", LSRequiresIPhoneOS=True,
                UILaunchScreen={}, UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait"])
    return {
        "Sources/ChannelPanelSearchField.swift": source_bytes(root, FIELD_REL),
        "Tests/ChannelPanelSearchEditingTests.swift": source_bytes(root, TEST_REL),
        "Host/ChannelSearchNativeHost.swift": source_bytes(root, HOST_REL),
        "Host/Info.plist": plistlib.dumps(info, sort_keys=True),
        PROJECT_FILE + "/project.pbxproj": plistlib.dumps(project(), sort_keys=True),
        PROJECT_FILE + "/xcshareddata/xcschemes/" + PROJECT_NAME + ".xcscheme": scheme(),
    }


def inventory(files: dict[str, bytes]) -> dict:
    return {name: {"sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)}
            for name, raw in sorted(files.items())}


def receipt(files: dict[str, bytes]) -> dict:
    return dict(schema=1, harness_kind=HARNESS_KIND, project_file=PROJECT_FILE,
                scheme=PROJECT_NAME, host_target=HOST_NAME, host_bundle_id=HOST_ID,
                test_host=TEST_HOST, bundle_loader="$(TEST_HOST)", files=inventory(files))


def generate(root: Path, output: Path) -> dict:
    if output.exists() or output.is_symlink():
        raise ValueError("refusing to replace harness: " + str(output))
    files = expected_files(root)
    output.mkdir(parents=True)
    for relative, raw in files.items():
        dest = output / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        with dest.open("xb") as stream:
            stream.write(raw)
    actual = {path.relative_to(output).as_posix(): path.read_bytes()
              for path in output.rglob("*") if path.is_file()}
    if actual != files:
        raise ValueError("generated harness differs from exact expected file set/bytes")
    return receipt(actual)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    args = parser.parse_args()
    if args.receipt.exists() or args.receipt.is_symlink():
        raise ValueError("refusing to replace harness receipt")
    value = generate(args.root.resolve(), args.output)
    with args.receipt.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, sort_keys=True, indent=2)
        stream.write("\n")


if __name__ == "__main__":
    main()
