"""Find the preceding release, comparing V and v tags by version, not prefix."""

import re
import subprocess
import sys

current = tuple(map(int, sys.argv[1].split(".")))
tags = subprocess.check_output(["git", "tag", "--merged", "HEAD"], text=True)
versions = {}
for tag in tags.splitlines():
    if re.fullmatch(r"[vV][0-9]+\.[0-9]+\.[0-9]+", tag):
        version = tuple(map(int, tag[1:].split(".")))
        if version < current:
            versions[version] = tag
if versions:
    print(versions[max(versions)])
