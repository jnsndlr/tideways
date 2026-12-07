#!/usr/bin/env bash
# Exercise the same Git comparison and pinned tools used for pull requests.
set -euo pipefail
checker="$(cd "$(dirname "$0")/../../tools" && pwd)/check_gdscript.py"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init --quiet
printf 'extends Node\n\n\nfunc legacy():\n\tvar BadName=1\n' > sample.gd
write_chooser() {
  printf 'extends Node\n\n\nfunc choose(value: int) -> int:\n'
  for ((i=1; i<=$1; i++)); do
    printf '\tif value == %s:\n\t\treturn %s\n' "$i" "$i"
  done
  printf '\treturn 0\n'
}
write_chooser 5 > chooser.gd
git add sample.gd chooser.gd
git -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m baseline
check() { uv run --locked --script "$checker" --base HEAD; }

write_long_script() {
  printf 'extends Node\n'
  for ((i=1; i<=$1; i++)); do
    printf '# Existing line %s\n' "$i"
  done
  printf '# %s\n' "$2"
}
write_long_script 1010 "Original end" > long.gd
git add long.gd
git -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m length
write_long_script 1008 "Changed end" > long.gd
check
write_long_script 1011 "Original end" > long.gd
if check > output; then
  echo "Growth above the existing file length was accepted" >&2
  exit 1
fi
grep -F 'long.gd:' output | grep -F 'max-file-lines'
git restore long.gd

# gdformat inserts two blank lines after extends, taking this base across 1,000.
write_long_script 996 "Original end" > format_only.gd
printf 'func example() -> int:\n\treturn 1\n' >> format_only.gd
git add format_only.gd
git -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m formatter-base
{ printf 'extends Node\n\n\n'; git show HEAD:format_only.gd | tail -n +2; } > format_only.gd
check
cp format_only.gd newly_oversized.gd
sed 's/return 1/return 2/' newly_oversized.gd > format_only.gd
if check > output; then
  echo "A changed return value or a new oversized file escaped the length check" >&2
  exit 1
fi
grep -F 'format_only.gd:' output | grep -F 'max-file-lines'
grep -F 'newly_oversized.gd:' output | grep -F 'max-file-lines'
git restore format_only.gd
rm newly_oversized.gd

printf '\n\nfunc added() -> int:\n\treturn 1\n' >> sample.gd
check
write_chooser 6 > chooser.gd
printf 'extends Node\n\n\nfunc new_rule():\n\tvar BadName=1\n' > new_rule.gd
if check > output; then
  echo "New lint and formatting violations were accepted" >&2
  exit 1
fi
grep -F 'max-returns' output
grep -F 'function-variable-name' output
grep -F 'gdformat expects different formatting' output

# The production and test callers have independent per-member allowances.
git restore chooser.gd sample.gd
rm new_rule.gd
mkdir -p scripts tests
cat > scripts/owner.gd <<'GD'
class_name Owner
extends RefCounted

var _count := 0


func _value() -> int:
	return self._count
GD
cat > scripts/client.gd <<'GD'
extends RefCounted

var _count := 0


func sample(owner: Owner) -> int:
	return owner._value() + _count
GD
git add scripts
git -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m owner
cat >> scripts/owner.gd <<'GD'


func own_value() -> int:
	return self._count + _value()
GD
cat > scripts/client.gd <<'GD'
extends RefCounted

var _count := 0


func sample(_owner: Owner) -> int:
	return self._count
GD
check
cat > tests/client_test.gd <<'GD'
extends RefCounted


func sample(owner: Owner) -> int:
	# owner._count in a comment or string is not an access.
	var description := "owner._count"
	return owner._count + owner._value() + description.length()
GD
if check > output; then
  echo "New private accesses in tests used a production allowance" >&2
  exit 1
fi
grep -F 'tests/client_test.gd:' output | grep -F 'cross-script private access _count increased from 0 to 1'
grep -F 'tests/client_test.gd:' output | grep -F 'cross-script private access _value increased from 0 to 1'
