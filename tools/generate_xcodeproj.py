"""Generate a deterministic, dependency-free TuJi.xcodeproj for the native iOS app.

Run from anywhere:
    python tools/generate_xcodeproj.py

The script writes:
    TuJi.xcodeproj/project.pbxproj
    TuJi.xcodeproj/project.xcworkspace/contents.xcworkspacedata
    TuJi.xcodeproj/xcshareddata/xcschemes/TuJi.xcscheme
"""

from __future__ import annotations

import hashlib
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
PROJECT_NAME = "TuJi"
APP_TARGET = "TuJi"
TEST_TARGET = "TuJiTests"
BUNDLE_ID = "com.lanting.tuji"
TEST_BUNDLE_ID = "com.lanting.tuji.tests"


def uid(key: str) -> str:
    return hashlib.md5(key.encode("utf-8")).hexdigest()[:24].upper()


def quote(value: str) -> str:
    if re.fullmatch(r"[A-Za-z0-9_./]+", value):
        return value
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return f'"{escaped}"'


def enc(value) -> str:
    if isinstance(value, bool):
        return "YES" if value else "NO"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return quote(value)
    if isinstance(value, list):
        if not value:
            return "(\n\t\t\t)"
        return "(\n" + "".join(f"\t\t\t\t{enc(item)},\n" for item in value) + "\t\t\t)"
    if isinstance(value, dict):
        if not value:
            return "{\n\t\t\t}"
        body = ""
        for key in sorted(value):
            body += f"\t\t\t\t{quote(key)} = {enc(value[key])};\n"
        return "{\n" + body + "\t\t\t}"
    raise TypeError(type(value))


def comment(text: str) -> str:
    return "/* " + text.replace("*/", "* /") + " */"


