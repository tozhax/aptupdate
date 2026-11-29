#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$DIR")"
DOMAIN="plasma_applet_hadbilen.aptupdate.plasmoid"

cd "$ROOT_DIR"

echo "Extracting strings to translate/template.pot..."
xgettext --from-code=UTF-8 -C --qt \
    --keyword=i18n \
    --keyword=i18nc:1c,2 \
    --keyword=i18np:1,2 \
    -o "translate/template.pot" \
    hadbilen.aptupdate.plasmoid/contents/ui/*.qml \
    hadbilen.aptupdate.plasmoid/contents/ui/components/*.qml \
    hadbilen.aptupdate.plasmoid/contents/ui/config/*.qml \
    hadbilen.aptupdate.plasmoid/contents/service/*.qml \
    hadbilen.aptupdate.plasmoid/contents/config/*.qml

for po in translate/*.po; do
    [ -f "$po" ] || continue
    lang=$(basename -- "$po" .po)
    if [[ ! "$lang" =~ ^[a-zA-Z0-9_@]+$ ]]; then
        echo "ERROR: Invalid locale name derived from $po: $lang" >&2
        exit 1
    fi
    echo "Updating $po..."
    msgmerge -U --backup=none "$po" "translate/template.pot"
    out_dir="hadbilen.aptupdate.plasmoid/contents/locale/$lang/LC_MESSAGES"
    mkdir -p "$out_dir"
    echo "Compiling $po -> $out_dir/$DOMAIN.mo..."
    msgfmt --check -o "$out_dir/$DOMAIN.mo" "$po"
done

echo "Done!"
