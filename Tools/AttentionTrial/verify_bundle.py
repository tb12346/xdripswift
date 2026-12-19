"""Read-only identity/isolation check for a built trial app; no health access."""
import plistlib
from pathlib import Path
import argparse


def verify(app, phone_only=False):
    def read(path):
        with path.open("rb") as stream:
            return plistlib.load(stream)

    main = read(app / "Info.plist")
    bundle_id = main["CFBundleIdentifier"]
    assert bundle_id.endswith(".xdripswift.attentiontrial"), "Wrong trial identity"
    assert main["CFBundleDisplayName"] == "Attention Trial", "Wrong display name"
    expected_group = "group." + bundle_id
    assert main["AppGroupIdentifier"] == expected_group, "Shared storage not isolated"
    assert main["AppGroupIdentifierTrio"] == expected_group + ".isolated-therapy", "Therapy group not isolated"
    assert main["DisableLoopShare"] == "YES", "Outward OS-AID sharing not blocked"
    schemes = [s for item in main["CFBundleURLTypes"] for s in item["CFBundleURLSchemes"]]
    assert schemes == ["xdrip-attention-trial"], "URL scheme collision"
    embedded = sorted(app.glob("PlugIns/*.appex/Info.plist")) + sorted(app.glob("Watch/*.app/Info.plist")) + sorted(app.glob("Watch/*.app/PlugIns/*.appex/Info.plist"))
    if phone_only:
        assert not list(app.glob("Watch/*.app")), "Phone-only build must not embed a Watch app"
        assert len(embedded) == 2, "Expected both iOS extensions"
    else:
        assert len(embedded) == 4, "Expected all four existing embedded app/extension bundles"
    for path in embedded:
        info = read(path)
        assert info["CFBundleIdentifier"].startswith(bundle_id + "."), "Extension identity collision"
        if "AppGroupIdentifier" in info:
            assert info["AppGroupIdentifier"] == expected_group, "Extension group collision"
        if "MainAppURLScheme" in info:
            assert info["MainAppURLScheme"] == schemes[0], "Widget link collision"
        if "WKCompanionAppBundleIdentifier" in info:
            assert info["WKCompanionAppBundleIdentifier"] == bundle_id, "Watch pairing collision"
    print(f"Trial app and {len(embedded)} embedded bundles have isolated identities, groups and links.")
    print("This checks bundle metadata, not signing entitlements, delivery or clinical behaviour.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--phone-only", action="store_true", help="Require the free phone trial's two iOS extensions and no Watch app")
    args = parser.parse_args()
    verify(args.app, phone_only=args.phone_only)
