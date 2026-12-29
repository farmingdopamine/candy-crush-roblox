#!/usr/bin/env bash
# Validates the project: formatting, linting, Lune tests, and the Rojo build.
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"

if [[ -d "$HOME/.rokit/bin" ]]; then
	export PATH="$HOME/.rokit/bin:$PATH"
fi

for tool in stylua selene lune rojo; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		printf 'error: %s not found; run `rokit install` first\n' "$tool" >&2
		exit 1
	fi
done

shopt -s nullglob
test_files=(tests/*.luau)
if ((${#test_files[@]} == 0)); then
	printf 'error: no Lune tests found in tests/*.luau\n' >&2
	exit 1
fi

# Keep independent checks running and report every failure at the end.
failures=()
run_check() {
	if ! "$@"; then
		failures+=("$*")
	fi
}

printf 'Checking formatting...\n'
run_check stylua --check src tests

printf 'Linting...\n'
run_check selene src tests

for test_file in "${test_files[@]}"; do
	printf 'Running %s...\n' "$test_file"
	run_check lune run "$test_file"
done

printf 'Building Rojo project...\n'
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT
run_check rojo build default.project.json --output "$build_dir/candy-crush.rbxlx"

if ((${#failures[@]})); then
	printf 'Failed checks:\n' >&2
	printf '  %s\n' "${failures[@]}" >&2
	exit 1
fi

printf 'All checks passed.\n'
