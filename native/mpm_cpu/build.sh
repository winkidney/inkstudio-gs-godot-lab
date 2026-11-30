#!/usr/bin/env bash
set -euo pipefail

src="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
out="$src/../../godot/realtime/.mpm_cpu"
tmp="$(mktemp -d -t ink-mpm-cpu.XXXXXX)"
trap 'rm -rf -- "$tmp"' EXIT

if [[ "$(uname -sm)" != "Linux x86_64" ]]; then
	printf '%s\n' 'The MPM CPU candidate currently builds for Linux x86_64.' >&2
	exit 1
fi

# Generate the ABI from the same Godot executable that will load the module.
(
	cd "$tmp"
	XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" \
		"${INK_GODOT_BIN:-godot}" --headless --dump-gdextension-interface --dump-extension-api
)
python3 -I "$src/make_abi.py" "$tmp/extension_api.json" > "$tmp/mpm_abi.hpp"

"${CXX:-c++}" -std=c++20 -O3 -DNDEBUG -ffp-contract=off -Wall -Wextra \
	-fPIC -fvisibility=hidden -shared -I"$tmp" "$src/extension.cpp" "$src/mpm_solver.cpp" "$src/burn_presenter.cpp" \
	-o "$tmp/libink_mpm_cpu.so"

mkdir -p -- "$out"
install -m 755 "$tmp/libink_mpm_cpu.so" "$out/libink_mpm_cpu.so"
cat > "$out/ink_mpm_cpu.gdextension" <<'EOF'
[configuration]
entry_symbol = "ink_mpm_cpu_init"
compatibility_minimum = "4.7"

[libraries]
linux.x86_64 = "res://realtime/.mpm_cpu/libink_mpm_cpu.so"
EOF
