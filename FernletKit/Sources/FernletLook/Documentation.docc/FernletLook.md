# ``FernletLook``

Fernlet's look, shared by the Fernlet and Coach apps: colours, pixel sprites and dish art.

## Overview

The approved pixel-world look as plain values and small views, so a second app can wear it without
linking the umbrella `FernletKit` product. Nothing here reads a store, a photo, a place or a health
value: callers hand in a name or a sprite and get a picture back.

The module has its own library product and depends on `FernletFoundation`, `FernletDomainModel`
(`Macros`, for ``DishMacroLead``) and `FernletUI` (the frame rule's hairline). App files that use it
say `import FernletLook`; the app builds with member import visibility, so a typealias cannot stand in.

### Invariants

- **Tokens never change.** The raw values of ``WorldWood`` and ``WorldAccent`` and the two keys in
  ``WorldAppColors`` are stored on people's devices. They are never renamed and never localized.
- **Names localize from this module.** The wood and accent names read this module's own string catalog
  (`bundle: .module`). Without that argument they would show English in every language.
- **One copy of each drawing.** ``DishPictures`` holds the pictures that the app's stamps and place
  buildings share with dishes, and ``DishArt/Tint`` the wall colours; the app reads them from here.
- **Sprites are data.** A ``WorldSprite`` is rows of keys and a palette. There are no image files, so
  no resource lookup can miss. ``WorldSpriteView`` is the one place that draws them.
- **Decorative to VoiceOver.** The element that carries a sprite says what it means.

### Position relative to the walls

On the **S3 wall**: a portable, non-walled target. It must depend on no `Private*` store, no
`AIProviders`, no `CloudKitSync`, no module that holds HealthKit, and never on `WorldMapStore`, which
holds location history. The companion background refresh may not import it.

The drawings are reserved under `ARTWORK-LICENSE.md`; the code is under the Mozilla Public License 2.0.

### What stays in the app

- `WorldTheme` and `worldDesignLanguage()`: they name the app's panels and draw its companion on sheets.
- `WorldSharedPieces`: prompts and the logged strip, which read `FernletStore`.
- `WorldPlaceBuildingArt` and `WorldStampArt`: they are keyed by place kinds and silly stats.
- The sprite tables one app feature owns, such as the closet, household and passport ones.

### Platforms

The module builds for iOS 27 and native macOS 26 (it is in the package's `MacReady` product, which
`Scripts/macos-build-check.sh` builds). ``WorldPalette`` builds its adaptive colours through FernletUI's
four-sided `Color`, so no file here names UIKit or AppKit.

## Topics

### Colours

- ``WorldPalette``
- ``WorldAppColors``
- ``WorldAppColorChoice``
- ``WorldWood``
- ``WorldWoodTones``
- ``WorldAccent``
- ``WorldAccentTones``
- ``WorldAppColorsSource``

### Sprites

- ``WorldSprite``
- ``WorldSprites``
- ``WorldSpriteView``
- ``WorldSpriteVariant``
- ``WorldHeartFill``
- ``WorldPlaqueIcon``
- ``SettingsIconPlaque``

### Food and dishes

- ``FoodSprites``
- ``RecipeIngredientArt``
- ``DishArt``
- ``DishMacroLead``
- ``DishPictures``
