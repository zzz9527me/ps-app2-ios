"""Check native target membership and scheme wiring without claiming an Xcode build."""
import json
import plistlib
import sys
from pathlib import Path
from xml.etree import ElementTree

IOS = Path(__file__).resolve().parents[1]
PROJECT = IOS / "NikonPhoto.xcodeproj"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check(project, package):
    objects = project["objects"]
    root = objects[project["rootObject"]]
    targets = {objects[key]["name"]: key for key in root["targets"]}
    require(set(targets) == {"NikonPhoto", "NikonPhotoTests", "NikonPhotoUITests"}, "Native targets")
    app = objects[targets["NikonPhoto"]]

    def settings(owner):
        identifiers = objects[owner["buildConfigurationList"]]["buildConfigurations"]
        return {objects[key]["name"]: objects[key]["buildSettings"] for key in identifiers}

    shared = settings(root)
    for name, identifier in targets.items():
        target = objects[identifier]
        folder, = [objects[key] for key in target["fileSystemSynchronizedGroups"]]
        require(folder["path"] == name and (IOS / name).is_dir(), f"Unexpected folder for {name}")
        if name == "NikonPhoto":
            exclusions = [objects[key] for key in folder["exceptions"]]
            require(any(identifier == item["target"] and "Info.plist" in item["membershipExceptions"]
                        for item in exclusions), "Info.plist would be copied as a resource")
        else:
            require(any(objects[key]["target"] == targets["NikonPhoto"]
                        for key in target["dependencies"]), f"Missing app dependency for {name}")
        for config in ("Debug", "Release"):
            values = {**shared[config], **settings(target)[config]}
            for key, expected in (("TARGETED_DEVICE_FAMILY", "1"), ("SWIFT_VERSION", "6.0"),
                                  ("IPHONEOS_DEPLOYMENT_TARGET", "18.0")):
                require(str(values[key]) == expected, f"{name} {config} {key}")
            if name == "NikonPhoto":
                require(values["INFOPLIST_FILE"] == "NikonPhoto/Info.plist", "Plist path")
            elif name == "NikonPhotoTests":
                require("NikonPhoto.app/" in values["TEST_HOST"], "Unit test host")
            else:
                require(values["TEST_TARGET_NAME"] == "NikonPhoto", "UI test host")

    phases = {objects[key]["isa"]: objects[key] for key in app["buildPhases"]}
    for phase in ("PBXSourcesBuildPhase", "PBXResourcesBuildPhase"):
        require(not phases[phase]["files"], "Review explicit files outside synchronized app folder")
    package_id, = root["packageReferences"]
    require(objects[package_id]["relativePath"] == "Packages/PhotoCore", "Local package")
    linked = {objects[key]["productRef"] for key in phases["PBXFrameworksBuildPhase"]["files"]}
    require(linked == set(app["packageProductDependencies"]), "Unlinked dependency")
    require(all(objects[key]["package"] == package_id for key in linked), "Unexpected package")
    products = {objects[key]["productName"] for key in linked}
    require(products == {p["name"] for p in package["products"]} == {"ImageCore", "PhotoDomain"},
            "Unexpected products")
    modules = {target["name"]: target for target in package["targets"]}
    require(modules["ImageCore"]["target_dependencies"] == ["PhotoDomain"], "ImageCore deps")
    require(not modules["PhotoDomain"].get("target_dependencies"), "PhotoDomain deps")
    resources = modules["ImageCoreTests"]["resources"]
    require(len(resources) == 1 and resources[0]["path"].endswith("Fixtures/manifest.json"),
            "Bundle only the fixture manifest")
    for name in sorted(products):
        require(not modules[name].get("resources") and modules[name]["type"] == "library", name)
    for folder in (IOS / "NikonPhoto", IOS / "Packages/PhotoCore/Sources"):
        for path in sorted(folder.rglob("*")):
            if not path.is_file():
                continue
            require(not path.is_symlink() and path.suffix not in {".key", ".p12", ".pem", ".p8"},
                    f"Review production member {path.name}")
            if path.suffix == ".swift":
                code = path.read_text(encoding="utf-8")
                for marker in ("FixtureCatalog", "import Testing", "import XCTest"):
                    require(marker not in code, f"Test code in {path.name}")
            print("Production input:", path.relative_to(IOS))

    scheme = ElementTree.parse(PROJECT / "xcshareddata/xcschemes/NikonPhoto.xcscheme")
    require(scheme.find("ProfileAction").get("buildConfiguration") == "Release", "Profile")
    expected = {name for name, module in modules.items() if module["type"] == "test"}
    expected.update(set(targets) - {"NikonPhoto"})
    enabled = set()
    for ref in scheme.findall(".//BuildableReference"):
        name = ref.get("BlueprintName")
        container = "NikonPhoto.xcodeproj" if name in targets else "Packages/PhotoCore"
        require(ref.get("ReferencedContainer") == "container:" + container, name)
        require(ref.get("BlueprintIdentifier") == targets.get(name, name), name)
    for test in scheme.findall(".//TestableReference"):
        if test.get("skipped") == "NO":
            enabled.add(test.find("BuildableReference").get("BlueprintName"))
    require(enabled == expected, f"Unexpected test selection {enabled}")

    purposes = {"NSBluetoothAlwaysUsageDescription", "NSLocalNetworkUsageDescription",
                "NSPhotoLibraryAddUsageDescription"}
    info = plistlib.loads((IOS / "NikonPhoto/Info.plist").read_bytes())
    require(all(info.get(key) for key in purposes), "Missing permission descriptions")
    require(not {"NSPhotoLibraryUsageDescription", "NSBonjourServices"} & info.keys(),
            "Review additional permissions")
    for locale in ("en", "zh-Hans"):
        strings = IOS / "NikonPhoto/Resources" / (locale + ".lproj") / "InfoPlist.strings"
        text = strings.read_text(encoding="utf-8")
        require(all(f'"{key}"' in text for key in purposes), f"Missing {locale} descriptions")
    print("3 native targets, 2 local products, 4 test targets and 2 localizations verified.")


if __name__ == "__main__":
    check(*(json.loads(Path(path).read_text(encoding="utf-8")) for path in sys.argv[1:]))
