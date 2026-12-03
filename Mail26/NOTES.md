# Mail26 — what is done and what is not

## Done (0.1.0)

- Bottom toolbar: a LiquidAss `LGLiveBackdropView` capsule is inserted behind
  Mail's own toolbar. Apple's toolbar is never resized, moved or re-parented,
  so every button keeps its own action.
- Floating style: the capsule is inset from the screen edges and fully
  rounded (`floating` pref, on by default).
- Search field: a capsule glass is drawn behind whatever Mail uses as its
  search input (matched by class, not by name).
- Navigation bar: round glass behind the round bar buttons.
- LiquidAss integration: when LiquidAss is installed the capsule *is*
  LiquidAss's own glass (via `shared/NanoGlass.h`), so its blur setting
  applies. `LGCompat` (`shared/LGCompat.h`) stops the two stacking.
- Without LiquidAss the capsule falls back to a plain `UIBlurEffect`, so
  nothing is invisible.
- Debug box (three-finger toggle) reports which view was matched as the
  toolbar, its height, and whether LiquidAss glass is available.

## Not done yet — needs a hierarchy dump

The iOS 26 Mail bottom bar is a **different layout**, not just a different
colour:

```
(filters, blue)   Filter name / type   (search)   (compose)
```

Rebuilding that means hiding Apple's toolbar items and creating our own.
That is unsafe to write blind, because:

1. **Class names are unknown.** On iOS 16 every Mail private framework under
   `/System/Library/PrivateFrameworks/` is a resource-only stub — the code
   lives in the dyld shared cache, so `strings` on the framework finds
   nothing. Confirmed on the device.
2. **The filter label** ("All / Unread / Flagged…") comes from Mail's own
   filter state. Reading it needs the private filter model, not just views.
3. **Removing toolbar items** breaks Mail's `UINavigationController` item
   bookkeeping and the swipe-back gesture unless done very carefully.

### How to get the dump

Install **FLEXing** (repo `https://repo.chariz.com`), open Mail, shake the
device, choose *View Hierarchy*, and grab:

- the class name and frame of the bottom bar container
- the class names of the three buttons, in order
- whether the bar is `UINavigationController.toolbar` or a standalone view

Paste that here and the rebuild can be written.

## Building

```
cd Mail26 && make package FINALPACKAGE=1
```

`ARCHS = arm64e` on purpose: Mail is an Apple app, so an arm64-only dylib
will not load.
