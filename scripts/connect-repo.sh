#!/bin/bash
# Connects Sonic's auto-updater (Sparkle), release script, and About links to a GitHub repository.
#
# Usage:
#   scripts/connect-repo.sh <owner/repo>
#   scripts/connect-repo.sh https://github.com/<owner>/<repo>[.git]
#   scripts/connect-repo.sh git@github.com:<owner>/<repo>[.git]
#   scripts/connect-repo.sh                  # auto-detect from `git remote get-url origin`
set -euo pipefail
cd "$(dirname "$0")/.."

RAW="${1:-}"
if [ -z "$RAW" ]; then
    RAW="$(git remote get-url origin 2>/dev/null || true)"
    if [ -z "$RAW" ]; then
        echo "Usage: scripts/connect-repo.sh <owner/repo>" >&2
        echo "No git remote 'origin' found to auto-detect from." >&2
        exit 1
    fi
fi

# Normalise SSH/HTTPS/bare GitHub URLs into owner/repo, validate strictly,
# and update Info.plist, scripts/release.sh, and Sources/AboutViews.swift atomically
# (all checks complete before any file is written).
RESULT="$(python3 -I - "$RAW" <<'EOF'
import os, plistlib, re, sys, tempfile

raw = sys.argv[1].strip()
repo = raw
for prefix in (
    "https://github.com/",
    "http://github.com/",
    "git@github.com:",
    "github.com/",
):
    if repo.startswith(prefix):
        repo = repo[len(prefix):]
        break
else:
    m = re.match(r"^ssh://git@github\.com(?::\d+)?/(.+)$", repo)
    if m:
        repo = m.group(1)

# Strip trailing slashes before and after stripping .git.
repo = repo.rstrip("/")
if repo.endswith(".git"):
    repo = repo[:-4]
repo = repo.rstrip("/")

if not re.match(r"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", repo):
    sys.exit(f"Invalid GitHub repository: '{raw}' (expected owner/repo or GitHub URL)")

owner, name = repo.split("/", 1)
if owner in (".", "..") or name in (".", ".."):
    sys.exit(f"Invalid GitHub repository: '{raw}' (owner and repo cannot be '.' or '..')")

feed_url = f"https://github.com/{repo}/releases/latest/download/appcast.xml"

# --- Read and transform ALL files before writing any of them ---

with open("Info.plist", "rb") as f:
    plist = plistlib.load(f)
plist["SUFeedURL"] = feed_url
plist["SUEnableAutomaticChecks"] = True
plist["SUAutomaticallyUpdate"] = True
plist_bytes = plistlib.dumps(plist, fmt=plistlib.FMT_XML, sort_keys=True)

with open("scripts/release.sh", "r", encoding="utf-8") as f:
    release_text = f.read()
release_new, rc = re.subn(r"^REPO=.*$", f"REPO={repo}", release_text, count=1, flags=re.MULTILINE)
if rc != 1:
    sys.exit("Could not find REPO=... line in scripts/release.sh")

with open("Sources/AboutViews.swift", "r", encoding="utf-8") as f:
    about_text = f.read()
about_new, c1 = re.subn(
    r'static let source = URL\(string: "https://github\.com/[^"]+"\)!',
    f'static let source = URL(string: "https://github.com/{repo}")!',
    about_text,
    count=1,
)
about_new, c2 = re.subn(
    r'static let changes = URL\(string: "https://github\.com/[^"]+/blob/main/CHANGELOG\.md"\)!',
    f'static let changes = URL(string: "https://github.com/{repo}/blob/main/CHANGELOG.md")!',
    about_new,
    count=1,
)
if c1 != 1 or c2 != 1:
    sys.exit("Could not update source/changes URLs in Sources/AboutViews.swift")

# --- Atomic write helper ---
def write_atomic(path, data, mode=None):
    directory = os.path.dirname(path) or "."
    fd, tmp = tempfile.mkstemp(prefix=".connect-repo-", dir=directory)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise

write_atomic("Info.plist", plist_bytes, os.stat("Info.plist").st_mode)
write_atomic("scripts/release.sh", release_new.encode("utf-8"), os.stat("scripts/release.sh").st_mode)
write_atomic("Sources/AboutViews.swift", about_new.encode("utf-8"), os.stat("Sources/AboutViews.swift").st_mode)

pubkey = str(plist.get("SUPublicEDKey", "")).strip()
print(f"{repo}\n{feed_url}\n{pubkey}")
EOF
)"

REPO="$(printf '%s\n' "$RESULT" | sed -n '1p')"
FEED_URL="$(printf '%s\n' "$RESULT" | sed -n '2p')"
PUBKEY="$(printf '%s\n' "$RESULT" | sed -n '3p')"

echo "Connected Sonic auto-updates to: https://github.com/$REPO"
echo "  SUFeedURL: $FEED_URL"
if [ -z "$PUBKEY" ]; then
    echo "  WARNING: SUPublicEDKey in Info.plist is empty."
    echo "  Generate one with: Vendor/Sparkle-*/bin/generate_keys --account com.rajadityaaa23.sonic"
else
    echo "  SUPublicEDKey: configured"
fi
echo ""
echo "Next steps:"
if git remote get-url origin >/dev/null 2>&1; then
    echo "  1. git remote set-url origin https://github.com/$REPO.git"
else
    echo "  1. git remote add origin https://github.com/$REPO.git"
fi
echo "  2. ./build.sh"
echo "  3. scripts/release.sh --publish"
