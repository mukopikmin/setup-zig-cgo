#!/usr/bin/env bash
set -euo pipefail

cd -- "$1"
suffix=
programs=(basic c cpp)
if [[ $2 == windows-x64 ]]; then
  suffix=.exe
else
  programs+=(rust-basic rust-native-dependency)
fi
for name in "${programs[@]}" sqlite; do
  chmod +x "$name$suffix"
done
for name in "${programs[@]}"; do
  result=$("./$name$suffix")
  [[ $result == 42 ]]
done
database="smoke-$$.db"
result=$("./sqlite$suffix" "$database")
[[ $result == 'SQLite works' ]]
test -s "$database"
printf 'Native execution and SQLite read/write passed for %s.\n' "$2"
