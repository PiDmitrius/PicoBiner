# PicoBiner key names

Generated from the table in `Sources/Core/Keys.swift`; `scripts/test.sh` checks that this file matches it.
Code is the macOS virtual key code (kVK). Intrinsic flags are set by the system for the key itself: on input their presence or absence does not affect matching, on output they are set.

## Keys

| Name | Aliases | Code | Intrinsic flags | Note |
|---|---|---|---|---|
| `a` |  | 0x00 |  |  |
| `b` |  | 0x0B |  |  |
| `c` |  | 0x08 |  |  |
| `d` |  | 0x02 |  |  |
| `e` |  | 0x0E |  |  |
| `f` |  | 0x03 |  |  |
| `g` |  | 0x05 |  |  |
| `h` |  | 0x04 |  |  |
| `i` |  | 0x22 |  |  |
| `j` |  | 0x26 |  |  |
| `k` |  | 0x28 |  |  |
| `l` |  | 0x25 |  |  |
| `m` |  | 0x2E |  |  |
| `n` |  | 0x2D |  |  |
| `o` |  | 0x1F |  |  |
| `p` |  | 0x23 |  |  |
| `q` |  | 0x0C |  |  |
| `r` |  | 0x0F |  |  |
| `s` |  | 0x01 |  |  |
| `t` |  | 0x11 |  |  |
| `u` |  | 0x20 |  |  |
| `v` |  | 0x09 |  |  |
| `w` |  | 0x0D |  |  |
| `x` |  | 0x07 |  |  |
| `y` |  | 0x10 |  |  |
| `z` |  | 0x06 |  |  |
| `1` |  | 0x12 |  |  |
| `2` |  | 0x13 |  |  |
| `3` |  | 0x14 |  |  |
| `4` |  | 0x15 |  |  |
| `5` |  | 0x17 |  |  |
| `6` |  | 0x16 |  |  |
| `7` |  | 0x1A |  |  |
| `8` |  | 0x1C |  |  |
| `9` |  | 0x19 |  |  |
| `0` |  | 0x1D |  |  |
| `return_or_enter` |  | 0x24 |  |  |
| `escape` |  | 0x35 |  |  |
| `delete_or_backspace` |  | 0x33 |  |  |
| `tab` |  | 0x30 |  |  |
| `spacebar` |  | 0x31 |  |  |
| `hyphen` |  | 0x1B |  |  |
| `equal_sign` |  | 0x18 |  |  |
| `open_bracket` |  | 0x21 |  |  |
| `close_bracket` |  | 0x1E |  |  |
| `backslash` | `non_us_pound` | 0x2A |  | macOS maps HID 0x32 (non_us_pound) to the same code |
| `semicolon` |  | 0x29 |  |  |
| `quote` |  | 0x27 |  |  |
| `grave_accent_and_tilde` |  | 0x32 |  | swapped with non_us_backslash by macOS on ISO keyboards |
| `comma` |  | 0x2B |  |  |
| `period` |  | 0x2F |  |  |
| `slash` |  | 0x2C |  |  |
| `non_us_backslash` |  | 0x0A |  | ISO § / <> |
| `caps_lock` |  | 0x4F | fn | remapped to F18 (UserKeyMapping) while running; f18 is then unavailable in the configuration |
| `f1` |  | 0x7A | fn |  |
| `f2` |  | 0x78 | fn |  |
| `f3` |  | 0x63 | fn |  |
| `f4` |  | 0x76 | fn |  |
| `f5` |  | 0x60 | fn |  |
| `f6` |  | 0x61 | fn |  |
| `f7` |  | 0x62 | fn |  |
| `f8` |  | 0x64 | fn |  |
| `f9` |  | 0x65 | fn |  |
| `f10` |  | 0x6D | fn |  |
| `f11` |  | 0x67 | fn |  |
| `f12` |  | 0x6F | fn |  |
| `f13` |  | 0x69 | fn |  |
| `f14` |  | 0x6B | fn |  |
| `f15` |  | 0x71 | fn |  |
| `f16` |  | 0x6A | fn |  |
| `f17` |  | 0x40 | fn |  |
| `f18` |  | 0x4F | fn | code is taken by Caps Lock when the configuration uses caps_lock |
| `f19` |  | 0x50 | fn |  |
| `f20` |  | 0x5A | fn |  |
| `help` | `insert` | 0x72 | fn, help | Insert on PC keyboards |
| `home` |  | 0x73 | fn |  |
| `page_up` |  | 0x74 | fn |  |
| `delete_forward` |  | 0x75 | fn |  |
| `end` |  | 0x77 | fn |  |
| `page_down` |  | 0x79 | fn |  |
| `left_arrow` |  | 0x7B | fn, keypad |  |
| `right_arrow` |  | 0x7C | fn, keypad |  |
| `down_arrow` |  | 0x7D | fn, keypad |  |
| `up_arrow` |  | 0x7E | fn, keypad |  |
| `keypad_0` |  | 0x52 | keypad |  |
| `keypad_1` |  | 0x53 | keypad |  |
| `keypad_2` |  | 0x54 | keypad |  |
| `keypad_3` |  | 0x55 | keypad |  |
| `keypad_4` |  | 0x56 | keypad |  |
| `keypad_5` |  | 0x57 | keypad |  |
| `keypad_6` |  | 0x58 | keypad |  |
| `keypad_7` |  | 0x59 | keypad |  |
| `keypad_8` |  | 0x5B | keypad |  |
| `keypad_9` |  | 0x5C | keypad |  |
| `keypad_period` |  | 0x41 | keypad |  |
| `keypad_asterisk` |  | 0x43 | keypad |  |
| `keypad_plus` |  | 0x45 | keypad |  |
| `keypad_num_lock` |  | 0x47 | keypad | Clear |
| `keypad_slash` |  | 0x4B | keypad |  |
| `keypad_enter` |  | 0x4C | keypad |  |
| `keypad_hyphen` |  | 0x4E | keypad |  |
| `keypad_equal_sign` |  | 0x51 | keypad |  |
| `keypad_comma` |  | 0x5F | keypad | JIS |
| `international1` |  | 0x5E |  | JIS _ (ro) |
| `international3` |  | 0x5D |  | JIS ¥ |
| `japanese_eisuu` |  | 0x66 |  | JIS 英数 |
| `japanese_kana` |  | 0x68 |  | JIS かな |
| `application` |  | 0x6E |  | context menu; intrinsic flags not verified |
| `volume_increment` |  | 0x48 |  | only keyboards that send kVK_VolumeUp; Apple media keys are system events and are not intercepted |
| `volume_decrement` |  | 0x49 |  | as volume_increment |
| `mute` |  | 0x4A |  | as volume_increment |

## Modifiers

Sided names work in input and output, and as an output key (a modifiers-only action). Unsided names work in input only and mean left, right or both. A modifier is never an input key.

| Name | Code |
|---|---|
| `left_control` | 0x3B |
| `right_control` | 0x3E |
| `left_shift` | 0x38 |
| `right_shift` | 0x3C |
| `left_option` | 0x3A |
| `right_option` | 0x3D |
| `left_command` | 0x37 |
| `right_command` | 0x36 |
| `shift` | unsided |
| `control` | unsided |
| `option` | unsided |
| `command` | unsided |

## Not supported

| Name | Code | Reason |
|---|---|---|
| fn | 0x3F | Fn/Globe is handled by the system; not supported in input or output |
| caps_lock (native code) | 0x39 | Caps Lock arrives as F18 after the remapping; without it the system toggles the case lock |

## Mouse buttons

`button3` … `button32`: button3 is the middle button. Left and right buttons (button1, button2) are not intercepted.
