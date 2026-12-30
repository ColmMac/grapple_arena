#!/usr/bin/env bash
# Every automated check, about a minute altogether.   tools/check.sh          everything
#                                                     tools/check.sh combat   only the test scripts with "combat" in their name
# Needs rojo, lune, stylua and selene on PATH. The test scripts run side by side, JOBS at a time (4 unless set).
# What each script printed is in build/logs.
set -uo pipefail
cd "$(dirname "$0")/.."
only="${1:-}"
logs=build/logs
mkdir -p "$logs"
rm -f "$logs"/*.log "$logs"/*.result
status=0

step() { # name, command...
	local name="$1"
	shift
	if "$@" > "$logs/$name.log" 2>&1; then
		echo "ok    $name"
	else
		echo "FAIL  $name"
		tail -n 25 "$logs/$name.log" | sed 's/^/      /'
		status=1
	fi
}

if ! rojo build -o build/GrappleArena.rbxl > "$logs/build.log" 2>&1; then
	echo "FAIL  rojo build"
	cat "$logs/build.log"
	exit 1
fi
echo "ok    rojo build"
if [ -z "$only" ]; then
	step stylua stylua --check src tests
	step selene selene --allow-warnings src
	warnings=$(grep -oE '^[0-9]+ warnings' "$logs/selene.log" | head -n 1)
	[ "${warnings:-0 warnings}" = "0 warnings" ] || echo "      $warnings (build/logs/selene.log)"
fi

# A test script lists its independent parts in a line like: local PARTS = { "one", "two" }
jobs_list() {
	for file in tests/*.luau tests/*/*.luau; do
		[ -f "$file" ] || continue
		case "$file" in
		tests/harness.luau) continue ;;
		tests/engine/*) [ "$file" = tests/engine/selftest.luau ] || continue ;;
		tests/*/*) head -n 12 "$file" | grep -q "lune run" || continue ;; # helpers in folders are not tests
		esac
		local path="${file%.luau}"
		case "$path" in *"$only"*) ;; *) continue ;; esac
		local parts
		parts=$(sed -n '/^local PARTS = {/,/}/p' "$file" | grep -oE '"[^"]+"' | tr -d '"')
		if [ -n "$parts" ]; then
			for part in $parts; do echo "$path $part"; done
		else
			echo "$path -"
		fi
	done
	if [ -z "$only" ] && [ -f tools/audio/analyse.py ]; then
		echo "audio -"
	fi
}
run_one() {
	local path="$1" part="$2" name start
	name=$(echo "$path-$part" | sed 's|^tests/||; s|/|-|g; s|--$||; s|-$||')
	start=$(date +%s)
	local ok=ok
	if [ "$path" = audio ]; then
		python tools/audio/analyse.py > "$logs/$name.log" 2>&1 || ok=FAIL
	elif [ "$part" = - ]; then
		lune run "$path" > "$logs/$name.log" 2>&1 || ok=FAIL
	else
		lune run "$path" "$part" > "$logs/$name.log" 2>&1 || ok=FAIL
	fi
	echo "$ok $name $(($(date +%s) - start)) $(grep -c 'WAITS' "$logs/$name.log")" > "$logs/$name.result"
}
export -f run_one
export logs
jobs_list | xargs -P "${JOBS:-4}" -L 1 bash -c 'run_one "$1" "$2"' _

waiting=0
for result in "$logs"/*.result; do
	[ -f "$result" ] || continue
	read -r ok name seconds waits < "$result"
	note=""
	if [ "$waits" -gt 0 ]; then
		note="   ($waits groups wait for a part of the game)"
		waiting=$((waiting + waits))
	fi
	printf '%-5s %-28s %3ss%s\n' "$ok" "$name" "$seconds" "$note"
	if [ "$ok" != ok ]; then
		status=1
		grep -E "FAIL|ERROR|rror" "$logs/$name.log" | head -n 12 | cut -c1-400 | sed 's/^/      /'
	fi
done
[ $waiting -gt 0 ] && echo "$waiting groups of checks did not run because a part of the game is still a stub"
if [ $status = 0 ]; then echo "ALL CHECKS PASSED"; else echo "CHECKS FAILED (details in $logs)"; fi
exit $status
