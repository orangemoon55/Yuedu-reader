#!/usr/bin/env python3
"""仅使用 Python 标准库；配置修改只发生在云端临时 checkout。"""
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import struct
import subprocess
import sys
import zipfile
import zlib

ROOT = Path(__file__).resolve().parents[1]
OLD = "com.zhangruilin.yuedureader"
PROJECT = ROOT / "Yuedu-Reader.xcodeproj/project.pbxproj"
ENTITLEMENTS = {
    "": "Resources/Yuedu-Reader.entitlements",
    ".shareextension": "ShareExtension/Yuedu-Reader-ShareExtension.entitlements",
    ".widget": "Widget/Yuedu-Reader-Widget.entitlements",
}
# 与 build_trollstore_test.sh 同步；必须保留 Debug，避免执行 Crashlytics 上传阶段。
BUILD_REQUIREMENTS = {
    "CONFIGURATION": "Debug",
    "CODE_SIGNING_ALLOWED": "NO",
    "CODE_SIGNING_REQUIRED": "NO",
    "CODE_SIGN_STYLE": "Manual",
    "CODE_SIGN_IDENTITY": "",
    "DEVELOPMENT_TEAM": "",
    "PROVISIONING_PROFILE_SPECIFIER": "",
    "ENABLE_DEBUG_DYLIB": "NO",
    "SWIFT_OPTIMIZATION_LEVEL": "-Osize",
    "GCC_OPTIMIZATION_LEVEL": "s",
    "DEAD_CODE_STRIPPING": "YES",
    "MTL_ENABLE_DEBUG_INFO": "NO",
    "SWIFT_REFLECTION_METADATA_LEVEL": "all",
    "COPY_PHASE_STRIP": "NO",
    "STRIP_INSTALLED_PRODUCT": "NO",
    "STRIP_STYLE": "debugging",
    "STRIP_SWIFT_SYMBOLS": "NO",
}


def need(condition, message):
    if not condition:
        raise ValueError(message)


def load(path):
    with Path(path).open("rb") as stream:
        return plistlib.load(stream)


def save(path, value):
    Path(path).write_bytes(plistlib.dumps(value, sort_keys=False))


def private_dir():
    return Path(os.environ["TROLLSTORE_PRIVATE_DIR"])


def cloud_only():
    need(sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true",
         "配置修改及打包仅允许在 GitHub Actions macOS 临时 checkout 中执行。")


def identity():
    bid = os.environ.get("TEST_BUNDLE_ID", "com.local.readcc")
    name = os.environ.get("TEST_DISPLAY_NAME", "Readcc")
    need(re.fullmatch(r"[A-Za-z][A-Za-z0-9-]*(?:\.[A-Za-z0-9-]+){2,}", bid)
         and len(bid) <= 150 and not bid.lower().startswith(OLD.lower()),
         "新的 Bundle ID 格式不正确，或仍在原应用标识命名空间下。")
    need(1 <= len(name) <= 40 and not any(ord(c) < 32 or c in '\\"' for c in name),
         "显示名称需为 1–40 个字符，不能含控制字符、引号或反斜杠。")
    return bid, name


def firebase(bid):
    # 自用版不接入账号、Crashlytics、Firestore 或云同步；仍提供合法 plist，
    # 让 Xcode 的 Firebase 资源阶段能够完成，所有开关均关闭，不使用官方配置。
    data = {
        "API_KEY": "LOCAL_ONLY_DISABLED",
        "GCM_SENDER_ID": "000000000000",
        "PLIST_VERSION": "1",
        "BUNDLE_ID": bid,
        "PROJECT_ID": "local-reader-preview",
        "STORAGE_BUCKET": "local-reader-preview.appspot.com",
        "IS_ADS_ENABLED": False,
        "IS_ANALYTICS_ENABLED": False,
        "IS_APPINVITE_ENABLED": False,
        "IS_GCM_ENABLED": False,
        "IS_SIGNIN_ENABLED": False,
        "GOOGLE_APP_ID": "1:000000000000:ios:0000000000000000",
    }
    (private_dir() / "redactions.json").write_text(json.dumps([data["API_KEY"]]), encoding="utf-8")
    return data


