# GlyphRevealLabel

Per-character rolling reveal Label for Godot 4.

Each character lives in its own masked cell. First a glyph with a random orientation (0 / 90 / 180 / 270) and a random flip fades in. Then it rolls `roll_count` times: the old glyph rolls out of the mask while the new one rolls in at the same time, and the incoming direction is never opposite to the outgoing one, so the two glyphs never collide. The last roll brings in the upright, unflipped glyph and settles. With `infinite` enabled the text never settles until you call `stop()`.

The component extends `Label`: `text`, alignment, font, font size, color and line spacing all follow Label and the theme, so `add_theme_font_override` and `LabelSettings` work as usual. The final state is pixel-identical to a plain `Label` with the same font and size.

## Features

- Extends `Label` — theme-driven font, size, color and alignment.
- Explicit lifecycle: `generate()`, `play()`, `appear()`, `generate_and_play()`, `stop()`, `skip()`.
- Four easing types (linear, ease in, ease out, ease in-out) plus an optional `Curve`.
- Deterministic roll sequences: the same text and seed always produce the same animation.
- Multi-line text, wrapping by `max_width`, left / center / right alignment, per-character and per-line stagger.
- Infinite rolling, settled on demand with `stop()`.

## Installation

1. Copy `addons/glyph_reveal_label` into your project (or extract the release zip into the project root).
2. Enable **GlyphRevealLabel** in Project Settings → Plugins.
3. Drag `addons/glyph_reveal_label/glyph_reveal_label.tscn` into a scene.

## Quick start

```gdscript
@onready var label: GlyphRevealLabel = $GlyphRevealLabel

func show_title() -> void:
	label.generate_and_play("Chapter 1\nDoor")

func show_without_rolling() -> void:
	label.generate("Chapter 1\nDoor")
	label.appear()   # fade in, then hold on the scrambled first glyph
```

## Exported properties

### Basics

| Property | Default | Description |
| --- | --- | --- |
| `text` | — | Label's own property. Setting it generates one character node per character, hidden until `play()` or `appear()`. |
| `horizontal_alignment` | Center | Label's own property: left / center / right (FILL is treated as center). |
| `speed` | 1.0 | Playback speed multiplier. |
| `ease_type` | Ease in-out | Linear / ease in / ease out / ease in-out. |
| `roll_count` | 4 | Number of rolls before the final upright roll. |
| `infinite` | false | Keep rolling forever until `stop()`. |

### Advanced (Timeline / Easing / Random / Layout)

| Property | Default | Description |
| --- | --- | --- |
| `fade_duration` | 0.25 | Fade-in time of the first scrambled glyph (seconds). |
| `hold_duration` | 0 | How long to hold after the fade-in before rolling (seconds). |
| `roll_duration` | 0.18 | Duration of a single roll (seconds). |
| `final_duration` | 0.30 | Duration of the last roll that brings in the upright glyph (seconds). |
| `char_stagger` | 0 | Start delay between neighbouring characters (seconds). |
| `line_stagger` | 0 | Extra start delay per line (seconds). |
| `ease_curve` | empty | `Curve`; overrides `ease_type` when set. |
| `ease_transition` | `TRANS_CUBIC` | Transition family used by `ease_type`. |
| `random_seed` | 0 | The same seed reproduces the same orientations, flips and directions. |
| `final_entry_any_direction` | true | Allow the final roll to enter from any direction; when off it obeys the same rule as the other rolls. |
| `max_width` | 0 | Wrap width in pixels; 0 disables wrapping. |
| `pixel_font` | false | Use nearest-neighbour filtering for pixel fonts. |
| `auto_play` | false | Play automatically when the node enters the tree. |

## Methods and signals

| Member | Description |
| --- | --- |
| `generate(text)` | Remove the old character nodes and rebuild for `text`; hidden until played. |
| `play(from_start := true)` | Show and play; generates from the current `text` first if needed. |
| `appear()` | Appear without playing: only the fade-in runs, then it holds on the scrambled first glyph; no `finished`. |
| `generate_and_play(text)` | `generate()` followed by `play()`. |
| `stop()` | In infinite mode, stop adding rolls and finish with the final upright roll; otherwise the same as `skip()`. |
| `skip()` | Jump to the final state. |
| `finished` | Emitted once when the text settles; not emitted while rolling infinitely or by `appear()`. |
| `elapsed` / `progress` | External drive entry points (seconds / 0..1); `progress` only means something in finite mode. |
| `rebuild()` | Re-layout and rebuild all character nodes. |

## Notes

- Glyphs are drawn in a single flat color, so Label outline and shadow settings are not reflected.
- No BBCode, rich text or per-character colors; no bidirectional text, ligatures, combining marks or emoji sequences; spaces only advance the layout.
- `autowrap_mode` does not take part in layout (the component forces it off); use `max_width` to wrap.
- `text` is a native Label property without a setter: changes are picked up by polling, so there is a one-frame delay; calling `generate()` has no delay.
- The base Label's own drawing is disabled (`visible_characters = 0`); glyphs are drawn by the internal character nodes.
- Tested with Godot 4.7.2 on Vulkan (Forward+). The Compatibility (OpenGL) renderer and very long texts have not been benchmarked.

## 中文说明

继承 Label 的文本组件：字符以随机朝向淡入，连续滚动换字后落定；支持无限滚动与四种缓动。

每个字符格带遮罩：先淡入随机朝向（0/90/180/270）与随机翻转的字形，再滚动 roll_count 次——旧字形滚出、新字形同时滚入，进场方向不与该次离场方向相反——最后滚进正朝向字形落定。开启 infinite 后永不落定，stop() 才补一次终态滚动。

**安装**：把 `addons/glyph_reveal_label` 拷进工程并启用插件，拖入 `glyph_reveal_label.tscn`。

**基础参数**：`text`、对齐（Label 原生）、`speed`（默认 1）、`ease_type`（线性/缓入/缓出/缓入缓出）、`roll_count`（默认 4）、`infinite`。

**高级参数**：时间轴 `fade_duration` / `hold_duration` / `roll_duration` / `final_duration` / `char_stagger` / `line_stagger`；缓动 `ease_curve` / `ease_transition`；随机 `random_seed` / `final_entry_any_direction`；排版 `max_width` / `pixel_font` / `auto_play`。

**方法**：`generate(text)`、`play()`、`appear()`（只播淡入后停住）、`generate_and_play(text)`、`stop()`、`skip()`、`finished` 信号、`elapsed` / `progress`。

**限制**：不支持 BBCode 与逐字符变色，空格只占位；换行用 `max_width`；改 `text` 有一帧延迟。实测 Godot 4.7.2 / Vulkan。

## License

MIT — see [LICENSE](LICENSE).
