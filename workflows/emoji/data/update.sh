#!/bin/zsh
set -euo pipefail

cd "${0:A:h}"

unicode=https://unicode.org/Public/emoji/latest/emoji-test.txt
cldr=https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json

curl -fsSL "$unicode" -o emoji-test.txt

for language in en de; do
    curl -fsSL "$cldr/cldr-annotations-full/annotations/$language/annotations.json" -o "cldr-$language.json"
    curl -fsSL "$cldr/cldr-annotations-derived-full/annotationsDerived/$language/annotations.json" -o "cldr-$language-derived.json"
done

grep -m1 '^# Version' emoji-test.txt