def verify_brand_icon():
    # 使用用户指定的最终read艺术字体版资源，避免云端准备阶段覆盖用户图标。
    brand = json.loads((ROOT / "scripts/qingyun_branding.json").read_text(encoding="utf-8"))
    need(brand.get("name") == "Readcc" and brand.get("packageName") == "readcc"
         and brand.get("bundleID") == "com.local.readcc",
         "应用品牌清单不匹配。")
    assets = ROOT / "Resources/Assets.xcassets"
    directory = assets / "AppIcon.appiconset"
    manifest = json.loads((directory / "Contents.json").read_text(encoding="utf-8"))
    images = manifest.get("images", [])
    need(images, "应用图标资源为空。")
    for image in images:
        filename = image.get("filename", "")
        need(filename and Path(filename).name == filename, "应用图标文件名无效。")
        png = (directory / filename).read_bytes()
        need(png[:16] == b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" and len(png) > 33,
             "应用图标不是有效 PNG。")
        width, height, depth, color = struct.unpack(">IIBB", png[16:26])
        need((width, height, depth, color) == (1024, 1024, 8, 2),
             "应用图标须为 1024×1024、不透明的 RGB PNG。")
        need(hashlib.sha256(png).hexdigest() == brand.get("iconSHA256"),
             "应用图标与确认的read最终原图不一致。")
    for filename, expected in brand.get("assetSHA256", {}).items():
        path = assets / filename
        need(path.resolve().is_relative_to(assets.resolve()) and path.is_file(),
             "应用内品牌资源缺失或路径无效。")
        need(hashlib.sha256(path.read_bytes()).hexdigest() == expected,
             "应用内图标资源校验失败：" + filename)
    print("品牌资源复核通过：Readcc · 最终read图标。")


