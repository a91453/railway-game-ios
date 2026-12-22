"""The game's own regions and border portals (GameCore's `RegionID` and
`BorderPortalCatalog`, decision 1245), read out of its Swift source, for
every region's map pack tools (moved out of
`tools/kansai-map/kansai_contracts.py`, decision 1839, which still gives
them by the same names). Standard library only.
"""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
import box_geometry as box

REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
CONTRACTS_SWIFT = os.path.join(REPO, "Sources", "GameCore", "World", "MultiRegionContracts.swift")


def swift_contracts(path=CONTRACTS_SWIFT):
    with open(path, encoding="utf-8") as f:
        return f.read()


def region_ids(swift=None):
    """`RegionID`'s cases as GameCore declares them: {case: raw value},
    in order."""
    swift = swift_contracts() if swift is None else swift
    body = re.search(r"public enum RegionID\b[^{]*\{(.*?)\n\s*///[^\n]*\n\s*public var ", swift, re.S)
    if not body:
        raise ValueError("RegionID is not declared as it was")
    out = {}
    for name, raw in re.findall(r"^\s*case (\w+)(?:\s*=\s*\"([^\"]+)\")?\s*$", body.group(1), re.M):
        out[name] = raw or name
    return out


def portal_catalog(swift=None):
    """`BorderPortalCatalog.japan` as GameCore declares it, each portal as
    its JSON (`BorderPortalSpec`'s coding keys): places in ten-millionths
    of a degree."""
    swift = swift_contracts() if swift is None else swift
    names = region_ids(swift)
    pattern = re.compile(
        r'portal\(\s*"([^"]+)"\s*,\s*\.(\w+)\s*,\s*\.(\w+)\s*,\s*(-?[\d_]+)\s*,\s*(-?[\d_]+)\s*,\s*heading:\s*(\d+)\s*,'
        r'\s*\[([^\]]*)\]\s*,\s*tunnel:\s*(nil|"[^"]*")\s*,\s*kmh:\s*(\d+)\s*\)', re.S)
    out = []
    for name, a, b, lat, lon, heading, systems, tunnel, kmh in pattern.findall(swift):
        portal = {
            "id": name, "fromRegion": names[a], "toRegion": names[b],
            "latitude": int(lat.replace("_", "")), "longitude": int(lon.replace("_", "")),
            "headingDegrees": int(heading), "systemIDs": re.findall(r'"([^"]+)"', systems),
        }
        if tunnel != "nil":
            portal["tunnelSectionID"] = tunnel.strip('"')
        portal["handoverSpeedLimitKmh"] = int(kmh)
        out.append(portal)
    if not out:
        raise ValueError("BorderPortalCatalog is not declared as it was")
    return out


def portals_touching(region, catalog):
    return [p for p in catalog if region in (p["fromRegion"], p["toRegion"])]


def neighbours(region, catalog, names):
    """As `BorderPortalCatalog.neighbours(of:)`: each region across one of
    the region's portals, once, in `RegionID`'s order."""
    across = {p["toRegion"] if p["fromRegion"] == region else p["fromRegion"] for p in portals_touching(region, catalog)}
    return [raw for raw in names.values() if raw in across]


def heading_leaving(portal, region):
    """As `BorderPortalSpec.heading(leaving:)`."""
    return portal["headingDegrees"] if portal["fromRegion"] == region else (portal["headingDegrees"] + 180) % 360


def portal_point(portal):
    return (box.degrees(portal["longitude"]), box.degrees(portal["latitude"]))