def main():
    app_swift = sorted(str(p.relative_to(ROOT)).replace("\\", "/") for p in (ROOT / "TuJi").rglob("*.swift"))
    test_swift = sorted(str(p.relative_to(ROOT)).replace("\\", "/") for p in (ROOT / "TuJiTests").rglob("*.swift"))
    resource_paths = [
        "TuJi/Resources/map.html",
        "TuJi/Resources/Assets.xcassets",
        "TuJi/Resources/PrivacyInfo.xcprivacy",
    ]

    for required in app_swift + test_swift + resource_paths + ["TuJi/App/Info.plist"]:
        if not (ROOT / required).exists():
            raise SystemExit(f"Missing required file: {required}")

    project_id = uid("project")
    app_target_id = uid("target:app")
    test_target_id = uid("target:tests")
    main_group_id = uid("group:main")
    products_group_id = uid("group:Products")
    app_group_id = uid("group:TuJi")
    tests_group_id = uid("group:TuJiTests")
    app_product_ref = uid("product:app")
    test_product_ref = uid("product:tests")
    project_config_list = uid("configlist:project")
    app_config_list = uid("configlist:app")
    test_config_list = uid("configlist:tests")
    app_sources_phase = uid("phase:app:sources")
    app_frameworks_phase = uid("phase:app:frameworks")
    app_resources_phase = uid("phase:app:resources")
    test_sources_phase = uid("phase:tests:sources")
    test_frameworks_phase = uid("phase:tests:frameworks")
    test_resources_phase = uid("phase:tests:resources")
    container_proxy_id = uid("proxy:tests->app")
    target_dependency_id = uid("dependency:tests->app")

    def file_ref_id(path: str) -> str:
        return uid("fileref:" + path)

    def build_file_id(target: str, path: str) -> str:
        return uid(f"build:{target}:{path}")

    group_ids = {}
    group_defs = []

    def ensure_group(path: str):
        if path in group_ids:
            return group_ids[path]
        parent = str(Path(path).parent).replace("\\", "/")
        gid = uid("group:" + path)
        group_ids[path] = gid
        children = []
        group_defs.append((gid, Path(path).name, path, children))
        if path != "TuJiTests" and path != "TuJi":
            parent_gid = ensure_group(parent)
            for item in group_defs:
                if item[0] == parent_gid:
                    item[3].append((gid, Path(path).name))
        return gid

    # Build a simple directory tree first, then emit groups in a stable order.
    directories = set()
    for path in app_swift + test_swift + resource_paths + ["TuJi/App/Info.plist"]:
        parent = str(Path(path).parent).replace("\\", "/")
        while parent and parent != ".":
            directories.add(parent)
            parent = str(Path(parent).parent).replace("\\", "/")

    # Explicit grouping keeps the Xcode navigator tidy.
    group_child_map = {
        "TuJi": ["TuJi/App", "TuJi/Geo", "TuJi/Tracking", "TuJi/UI", "TuJi/Resources"],
        "TuJi/App": [],
        "TuJi/Geo": [],
        "TuJi/Tracking": [],
        "TuJi/UI": [],
        "TuJi/Resources": [],
        "TuJiTests": [],
    }
    for path in app_swift:
        parent = str(Path(path).parent).replace("\\", "/")
        group_child_map[parent].append(path)
    for path in test_swift:
        group_child_map["TuJiTests"].append(path)
    for path in resource_paths + ["TuJi/App/Info.plist"]:
        parent = str(Path(path).parent).replace("\\", "/")
        group_child_map[parent].append(path)

    file_type = {
        ".swift": "sourcecode.swift",
        ".html": "text.html",
        ".plist": "text.plist.xml",
        ".xcassets": "folder.assetcatalog",
        ".xcprivacy": "text.xml",
    }

    obj = []

    def section(name: str, entries: list[str], begin_comment=True):
        obj.append(f"/* Begin {name} section */")
        obj.extend(entries)
        obj.append(f"/* End {name} section */")
        obj.append("")

    # PBXBuildFile
    entries = []
    app_source_refs = []
    for path in app_swift:
        bid = build_file_id("app", path)
        entries.append(
            f"\t\t{bid} /* {Path(path).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id(path)} /* {Path(path).name} */; }};"
        )
        app_source_refs.append((bid, Path(path).name))
    app_resource_refs = []
    for path in resource_paths:
        bid = build_file_id("app", path)
        entries.append(
            f"\t\t{bid} /* {Path(path).name} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id(path)} /* {Path(path).name} */; }};"
        )
        app_resource_refs.append((bid, Path(path).name))
    test_source_refs = []
    for path in test_swift:
        bid = build_file_id("tests", path)
        entries.append(
            f"\t\t{bid} /* {Path(path).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id(path)} /* {Path(path).name} */; }};"
        )
        test_source_refs.append((bid, Path(path).name))
    section("PBXBuildFile", entries)

    # PBXContainerItemProxy
    section(
        "PBXContainerItemProxy",
        [
            "\t\t"
            + container_proxy_id
            + " /* PBXContainerItemProxy */ = {\n"
            + "\t\t\tisa = PBXContainerItemProxy;\n"
            + f"\t\t\tcontainerPortal = {project_id} /* Project object */;\n"
            + "\t\t\tproxyType = 1;\n"
            + f"\t\t\tremoteGlobalIDString = {app_target_id};\n"
            + "\t\t\tremoteInfo = TuJi;\n"
            + "\t\t};"
        ],
    )

    # PBXFileReference
    entries = []
    for path in app_swift + test_swift + resource_paths + ["TuJi/App/Info.plist"]:
        ext = Path(path).suffix
        ftype = file_type[ext]
        entries.append(
            f"\t\t{file_ref_id(path)} /* {Path(path).name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = {Path(path).name}; sourceTree = \"<group>\"; }};"
        )
    entries.append(
        f"\t\t{app_product_ref} /* TuJi.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = TuJi.app; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    entries.append(
        f"\t\t{test_product_ref} /* TuJiTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = TuJiTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    section("PBXFileReference", entries)

    # PBXFrameworksBuildPhase
    section(
        "PBXFrameworksBuildPhase",
        [
            f"\t\t{app_frameworks_phase} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
            f"\t\t{test_frameworks_phase} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
        ],
    )

    # PBXGroup
    entries = []
    main_children = [f"\t\t\t\t{uid('group:TuJi')} /* TuJi */,\n", f"\t\t\t\t{uid('group:TuJiTests')} /* TuJiTests */,\n", f"\t\t\t\t{products_group_id} /* Products */,\n"]
    entries.append(
        f"\t\t{main_group_id} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
        + "".join(main_children)
        + "\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t};"
    )
    entries.append(
        f"\t\t{products_group_id} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
        f"\t\t\t\t{app_product_ref} /* TuJi.app */,\n\t\t\t\t{test_product_ref} /* TuJiTests.xctest */,\n"
        "\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t};"
    )
    for group_path in ["TuJi", "TuJi/App", "TuJi/Geo", "TuJi/Tracking", "TuJi/UI", "TuJi/Resources", "TuJiTests"]:
        gid = uid("group:" + group_path)
        name = Path(group_path).name
        children_lines = []
        for child in group_child_map[group_path]:
            if child in directories:
                children_lines.append(f"\t\t\t\t{uid('group:' + child)} /* {Path(child).name} */,\n")
            else:
                children_lines.append(f"\t\t\t\t{file_ref_id(child)} /* {Path(child).name} */,\n")
        entries.append(
            f"\t\t{gid} /* {name} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
            + "".join(children_lines)
            + f"\t\t\t);\n\t\t\tpath = {name};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};"
        )
    section("PBXGroup", entries)

    # PBXNativeTarget
    def native_target(tid: str, name: str, config_list: str, phases: list[str], product: str, product_name: str, product_type: str, dependencies: str) -> str:
        phase_lines = "".join(f"\t\t\t\t{phase} /* {label} */,\n" for phase, label in phases)
        return (
            f"\t\t{tid} /* {name} */ = {{\n"
            "\t\t\tisa = PBXNativeTarget;\n"
            f"\t\t\tbuildConfigurationList = {config_list} /* Build configuration list for PBXNativeTarget \"{name}\" */;\n"
            "\t\t\tbuildPhases = (\n" + phase_lines + "\t\t\t);\n"
            "\t\t\tbuildRules = (\n\t\t\t);\n"
            "\t\t\tdependencies = (\n" + dependencies + "\t\t\t);\n"
            f"\t\t\tname = {name};\n"
            f"\t\t\tproductName = {name};\n"
            f"\t\t\tproductReference = {product} /* {product_name} */;\n"
            f"\t\t\tproductType = {quote(product_type)};\n"
            "\t\t};"
        )

    section(
        "PBXNativeTarget",
        [
            native_target(
                app_target_id,
                "TuJi",
                app_config_list,
                [(app_sources_phase, "Sources"), (app_frameworks_phase, "Frameworks"), (app_resources_phase, "Resources")],
                app_product_ref,
                "TuJi.app",
                "com.apple.product-type.application",
                "",
            ),
            native_target(
                test_target_id,
                "TuJiTests",
                test_config_list,
                [(test_sources_phase, "Sources"), (test_frameworks_phase, "Frameworks"), (test_resources_phase, "Resources")],
                test_product_ref,
                "TuJiTests.xctest",
                "com.apple.product-type.bundle.unit-test",
                f"\t\t\t\t{target_dependency_id} /* PBXTargetDependency */,\n",
            ),
        ],
    )

    # PBXProject
    obj.append("/* Begin PBXProject section */")
    obj.append("\t\t" + project_id + " /* Project object */ = {")
    obj.append("\t\t\tisa = PBXProject;")
    obj.append("\t\t\tattributes = {")
    obj.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    obj.append("\t\t\t\tLastSwiftUpdateCheck = 1500;")
    obj.append("\t\t\t\tLastUpgradeCheck = 1500;")
    obj.append("\t\t\t\tTargetAttributes = {")
    obj.append(f"\t\t\t\t\t{app_target_id} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t}};")
    obj.append(f"\t\t\t\t\t{test_target_id} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t\tTestTargetID = {app_target_id};\n\t\t\t\t\t}};")
    obj.append("\t\t\t\t};")
    obj.append("\t\t\t};")
    obj.append(f"\t\t\tbuildConfigurationList = {project_config_list} /* Build configuration list for PBXProject \"TuJi\" */;")
    obj.append('\t\t\tcompatibilityVersion = "Xcode 14.0";')
    obj.append("\t\t\tdevelopmentRegion = en;")
    obj.append("\t\t\thasScannedForEncodings = 0;")
    obj.append("\t\t\tknownRegions = (\n\t\t\t\ten,\n\t\t\t\tBase,\n\t\t\t);")
    obj.append(f"\t\t\tmainGroup = {main_group_id};")
    obj.append(f"\t\t\tproductRefGroup = {products_group_id} /* Products */;")
    obj.append('\t\t\tprojectDirPath = "";')
    obj.append('\t\t\tprojectRoot = "";')
    obj.append("\t\t\ttargets = (\n" + f"\t\t\t\t{app_target_id} /* TuJi */,\n" + f"\t\t\t\t{test_target_id} /* TuJiTests */,\n" + "\t\t\t);")
    obj.append("\t\t};")
    obj.append("/* End PBXProject section */")
    obj.append("")

    # Resources build phases
    section(
        "PBXResourcesBuildPhase",
        [
            f"\t\t{app_resources_phase} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n"
            + "".join(f"\t\t\t\t{bid} /* {name} in Resources */,\n" for bid, name in app_resource_refs)
            + "\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};",
            f"\t\t{test_resources_phase} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
        ],
    )

    # Sources build phases
    section(
        "PBXSourcesBuildPhase",
        [
            f"\t\t{app_sources_phase} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n"
            + "".join(f"\t\t\t\t{bid} /* {name} in Sources */,\n" for bid, name in app_source_refs)
            + "\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};",
            f"\t\t{test_sources_phase} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n"
            + "".join(f"\t\t\t\t{bid} /* {name} in Sources */,\n" for bid, name in test_source_refs)
            + "\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};",
        ],
    )

    section(
        "PBXTargetDependency",
        [
            f"\t\t{target_dependency_id} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {app_target_id} /* TuJi */;\n\t\t\ttargetProxy = {container_proxy_id} /* PBXContainerItemProxy */;\n\t\t}};"
        ],
    )

    project_debug = {
        "ALWAYS_SEARCH_USER_PATHS": False,
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CLANG_ENABLE_OBJC_WEAK": "YES",
        "CLANG_WARN_BOOL_CONVERSION": "YES",
        "CLANG_WARN_CONSTANT_CONVERSION": "YES",
        "CLANG_WARN_EMPTY_BODY": "YES",
        "CLANG_WARN_ENUM_CONVERSION": "YES",
        "CLANG_WARN_INFINITE_RECURSION": "YES",
        "CLANG_WARN_INT_CONVERSION": "YES",
        "CLANG_WARN_UNREACHABLE_CODE": "YES",
        "CLANG_WARN__DUPLICATE_METHOD_MATCH": "YES",
        "COPY_PHASE_STRIP": False,
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "ENABLE_TESTABILITY": "YES",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_NO_COMMON_BLOCKS": "YES",
        "GCC_OPTIMIZATION_LEVEL": 0,
        "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNUSED_FUNCTION": "YES",
        "GCC_WARN_UNUSED_VARIABLE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "MTL_FAST_MATH": "YES",
        "ONLY_ACTIVE_ARCH": "YES",
        "SDKROOT": "iphoneos",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
        "SWIFT_VERSION": "5.0",
    }
    project_release = dict(project_debug)
    project_release.update(
        {
            "COPY_PHASE_STRIP": False,
            "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
            "ENABLE_NS_ASSERTIONS": False,
            "ENABLE_TESTABILITY": False,
            "GCC_OPTIMIZATION_LEVEL": "s",
            "MTL_ENABLE_DEBUG_INFO": "NO",
            "ONLY_ACTIVE_ARCH": False,
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "",
            "SWIFT_COMPILATION_MODE": "wholemodule",
            "SWIFT_OPTIMIZATION_LEVEL": "-O",
            "VALIDATE_PRODUCT": "YES",
        }
    )

    app_settings = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "TuJi/App/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
        "MARKETING_VERSION": "1.0.0",
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "SUPPORTS_MACCATALYST": "NO",
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1,2",
    }
    test_settings = {
        "BUNDLE_LOADER": "$(TEST_HOST)",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
        "MARKETING_VERSION": "1.0.0",
        "PRODUCT_BUNDLE_IDENTIFIER": TEST_BUNDLE_ID,
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1,2",
        "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/TuJi.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/TuJi",
    }

    config_ids = {
        "project_debug": uid("config:project:debug"),
        "project_release": uid("config:project:release"),
        "app_debug": uid("config:app:debug"),
        "app_release": uid("config:app:release"),
        "test_debug": uid("config:tests:debug"),
        "test_release": uid("config:tests:release"),
    }

    def config_entry(cid: str, name: str, settings: dict) -> str:
        return f"\t\t{cid} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {enc(settings)};\n\t\t\tname = {name};\n\t\t}};"

    section(
        "XCBuildConfiguration",
        [
            config_entry(config_ids["project_debug"], "Debug", project_debug),
            config_entry(config_ids["project_release"], "Release", project_release),
            config_entry(config_ids["app_debug"], "Debug", app_settings),
            config_entry(config_ids["app_release"], "Release", app_settings),
            config_entry(config_ids["test_debug"], "Debug", test_settings),
            config_entry(config_ids["test_release"], "Release", test_settings),
        ],
    )

    def config_list_entry(cid: str, label: str, debug: str, release: str) -> str:
        return (
            f"\t\t{cid} /* Build configuration list for {label} */ = {{\n"
            "\t\t\tisa = XCConfigurationList;\n"
            "\t\t\tbuildConfigurations = (\n"
            f"\t\t\t\t{debug} /* Debug */,\n"
            f"\t\t\t\t{release} /* Release */,\n"
            "\t\t\t);\n"
            "\t\t\tdefaultConfigurationIsVisible = 0;\n"
            "\t\t\tdefaultConfigurationName = Release;\n"
            "\t\t};"
        )

    section(
        "XCConfigurationList",
        [
            config_list_entry(
                project_config_list, 'PBXProject "TuJi"', config_ids["project_debug"], config_ids["project_release"]
            ),
            config_list_entry(
                app_config_list, 'PBXNativeTarget "TuJi"', config_ids["app_debug"], config_ids["app_release"]
            ),
            config_list_entry(
                test_config_list, 'PBXNativeTarget "TuJiTests"', config_ids["test_debug"], config_ids["test_release"]
            ),
        ],
    )

    pbxproj = (
        "// !$*UTF8*$!\n"
        "{\n"
        "\tarchiveVersion = 1;\n"
        "\tclasses = {\n\t};\n"
        "\tobjectVersion = 56;\n"
        "\tobjects = {\n\n"
        + "\n".join(obj)
        + "\t};\n"
        f"\trootObject = {project_id} /* Project object */;\n"
        "}\n"
    )

    project_dir = ROOT / f"{PROJECT_NAME}.xcodeproj"
    project_dir.mkdir(exist_ok=True)
    (project_dir / "project.pbxproj").write_text(pbxproj, encoding="utf-8", newline="\n")

    workspace_dir = project_dir / "project.xcworkspace"
    workspace_dir.mkdir(exist_ok=True)
    (workspace_dir / "contents.xcworkspacedata").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<Workspace version="1.0">\n'
        '   <FileRef location="self:"></FileRef>\n'
        '</Workspace>\n',
        encoding="utf-8",
        newline="\n",
    )

    scheme_dir = project_dir / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_target_id}"
               BuildableName = "TuJi.app"
               BlueprintName = "TuJi"
               ReferencedContainer = "container:TuJi.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO"
            parallelizable = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_target_id}"
               BuildableName = "TuJiTests.xctest"
               BlueprintName = "TuJiTests"
               ReferencedContainer = "container:TuJi.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
      <MacroExpansion>
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "TuJi.app"
            BlueprintName = "TuJi"
            ReferencedContainer = "container:TuJi.xcodeproj">
         </BuildableReference>
      </MacroExpansion>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "TuJi.app"
            BlueprintName = "TuJi"
            ReferencedContainer = "container:TuJi.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "TuJi.app"
            BlueprintName = "TuJi"
            ReferencedContainer = "container:TuJi.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    (scheme_dir / "TuJi.xcscheme").write_text(scheme, encoding="utf-8", newline="\n")

    print(f"Wrote {project_dir}")
    print(f"App Swift sources: {len(app_swift)}")
    print(f"Test Swift sources: {len(test_swift)}")
    print(f"Resources: {len(resource_paths)}")


if __name__ == "__main__":
    main()
