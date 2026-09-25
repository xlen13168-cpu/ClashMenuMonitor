"""Portable release audit; never reads a user's live Clash configuration."""
import os
import re
from public_files import public_files

patterns = [rb"gh[pousr]_[A-Za-z0-9]{20,}", rb"github_pat_[A-Za-z0-9_]{20,}",
            rb"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----"]
home = os.path.expanduser("~").encode()
count = 0
for path in public_files():
    data = path.read_bytes()
    if (len(home) > 5 and home in data) or any(re.search(pattern, data) for pattern in patterns):
        raise SystemExit("FAIL public-source privacy audit; offending content withheld")
    count += 1
print(f"PASS {count} allowlisted public files; no literal local home path or recognized credential patterns")
