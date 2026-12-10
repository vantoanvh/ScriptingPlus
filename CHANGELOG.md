# Changelog

## 2.0.0

Scripting+ 2.0 is a complete remake. Pretty much everything has been rebuilt, from the interface to the engine behind auto completion and imports. There's also a built-in code formatter now!

### Performance

| Operation | 1.x | 2.0 | Improvement |
|---|---|---|---|
| Processing an edit | 202 ms | 0.007 ms | ~30,000× |
| Accepting an import | 202 ms | 0.24 ms | ~840× |
| Auto completion | 38–188 ms | 0.06–3.8 ms | Usually ~700× |
| Opening a script | 226 ms | 29 ms | ~8× |
| Reading script structure | 226 ms | 27 ms | ~8× |
| Memory per large script | 5.6 MB | 1.2–1.6 MB | ~4× less |

- Scripts are now cached and updated line by line instead of reading the entire script on every edit.
- The project index only updates objects that have changed.
- Much faster searching and matching for auto completion.
- Changing settings only rebuilds the necessary caches.
- Better handling of large scripts.

*These benchmarks were done outside Studio using the same machine and scripts. Actual performance in Studio may vary.*

### Interface

The entire interface has been remade using Roblox's UI Styling and Transitions.

- New responsive sidebar with grouped tabs and item counts.
- Search, descriptions and reset options for each setting.
- Remade controls, dropdowns, dialogs and tooltips.
- Remade Quick Access, Custom Services, Snippets and Themes pages.
- Snippet editor with syntax highlighting and auto indentation.
- Custom definitions can be reordered by dragging.
- Live preview for themes.
- Smoother animations and fixed scrollbar layout shifting.
- Light and dark themes that follow Studio.
- New About tab and Reset All option.

### Added

- **Formatter**: follows StyLua's formatting rules and custom syntax rewrites
  - Customizable formatting and optional syntax rewrites. (Auto `local` -> `const`, `if local` or such)
  - Formatting twice won't change the result.
  - Support for function attributes.
  - Format toolbar button and bindable shortcut.
- **Custom definitions**: create your own auto completions, imports and specify which script contexts they appear in.
- **Require aliases**: support for `.config` aliases (`@Alias/Path`).
- **`@noinline`** auto completion.
- Settings for which services are scanned and document size limits.
- Option to use PlayerGui paths instead of StarterGui.
- Duplicate names are now checked across definitions, aliases and snippets.

### Other changes

- Import edits are validated before being applied.
- Auto completion no longer offers outdated results while the project index is updating.
- Settings from 1.x are automatically migrated to 2.0.