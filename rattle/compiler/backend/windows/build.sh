#!/usr/bin/env bash
# Run under WSL from the Windows checkout. Only build tools run here.
set -euo pipefail
root=$(pwd)
repo=$(cd "$(dirname "$0")/../../../.." && pwd)
rev=$(git -C "$repo" rev-parse HEAD)
base=$(git -C "$repo" rev-parse HEAD:rattle/compiler/syntax)
work=${RATTLE_BUILD:-$HOME/.cache/rattle-win64}/$base
src=rattle/compiler/backend/windows
mkdir -p "$work"
exec 9>"$work/lock"
flock 9
if [[ ! -e $work/extracted ]]; then
    git -C "$repo" archive "$rev" rattle antt ':!antt/mathlib' | tar -C "$work" -xf -
    touch "$work/extracted"
fi
if [[ ! -x $work/antt-bin ]]; then
    (cd "$work/antt"; cargo build --locked --release -p antt)
    cp "$work/antt/target/release/antt" "$work/antt-bin"
fi

export ANTT_CACHE_DIR=$work/cache
mkdir -p "$work/$src/src" "$work/objects"
cp "$repo/$src/antt-project.json" "$work/$src/"
cp "$repo/$src/src/Lib.antt" "$work/$src/src/"
cd "$work/$src"
"$work/antt-bin" check src/Lib.antt
key=$(sha256sum src/Lib.antt antt-project.json "$work/antt-bin" | sha256sum | cut -c1-24)
export work key root
# Each module is a separate evaluation. Python only quotes ASCII input and
# decodes AnTT's printed string. All syntax and lowering are handled by AnTT.
emit_unit() {
    local input=$1 id path
    id=$(sha256sum "$root/$input" | cut -c1-32)
    path=$work/objects/$key-$id
    if [[ ! -e $path.inc ]]; then
        echo "Rattle  $input" >&2
        mkdir -p "$path/src"
        sed -e 's/"name": "RattleWindows"/"name": "WinBuild"/' \
            -e "s|\"mounts\": {|\"mounts\": { \"RattleWindows\": \"$PWD\",|" \
            -e "s|\"\.\./|\"$PWD/../|g" antt-project.json > "$path/antt-project.json"
        {
            echo 'from RattleWindows use compile'
            echo 'from Prim.Native.String use String'
            echo 'pub output : String'
            printf 'output = compile '
            python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1], encoding="ascii").read()))' "$root/$input"
        } > "$path/src/Lib.antt"
        "$work/antt-bin" nf --whole --step-limit 400000000000 --memory-limit 6GiB "$path/src/Lib.antt" output \
            | python3 -c 'import sys,json; print(json.load(sys.stdin))' > "$path.new"
        if grep -q '#error' "$path.new"; then
            echo "Cannot lower $input" >&2
            grep -B 2 -A 2 '#error' "$path.new" >&2
            return 1
        fi
        mv "$path.new" "$path.inc"
    fi
}
export -f emit_unit
printf '%s\0' "$@" | xargs -0 -n1 -P3 bash -euo pipefail -c 'emit_unit "$1"' _
{
    "$work/antt-bin" nf --whole src/Lib.antt prelude | python3 -c 'import sys,json; print(json.load(sys.stdin))'
    for input in "$@"; do
        id=$(sha256sum "$root/$input" | cut -c1-32)
        printf '#line 1 "%s"\n' "$input"
        cat "$work/objects/$key-$id.inc"
    done
} > "$root/out/windows.i"
