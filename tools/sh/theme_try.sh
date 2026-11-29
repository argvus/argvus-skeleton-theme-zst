#!/usr/bin/env bash
# Tries the theme of this repository on the running ARGVUS desktop without
# building a package: it is installed as a theme of the user, under
# ${XDG_DATA_HOME:-~/.local/share}/argvus/themes/<id>/, with its wallpapers.
#
# Usage: tools/sh/theme_try.sh install|remove
#   make try     installs it (again after every edit) and checks it
#   make untry   removes it
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

die() {
	printf 'error: %s\n' "$1" >&2
	exit 1
}

# The theme directory of this repository: exactly one under src/.
theme_dir() {
	local dirs=("$ROOT_DIR"/src/usr/share/argvus/themes/*/)
	[[ ${#dirs[@]} -eq 1 && -f "${dirs[0]}theme.toml" ]] || \
		die "expected exactly one theme under src/usr/share/argvus/themes/"
	printf '%s\n' "${dirs[0]%/}"
}

# Copy packaged images beside the user theme and rewrite the copied manifest.
install_wallpapers() {
	python3 -I - "$ROOT_DIR/src" "$1" <<'PYTHON'
import json
from pathlib import Path
import re
import shutil
import sys
import tomllib

source_root = Path(sys.argv[1])
target = Path(sys.argv[2])
manifest = target / "theme.toml"
original = manifest.read_text(encoding="utf-8")
data = tomllib.loads(original)
wallpaper_root = Path("/usr/share/backgrounds/argvus")


def local_wallpaper(value):
    path = Path(value)
    if not path.is_relative_to(wallpaper_root):
        return value
    if ".." in path.parts:
        raise SystemExit(f"invalid packaged wallpaper path: {value}")
    relative = Path("wallpapers/packaged") / path.relative_to(wallpaper_root)
    output = target / relative
    output.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_root / path.relative_to("/"), output)
    return relative.as_posix()


replacement = {}
if "wallpaper" in data:
    replacement["wallpaper"] = local_wallpaper(data["wallpaper"])
if "wallpapers" in data:
    replacement["wallpapers"] = [local_wallpaper(path) for path in data["wallpapers"]]
expected = replacement.copy()
replacement = {key: value for key, value in replacement.items() if value != data[key]}

# Replace complete TOML assignments, including multiline arrays and comments.
lines = original.splitlines(keepends=True)
index = 0
while index < len(lines) and replacement:
    match = re.match(r"^[ \t]*(wallpapers?)[ \t]*=", lines[index])
    if not match or match[1] not in replacement:
        index += 1
        continue
    key = match[1]
    for end in range(index + 1, len(lines) + 1):
        try:
            parsed = tomllib.loads("".join(lines[index:end]))
        except tomllib.TOMLDecodeError:
            continue
        if parsed.get(key) == data[key]:
            value = json.dumps(replacement.pop(key), ensure_ascii=False)
            lines[index:end] = [f"{key} = {value}\n"]
            break
    index += 1
if replacement:
    raise SystemExit("expected top-level wallpaper and wallpapers assignments")
updated = "".join(lines)
rendered = tomllib.loads(updated)
if any(rendered.get(key) != value for key, value in expected.items()):
    raise SystemExit("could not update the wallpaper paths")
manifest.write_text(updated, encoding="utf-8")
PYTHON
}

source_dir="$(theme_dir)"
id="$(basename -- "$source_dir")"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
target="$data_home/argvus/themes/$id"

case "${1:-}" in
install)
	command -v python3 >/dev/null 2>&1 || die "python3 is required to install a test theme"
	if [[ -f "/usr/share/argvus/themes/$id/theme.toml" ]]; then
		printf 'warning: an installed package already ships the theme "%s"; it wins over\n' "$id" >&2
		printf '         this copy until you remove it or choose another ID.\n' >&2
	fi
	rm -rf -- "$target"
	mkdir -p -- "$target"
	cp -a -- "$source_dir/." "$target/"
	install_wallpapers "$target"
	printf 'Installed the theme "%s" in %s\n' "$id" "$target"
	if command -v argvus >/dev/null 2>&1; then
		argvus theme check "$target"
		printf 'Apply it with:  argvus theme apply %s\n' "$id"
		printf 'After each edit, run make try again, then apply it again.\n'
	else
		printf 'argvus is not installed here; apply the theme on an ARGVUS desktop.\n'
	fi
	;;
remove)
	[[ -d "$target" ]] || { printf 'The theme "%s" is not installed in %s\n' "$id" "$target"; exit 0; }
	active="${XDG_CONFIG_HOME:-$HOME/.config}/argvus/data/.active-theme"
	if [[ -f "$active" ]] && [[ "$(sed -n 1p "$active")" == "$id" || "$(sed -n 1p "$active")" == "$id-float" ]]; then
		die "the theme \"$id\" is active; apply another theme first (argvus theme apply argvus-dark)"
	fi
	rm -rf -- "$target"
	printf 'Removed %s\n' "$target"
	;;
*)
	printf 'usage: %s install|remove\n' "${0##*/}" >&2
	exit 2
	;;
esac
