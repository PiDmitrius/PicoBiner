#!/bin/sh
# Compares a PicoBiner config (config.json by default) with the selected Karabiner-Elements profile: every manipulator
# matches exactly one rule, every rule matches the profile or the owner's additions list, every simple device
# modification matches exactly one mouse rule, and every leaf of the source JSON is covered or named not applicable.
# A config without mouse rules reports device modifications as excluded by the owner's decision; pass a config with
# mouse_buttons to check the full profile.
set -eu
[ $# -ge 1 ] && [ $# -le 2 ] || { echo "usage: scripts/karabiner-check.sh KARABINER_JSON [CONFIG_JSON]" >&2; exit 2; }
abs() { case $1 in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }
karabiner=$(abs "$1")
config=$(abs "${2:-$(dirname "$0")/../config.json}")

out=$(jq -r -n --slurpfile k "$karabiner" --slurpfile c "$config" '
def languages: {"com.apple.keylayout.US": "en", "com.apple.keylayout.Russian": "ru"};
def unre: ltrimstr("^") | rtrimstr("$") | gsub("\\\\"; "");
def only($allowed; $what): if (keys - $allowed) == [] then . else error("\($what): unsupported fields \(keys - $allowed)") end;
def kfrom: only(["key_code", "modifiers"]; "from")
  | {key: .key_code, modifiers: (
      if .modifiers == null then []
      else .modifiers | only(["mandatory", "optional"]; "from.modifiers")
        | if (.optional // []) == ["any"] and (.mandatory // []) == [] then "any"
          elif (.optional // []) == [] then (.mandatory | sort)
          else error("from.modifiers: optional other than any") end
      end)};
def kwhen: reduce (.conditions // [])[] as $c ({};
    if $c.type == "frontmost_application_unless" then .except_apps = ($c.bundle_identifiers | map(unre) | sort)
    elif $c.type == "frontmost_application_if" then .apps = ($c.bundle_identifiers | map(unre) | sort)
    elif $c.type == "input_source_if" and ($c.input_sources | length) == 1 and ($c.input_sources[0] | keys) == ["language"]
      then .language = ($c.input_sources[0].language | unre)
    else error("unsupported condition: \($c)") end);
def kaction: if (.to | length) != 1 then error("to: not exactly one action") else .to[0] end
  | only(["key_code", "modifiers", "select_input_source"]; "to")
  | if .select_input_source then (.select_input_source | only(["language"]; "select_input_source") | {language})
    else {key: .key_code, modifiers: ((.modifiers // []) | sort)} end;
def kmanip: only(["conditions", "from", "to", "type"]; "manipulator")
  | if .type != "basic" then error("type \(.type)") else . end
  | {from: (.from | kfrom), when: kwhen, action: kaction};
def ours: {from: {key: .from.key, modifiers: (.from.modifiers | if type == "array" then sort else . end)},
           when: ((.when // {}) | map_values(if type == "array" then sort else . end)),
           action: (if .input_source then {language: languages[.input_source]}
                    else {key: .key.key, modifiers: (.key.modifiers | sort)} end)};
# Owner additions beyond the profile: each must be exactly one rule and must not match any manipulator.
def additions: [
  {name: "Shift+Delete → Command+X",
   rule: {from: {key: "delete_forward", modifiers: ["shift"]},
          when: {except_apps: ["com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.rdc.macos"]},
          action: {key: "x", modifiers: ["left_command"]}}},
  {name: "Shift+Insert → Command+V",
   rule: {from: {key: "insert", modifiers: ["shift"]},
          when: {except_apps: ["com.microsoft.rdc.macos"]},
          action: {key: "v", modifiers: ["left_command"]}}}];
def identity: .action.key == .from.key and .action.modifiers == [] and .from.modifiers == [];
def na($leaf):
  if $leaf | test("^global\\.") then "Karabiner application setting; PicoBiner has no GUI or updater"
  elif $leaf | test("^profiles\\.[0-9]+\\.complex_modifications\\.parameters\\.") then "timing; no manipulator uses to_if_alone, to_if_held_down, to_delayed_action or simultaneous keys"
  elif $leaf | test("^profiles\\.[0-9]+\\.devices\\.[0-9]+\\.manipulate_caps_lock_led$") then "LED is not managed; Caps Lock is remapped to F18 and does not turn the LED on"
  elif $leaf | test("^profiles\\.[0-9]+\\.virtual_hid_keyboard\\.") then "no virtual keyboard; key codes follow the physical keyboard type in macOS"
  elif $leaf | test("^profiles\\.[0-9]+\\.(name|selected)$") then "single profile, nothing to select"
  else null end;
def covered($leaf):
  $leaf | test("^profiles\\.[0-9]+\\.(complex_modifications\\.rules\\.[0-9]+\\.(description|manipulators\\..*)|devices\\.[0-9]+\\.(identifiers|simple_modifications)\\..*)$");

$k[0] as $K | $c[0] as $C
| ($K.profiles | map(.selected) | indices(true)) as $selected
| (if ($selected | length) != 1 then error("exactly one selected profile is required") else $selected[0] end) as $p
| $K.profiles[$p] as $profile
| [$C.rules[] | ours] as $our
| (if $C | has("mouse_buttons") then $C.mouse_buttons | (if type == "array" then . else error("mouse_buttons: expected an array") end) else [] end) as $mouse
| [$profile.complex_modifications.rules | to_entries[] | .value.description as $d
   | .value.manipulators | to_entries[] | {d: $d, mi: .key, n: (.value | kmanip)}] as $km
| [$km[] | . as $m | [$our | to_entries[] | select(.value == $m.n) | .key] as $hits
   | if ($m.n | identity) and $hits == [] then {line: "OK   \($m.d) [\($m.mi)]: identity, no rule needed"}
     elif ($hits | length) == 1 then {line: "OK   \($m.d) [\($m.mi)] → $.rules[\($hits[0])]", rule: $hits[0]}
     else {line: "FAIL \($m.d) [\($m.mi)]: \($hits | length) matches"} end] as $res
| [additions[] | . as $a | [$our | to_entries[] | select(.value == $a.rule) | .key] as $hits
   | if ($km | any(.n == $a.rule)) then {line: "FAIL addition \($a.name): already in the profile"}
     elif ($hits | length) == 1 then {line: "OK   addition \($a.name) → $.rules[\($hits[0])]", rule: $hits[0]}
     else {line: "FAIL addition \($a.name): \($hits | length) matches"} end] as $add
| [$res[], $add[] | .rule // empty] as $used
| [$profile.devices // [] | .[] | .identifiers as $id | (.simple_modifications // [])[]
   | {vendor_id: $id.vendor_id, product_id: $id.product_id, from: .from.pointing_button,
      to: (if (.to | length) == 1 then .to[0].pointing_button else null end)}] as $dm
| [$K | paths(type != "object" and type != "array") | map(tostring) | join(".")] as $leaves
| ($res[] | .line),
  ($add[] | .line),
  ($our | to_entries[] | select(.key as $i | $used | any(. == $i) | not) | "FAIL $.rules[\(.key)]: not in the profile"),
  (if $C.excluded_apps != [] then "FAIL $.excluded_apps: the profile excludes no applications" else empty end),
  ($dm[] | . as $w | if $w.from == null or $w.to == null
     then "FAIL device \($w.vendor_id):\($w.product_id): unsupported modification, only one pointing button to another"
     elif $mouse == []
     then "EXCL device \($w.vendor_id):\($w.product_id) \($w.from) → \($w.to): excluded by owner decision, mouse rules are optional"
     elif ($mouse | map(select(. == $w)) | length) == 1
     then "OK   device \($w.vendor_id):\($w.product_id) \($w.from) → \($w.to) → $.mouse_buttons"
     else "FAIL device \($w.vendor_id):\($w.product_id) \($w.from): not in the config" end),
  ($mouse[] | . as $w | select($dm | any(. == $w) | not) | "FAIL $.mouse_buttons \($w): not in the profile"),
  ($leaves[] | . as $leaf | select(covered($leaf) | not)
   | if na($leaf) then "N/A  \($leaf): \(na($leaf))" else "FAIL \($leaf): not covered" end),
  "TOTAL profile \"\($profile.name)\": rules \($profile.complex_modifications.rules | length), manipulators \($km | length), additions \(additions | length), device modifications \($dm | length)\(if $mouse == [] and $dm != [] then " (excluded)" else "" end), JSON leaves \($leaves | length) (covered \([$leaves[] | select(covered(.))] | length)); config: rules \($C.rules | length), mouse rules \($mouse | length)"
')
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q '^FAIL'; then exit 1; fi
