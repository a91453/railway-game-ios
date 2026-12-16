"""Shared case-insensitive substring scan for the contract audits."""

from hashlib import sha256

# Lowercase character count and SHA-256 of the lowercase UTF-8 text.
FORBIDDEN = {
    7: {
        "1cbf210b6cbdbd79f827be578d1eaf2a67b472a8737d6e06d3ed64d53a20074f",
        "3e44fb009899c0f900c1e74cd803b171d70a5d799d2cc933898d78e8d5fc17ca",
        "5417c33c30485a58aac0f84ea961a29460018a1adb35592417044805b480a8dd",
    },
    10: {
        "f61da7737b17e650fa3577f91e3fc0c1b98a97458f57fc39fb6d9e698bf3becc",
    },
    11: {
        "0e5eb0388d51fc8230c8df656c37f6069a3dd9ebc25b94db20850a91a410fcf3",
    },
    12: {
        "39e5435f9b7deb93c1276c98f782fac857980051d5c93fe5fb4ad4058e18c578",
    },
    14: {
        "3746c3dcb20db10af1794461b21d7a89f94c313079a5dc2f563ae3a8b427a9ea",
    },
    18: {
        "324f83d7070fc7a238a52f180cd29115414af220083335b19f91c101aea7c038",
        "e71771a8d380ba1229c3c5df50eabe06f02782b556dc537a03cd525c2d31851b",
    },
    22: {
        "234e10b8c4affd3a5617b3df8ba6407865e5b7ca891c8ba44eae1cd854cb8215",
    },
    25: {
        "f37d4f807483f06e3dbd3642f73f40c723aead238fa288ceba37b84d9845d02d",
    },
}


def contains_forbidden(text, digests=FORBIDDEN):
    text = text.lower()
    for size, hashes in digests.items():
        for start in range(len(text) - size + 1):
            if sha256(text[start:start + size].encode("utf-8")).hexdigest() in hashes:
                return True
    return False


# A harmless word in each audit's own source, for testing the file scans.
TEST_DIGESTS = {8: {sha256(b"decision").hexdigest()}}