def prepare():
    cloud_only()
    # Runtime is staged offline before preparation; Debug must not silently drop Python.
    subprocess.run([sys.executable, "-B", str(ROOT / "scripts/readcc_python_runtime.py"),
                    "verify", "--runtime", os.environ.get("READCC_PYTHON_RUNTIME",
                    str(ROOT / "build/ApplePython/iphoneos"))], check=True)
    bid, name = identity()
    config = firebase(bid)
    original = PROJECT.read_text(encoding="utf-8")
    changed, count = re.subn(r"(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)" + re.escape(OLD) + r"([A-Za-z0-9.-]*)(;)",
                            lambda m: m[1] + bid + m[2] + m[3], original)
    need(count == 10, "项目 Bundle ID 配置数量已变化；请人工复核后调整准备脚本。")
    # The published combined source must not auto-discover a real team.
    # The packaging pipeline sets empty identity/team/profile and later removes
    # any Xcode-generated ad-hoc LC_CODE_SIGNATURE instead of signing again.
    team_settings = re.findall(r'(?m)^\s*DEVELOPMENT_TEAM\s*=\s*([^;]*);', original)
    styles = re.findall(r'(?m)^\s*CODE_SIGN_STYLE\s*=\s*([^;]*);', original)
    need(team_settings and all(v.strip().strip('"') == '' for v in team_settings),
         "DEVELOPMENT_TEAM must remain empty in every project configuration.")
    need(styles and all(v.strip().strip('"') == 'Manual' for v in styles),
         "CODE_SIGN_STYLE must be Manual in every project configuration.")
    changed, names = re.subn(r'INFOPLIST_KEY_CFBundleDisplayName\s*=\s*"[^"]*";',
                            lambda _: 'INFOPLIST_KEY_CFBundleDisplayName = "' + name + '";', changed)
    need(names == 2, "主应用显示名称配置已变化。")
    need(len(re.findall(r"ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;", changed)) == 2,
         "主应用图标配置已变化。")
    verify_brand_icon()
    need(re.findall(r"IPHONEOS_DEPLOYMENT_TARGET\s*=\s*[^;]+", original)
         == re.findall(r"IPHONEOS_DEPLOYMENT_TARGET\s*=\s*[^;]+", changed), "部署目标意外变化。")
    PROJECT.write_text(changed, encoding="utf-8")
    # 仅替换完整的 App Group / iCloud 容器字面值，不改授权或付费分支。
    paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
    for relative in paths:
        path = ROOT / relative
        if path.suffix not in (".swift", ".entitlements"):
            continue
        text = path.read_text(encoding="utf-8")
        updated = text.replace("group." + OLD, "group." + bid).replace("iCloud." + OLD, "iCloud." + bid)
        if updated != text:
            path.write_text(updated, encoding="utf-8")
    info = load(ROOT / "Info.plist")
    # 不注册原版 yuedu/legado scheme，也不残留官方 Google 回调。
    info["CFBundleURLTypes"] = []
    info.pop("GIDClientID", None)
    info.pop("GIDServerClientID", None)
    if config.get("CLIENT_ID"):
        info["GIDClientID"] = config["CLIENT_ID"]
        info["CFBundleURLTypes"] = [{"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [config["REVERSED_CLIENT_ID"]]}]
    info["CFBundleDisplayName"] = name
    info["CFBundleName"] = "readcc"
    info["ReaderStandalone"] = True
    info["FirebaseDataCollectionDefaultEnabled"] = False
    info["FirebaseCrashlyticsCollectionEnabled"] = False
    info["FIREBASE_ANALYTICS_COLLECTION_ENABLED"] = False
    info["FirebaseMessagingAutoInitEnabled"] = False
    info["GatewayBaseURL"] = ""
    save(ROOT / "Info.plist", info)
    for relative, suffix in (("ShareExtension/Info.plist", " · 分享"), ("Widget/Info.plist", " · 小组件")):
        info = load(ROOT / relative)
        info["CFBundleDisplayName"] = name + suffix
        save(ROOT / relative, info)
    for relative in paths:
        if not relative.endswith("/InfoPlist.strings"):
            continue
        path = ROOT / relative
        text = path.read_text(encoding="utf-8")
        display = name + (" · 分享" if relative.startswith("ShareExtension/") else "")
        text = re.sub(r'("?CFBundleDisplayName"?\s*=\s*)"(?:[^"\\]|\\.)*"',
                      lambda m: m[1] + '"' + display + '"', text)
        path.write_text(text, encoding="utf-8")
    verify_brand_icon()
    save(ROOT / "GoogleService-Info.plist", config)
    (ROOT / "GoogleService-Info.plist").chmod(0o600)
    print("配置准备完成：新 Bundle ID、共享组、桌面名称、独立图标及 Google 回调已同步；未修改部署目标或付费逻辑。")


def select_xcode():
    candidates = list(Path("/Applications").glob("Xcode*.app/Contents/Developer"))
    selected = []
    for path in candidates:
        result = subprocess.run([str(path / "usr/bin/xcodebuild"), "-version"], capture_output=True, text=True)
        match = re.search(r"Xcode (\d+)\.(\d+)(?:\.(\d+))?", result.stdout)
        if result.returncode == 0 and match:
            version = tuple(int(x or 0) for x in match.groups())
            if version >= (27, 1, 0):
                selected.append((version, str(path)))
    need(selected, "当前 runner 没有 Xcode 27.1 或更新版本。xcode-27 是可变镜像标签；请等待镜像更新或选择满足要求的普通托管 runner，不能降低工程工具链要求。")
    print(max(selected)[1])


def settings(path):
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    need(isinstance(data, list), "showBuildSettings JSON 格式无效。")
    return [item["buildSettings"] for item in data if isinstance(item, dict) and "buildSettings" in item]


def signing_settings_summary(actual):
    """Allowlisted state only: never include identities, teams, profiles or paths."""
    empty_keys = ("CODE_SIGN_IDENTITY", "DEVELOPMENT_TEAM", "PROVISIONING_PROFILE_SPECIFIER")
    enum_keys = {
        "CODE_SIGNING_ALLOWED": ("NO", "YES"),
        "CODE_SIGNING_REQUIRED": ("NO", "YES"),
        "CODE_SIGN_STYLE": ("Manual", "Automatic"),
    }
    types = {type(None): "null", bool: "bool", int: "int", float: "float",
             list: "array", dict: "object"}
    targets = []
    for index, item in enumerate(actual):
        states = {}
        if not isinstance(item, dict):
            targets.append({"target_index": index, "state": "type"})
            continue
        for key in (*empty_keys, *enum_keys):
            if key not in item:
                state = {"state": "absent"}
            else:
                value = item[key]
                if type(value) is not str:
                    state = {"state": "type", "type": types.get(type(value), "other")}
                else:
                    state = {"state": "empty" if value == "" else "nonempty"}
                    if key in enum_keys and value in enum_keys[key]:
                        state["value"] = value
            states[key] = state
        targets.append({"target_index": index, "settings": states})
    return {"schema": 1, "targets": targets}


def check_build_settings(actual):
    need(actual, "缺少自用版构建设置。")
    # Printed before any failure; the existing redacted build.log is archived
    # by the workflow's always() logs artifact, even when locate/package fails.
    print("SIGN_SETTINGS_DIAGNOSTIC " + json.dumps(signing_settings_summary(actual), sort_keys=True))
    omittable_empty_settings = frozenset({
        "CODE_SIGN_IDENTITY", "DEVELOPMENT_TEAM", "PROVISIONING_PROFILE_SPECIFIER",
    })
    for item in actual:
        need(isinstance(item, dict), "自用版构建设置条目格式无效。")
        for key, expected in BUILD_REQUIREMENTS.items():
            if key not in item and key in omittable_empty_settings:
                continue
            need(key in item and type(item[key]) is str and item[key] == expected,
                 "自用版构建设置不一致：" + key + "，预期 " + expected)


def locate(source, destination):
    bid, _ = identity()
    matches = [s for s in settings(source) if s.get("PRODUCT_BUNDLE_IDENTIFIER") == bid and s.get("WRAPPER_EXTENSION") == "app"]
    need(len(matches) == 1, "构建设置中无法唯一定位新主应用。")
    item = matches[0]
    check_build_settings([s for s in settings(source)
                          if s.get("PRODUCT_BUNDLE_IDENTIFIER") in {bid + suffix for suffix in ENTITLEMENTS}])
    need(item.get("BUILT_PRODUCTS_DIR") and item.get("WRAPPER_NAME"), "构建设置缺少 BUILT_PRODUCTS_DIR 或 WRAPPER_NAME。")
    need(Path(item["WRAPPER_NAME"]).name == item["WRAPPER_NAME"] and item["WRAPPER_NAME"].endswith(".app"), "应用包装目录无效。")
    app = Path(item["BUILT_PRODUCTS_DIR"]) / item["WRAPPER_NAME"]
    need(app.resolve().is_relative_to(private_dir().resolve()), "应用输出路径不在私有构建目录中。")
    Path(destination).write_text(str(app), encoding="utf-8")
    print("已从 showBuildSettings JSON 定位应用路径；未以预先完整编译获取路径。")


def version(value):
    need(isinstance(value, str) and re.fullmatch(r"\d+(?:\.\d+){0,2}", value), "最低 iOS 版本字段无效。")
    parts = [int(x) for x in value.split(".")]
    return tuple((parts + [0, 0])[:3])


def run(*args):
    return subprocess.check_output([str(x) for x in args], stderr=subprocess.STDOUT, text=True)


def check_binary(path):
    description = run("/usr/bin/file", "-b", path)
    need("Mach-O" in description, "目标可执行文件不是 Mach-O：" + path.name)
    arches = run("xcrun", "lipo", "-archs", path).split()
    need("arm64" in arches and set(arches) <= {"arm64", "arm64e"}, "产物缺少真机 arm64 或混入模拟器架构：" + path.name)
    commands = run("xcrun", "otool", "-l", path)
    minimums = []
    for block in re.split(r"Load command \d+", commands):
        if re.search(r"cmd LC_BUILD_VERSION\b", block):
            platform = re.search(r"\bplatform (\S+)", block)
            minimum = re.search(r"\bminos ([0-9.]+)", block)
            need(platform and platform[1].upper() in ("2", "IOS") and minimum,
                 "Mach-O 不是 iOS 真机平台，或缺少 minos：" + path.name)
            minimums.append(minimum[1])
        elif re.search(r"cmd LC_VERSION_MIN_IPHONEOS\b", block):
            minimum = re.search(r"\bversion ([0-9.]+)", block)
            need(minimum, "Mach-O 缺少最低 iOS 版本：" + path.name)
            minimums.append(minimum[1])
    need(minimums and all(version(v) <= (17, 0, 0) for v in minimums),
         "Mach-O 最低系统版本高于 iOS 17.0 或无法确认：" + path.name + "，实际版本：" + ", ".join(minimums))
    print("真机二进制复核通过：" + path.name + "；最低 iOS " + ", ".join(minimums))


def payload_entries(payload):
    """不跟随目录链接；只接受指向当前 Payload 内已存在资源的相对链接。"""
    payload = Path(payload)
    need(payload.is_dir() and not payload.is_symlink() and payload.name == "Payload",
         "IPA 根目录必须为真实 Payload 目录。")
    root = payload.resolve()
    entries = [payload]
    for directory, directories, files in os.walk(payload, followlinks=False):
        entries.extend(Path(directory) / name for name in sorted(directories + files))
    for path in entries:
        mode = path.lstat().st_mode
        need(stat.S_ISREG(mode) or stat.S_ISDIR(mode) or stat.S_ISLNK(mode),
             "Payload 含不支持的特殊文件：" + str(path.relative_to(payload)))
        if stat.S_ISLNK(mode):
            target = os.readlink(path)
            need(target and not os.path.isabs(target), "Payload 含绝对路径符号链接。")
            try:
                resolved = path.resolve(strict=True)
            except (OSError, RuntimeError):
                raise ValueError("Payload 含悬空或循环符号链接。") from None
            need(resolved.is_relative_to(root), "Payload 符号链接指向应用目录之外。")
        # ditto --norsrc 应已抑制 AppleDouble；异常残留时拒绝而非误删资源。
        need(not any(part == "__MACOSX" or part.startswith("._")
                     for part in path.relative_to(payload).parts),
             "Payload 含 AppleDouble 元数据，停止打包。")
    return sorted(entries, key=lambda path: path.relative_to(payload.parent).as_posix())


def strip_debug_symbols(app):
    """签名前移除 debug/local nlist；保留全局符号及运行时 section。"""
    from ipa_compatibility import binaries, inspect_binary
    from macho_strip import snapshot
    images = list(binaries(app))
    # MH_EXECUTE / MH_DYLIB / MH_BUNDLE；先检查全体，遇到未知类型不猜测处理。
    for path, slices in images:
        need(all(item["kind"] in {2, 6, 8} for item in slices),
             "不支持 strip 的 Mach-O 文件类型：" + str(path.relative_to(app)))
    before = sum(path.stat().st_size for path, _ in images)
    for path, slices in images:
        original = path.stat().st_size
        protected = snapshot(path)
        # Apple/Darwin 支持独立的 -S / -x。不要使用 GNU --strip-debug、
        # 无参数 strip、-T 或 -N；它们可能移除运行时所需的全局 Swift 符号。
        run("xcrun", "strip", "-S", "-x", path)
        stripped = inspect_binary(path)
        need([{key: value for key, value in item.items() if key != "symbols"} for item in slices]
             == [{key: value for key, value in item.items() if key != "symbols"} for item in stripped],
             "strip 意外改变 Mach-O 运行信息：" + path.name)
        checked = snapshot(path)
        need([item["runtime"] for item in protected] == [item["runtime"] for item in checked],
             "strip 改变代码、Swift/ObjC 元数据、UUID、全局符号或 dyld 数据：" + path.name)
        need(all(item["local"] == item["debug"] == 0 for item in checked),
             "strip 后仍有本地或调试符号，停止交付：" + path.name)
        print("Mach-O strip -S -x：" + str(path.relative_to(app)) + "；"
              + str(original) + " -> " + str(path.stat().st_size) + " 字节；local "
              + str(sum(item["local"] for item in protected)) + " -> 0；global "
              + str(sum(item["global"] for item in checked)) + " 保留")
    after = sum(path.stat().st_size for path, _ in images)
    print(f"Mach-O 合计（{len(images)} 个）：{before} -> {after} 字节；减少 {before - after} 字节。")
    return before, after


def write_ipa(payload, destination):
    """精确写入 Payload 树，保留 Unix 类型/权限和安全符号链接，逐项核对并验 CRC。"""
    payload = Path(payload)
    entries = payload_entries(payload)
    expected = {}
    with zipfile.ZipFile(destination, "w", compression=zipfile.ZIP_DEFLATED,
                         compresslevel=9, allowZip64=True, strict_timestamps=False) as archive:
        for path in entries:
            mode = path.lstat().st_mode
            name = path.relative_to(payload.parent).as_posix()
            if stat.S_ISDIR(mode):
                name += "/"
            # from_file 会跟随 symlink，目录链接会被误加斜杠；单独记录其真实类型。
            info = (zipfile.ZipInfo(name) if stat.S_ISLNK(mode) else
                    zipfile.ZipInfo.from_file(path, arcname=name, strict_timestamps=False))
            info.create_system = 3
            info.external_attr = (mode & 0xffff) << 16
            if stat.S_ISDIR(mode):
                info.external_attr |= 0x10
            if stat.S_ISLNK(mode):
                data = os.fsencode(os.readlink(path))
                archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
                size = len(data)
            elif stat.S_ISDIR(mode):
                archive.writestr(info, b"", compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
                size = 0
            else:
                # ZipFile.write 使用归档的 level 9，并以流式方式处理大体积程序。
                archive.write(path, arcname=name, compress_type=zipfile.ZIP_DEFLATED)
                size = path.stat().st_size
            expected[name] = (mode & 0xffff, size)
    with zipfile.ZipFile(destination) as archive:
        members = archive.infolist()
        need(len(members) == len(expected) and {item.filename for item in members} == set(expected),
             "IPA 归档树与 Payload 不一致。")
        for item in members:
            need(item.create_system == 3
                 and (item.external_attr >> 16, item.file_size) == expected[item.filename]
                 and item.compress_type == zipfile.ZIP_DEFLATED,
                 "IPA 文件类型、权限或大小校验失败：" + item.filename)
        need(archive.testzip() is None, "IPA ZIP CRC 完整性验证失败。")
    uncompressed = sum(size for _, size in expected.values())
    compressed = Path(destination).stat().st_size
    print(f"Payload 未压缩 {uncompressed} 字节；IPA DEFLATE level 9 后 {compressed} 字节。")
    return uncompressed, compressed


def package(source, path_file, output):
    cloud_only()
    bid, _ = identity()
    app = Path(Path(path_file).read_text(encoding="utf-8"))
    need(app.is_dir() and app.suffix == ".app", "完整编译没有生成真实 .app，停止打包。")
    need(app.resolve().is_relative_to(private_dir().resolve()), "应用路径超出私有构建目录。")
    # 与 locate 和 xcodebuild ARGS 一致，防止配置切换后误打包或恢复 -Onone。
    actual = [s for s in settings(source) if s.get("PRODUCT_BUNDLE_IDENTIFIER") == bid]
    need(len(actual) == 1, "无法唯一定位主应用构建设置。")
    check_build_settings([s for s in settings(source)
                          if s.get("PRODUCT_BUNDLE_IDENTIFIER") in {bid + suffix for suffix in ENTITLEMENTS}])
    stage = private_dir() / "打包"
    payload = stage / "Payload"
    payload.mkdir(parents=True)
    staged = payload / app.name
    run("/usr/bin/ditto", "--norsrc", app, staged)
    payload_entries(payload)  # 先拒绝不安全链接，后续检查和 strip 不得触及 Payload 外部。
    from ipa_compatibility import clean_unused_stubs, validate, normalize_permissions
    removed = clean_unused_stubs(staged)
    print("已移除无代码且未被引用的 Xcode 占位框架：" + (", ".join(removed) or "无"))
    normalize_permissions(staged)
    print("严格验证真机二进制数量：" + str(validate(staged)))
    bundles = [staged] + sorted(staged.rglob("*.appex"))
    found = set()
    for bundle in bundles:
        info = load(bundle / "Info.plist")
        identifier = info.get("CFBundleIdentifier")
        suffix = next((s for s in ENTITLEMENTS if identifier == bid + s), None)
        need(suffix is not None and suffix not in found, "发现未识别或重复的应用/扩展 Bundle ID。")
        found.add(suffix)
        need(info.get("CFBundlePackageType") == ("APPL" if suffix == "" else "XPC!"),
             "应用或扩展的注册包类型缺失：" + bundle.name)
        need(info.get("CFBundleInfoDictionaryVersion") == "6.0", "应用注册信息版本缺失：" + bundle.name)
        need(version(info.get("MinimumOSVersion")) == (17, 0, 0), "应用或扩展的最低 iOS 版本不再是 17.0。")
        exe = info.get("CFBundleExecutable")
        need(isinstance(exe, str) and Path(exe).name == exe and (bundle / exe).is_file(), "应用或扩展缺少真实可执行文件。")
        check_binary(bundle / exe)
    need(found == set(ENTITLEMENTS), "主应用、分享扩展或 Widget 缺失。")
    config = load(staged / "GoogleService-Info.plist")
    need(config.get("BUNDLE_ID") == bid, "产物内 Firebase BUNDLE_ID 不一致。")
    info = load(staged / "Info.plist")
    schemes = [s for item in info.get("CFBundleURLTypes", []) for s in item.get("CFBundleURLSchemes", [])]
    expected = [config["REVERSED_CLIENT_ID"]] if config.get("CLIENT_ID") else []
    need(schemes == expected and info.get("GIDClientID") == config.get("CLIENT_ID"), "产物 URL 回调与新 Firebase 配置不一致。")
    # 复核所有嵌套 Mach-O，不只检查主程序。
    magic = {b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca", b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca"}
    for path in staged.rglob("*"):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                header = stream.read(4)
            if header in magic:
                check_binary(path)
    # 严格 unsigned：不使用真实团队身份，也不执行 codesign --sign -（后者是 ad-hoc）。
    strip_debug_symbols(staged)
    print("strip 后严格验证真机二进制数量：" + str(validate(staged)))
    from unsigned_policy import remove_signatures, assert_unsigned_tree
    report = remove_signatures(staged, run)
    normalize_permissions(staged)
    payload.chmod(0o755)
    # 在归档前再检查每个 Mach-O，而非仅检查 Xcode 构建参数。
    need(report == assert_unsigned_tree(staged), "无签名复核结果意外变化。")
    signature_report = Path(output).parent / "SIGNATURE_REPORT.json"
    signature_report.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    temporary = private_dir() / "已复核.ipa"
    write_ipa(payload, temporary)
    with zipfile.ZipFile(temporary) as archive:
        need(f"Payload/{app.name}/Info.plist" in archive.namelist(), "IPA 缺少 Payload 应用目录。")
    shutil.copyfile(temporary, output)
    print("IPA 已由真实编译产物生成：UNSIGNED_NO_TEAM；全部 Mach-O 无 LC_CODE_SIGNATURE、无 ad-hoc 签名或 provisioning profile。尚未签名安装，不能保证普通 iOS 直接安装或扩展共享组可用。")


def redact(source, destination):
    text = Path(source).read_text(encoding="utf-8", errors="replace")
    hidden_file = private_dir() / "redactions.json"
    hidden = json.loads(hidden_file.read_text(encoding="utf-8")) if hidden_file.exists() else []
    encoded = os.environ.get("GOOGLE_SERVICE_INFO_BASE64", "")
    if encoded:
        hidden += [encoded, re.sub(r"\s+", "", encoded)]
    for value in sorted(set(hidden), key=len, reverse=True):
        if value:
            text = text.replace(value, "[已隐藏 Firebase 配置值]")
    # 防御工具意外输出完整 plist 或常见 API Key。
    text = re.sub(r"<\?xml[\s\S]*?</plist>", "[已隐藏 plist 正文]", text)
    text = re.sub(r"<plist\b[\s\S]*?</plist>", "[已隐藏 plist 正文]", text)
    text = re.sub(r"AIza[A-Za-z0-9_-]{20,}", "[已隐藏 API_KEY]", text)
    Path(destination).write_text(text, encoding="utf-8")


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "prepare" and len(sys.argv) == 2:
        prepare()
    elif command == "select-xcode" and len(sys.argv) == 2:
        select_xcode()
    elif command == "locate" and len(sys.argv) == 4:
        locate(*sys.argv[2:])
    elif command == "package" and len(sys.argv) == 5:
        package(*sys.argv[2:])
    elif command == "redact" and len(sys.argv) == 4:
        redact(*sys.argv[2:])
    else:
        raise ValueError("请通过 scripts/build_trollstore_test.sh 执行云端构建；本地仅做语法与静态检查。")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        print("错误：" + str(error), file=sys.stderr)
        sys.exit(1)
    except subprocess.CalledProcessError:
        # 命令输出可能含 plist / 路径配置，禁止直接回显异常对象。
        print("错误：Apple 工具命令失败，已停止打包；不会交付未复核 IPA。", file=sys.stderr)
        sys.exit(1)
    except Exception:
        print("错误：配置读取或文件处理失败，已停止；为保护配置未输出异常正文。", file=sys.stderr)
        sys.exit(1)
