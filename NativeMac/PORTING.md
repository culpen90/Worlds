# Native port parity contract

Worlds is an open-ended history-simulation sandbox. The native port preserves
that identity and does not invent a win/loss campaign.

## Runtime architecture

- `WorldsCore`: deterministic terrain, climate, population, culture, polity,
  event, decision, mod, and persistence systems. This target has no UI or
  Unity dependency.
- `WorldsRenderer`: Metal/Core Graphics map and globe rendering.
- `WorldsMac`: SwiftUI/AppKit application state, native windows, commands,
  file panels, editor tools, inspectors, and accessibility.
- `WorldsCoreTests`: generation, simulation, persistence, and compatibility
  tests.

## Full parity acceptance bar

- Seeded and heightmap world generation with terrain, temperature, rainfall,
  drainage, biomes, layers, and regions.
- Population, migration, culture, language, clan, tribe, territory,
  prominence, relationship, discovery, event, decision, and action systems.
- The Base 0.3.4 mod content and compatible external mod loading.
- Flat and globe views, the three base views, and all non-debug analytical
  overlays.
- Map editing tools with undo/redo and regeneration.
- Guided factions, focused polities, event navigation, and selection requests.
- Eight simulation speeds, pause/resume, save/load/autosave/recovery, legacy
  `.plnt` import, heightmap import, and PNG export.
- Native Mac menus, Command-key shortcuts, mouse/trackpad interaction,
  scalable layout, Retina assets, keyboard focus, and VoiceOver labels.
- Deterministic golden tests and save/reload continuation tests.

The Unity application is a temporary reference oracle only and is never part
of the native app bundle.
