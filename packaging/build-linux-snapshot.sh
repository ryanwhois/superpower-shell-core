#!/usr/bin/env bash
# Build inside the native Linux filesystem to preserve the modes recorded by Git.
set -euo pipefail
archive=$1
output_dir=$2
workspace=$(mktemp -d)
trap 'rm -rf -- "$workspace"' EXIT
tar -xf "$archive" -C "$workspace"
OUTPUT_DIR="$output_dir" bash "$workspace/linux/build-linux-package.sh"
version=$(tr -d '[:space:]' < "$workspace/VERSION")
package="$output_dir/superpower-shell-$version-linux.tar.gz"
# Read the verified product after relocating it to a separate directory.
verified="$workspace/verify"
mkdir "$verified"
tar -xzf "$package" -C "$verified"
while IFS= read -r -d '' file; do
    relative=${file#"$verified"/}
    [[ "$relative" == '.sps-core-distribution' ]] && continue
    cmp -- "$file" "$workspace/$relative"
done < <(find "$verified" -type f -print0)
