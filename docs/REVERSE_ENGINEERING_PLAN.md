# Reverse Engineering & Format Discovery Plan

## Objective
Discover project structure through controlled black-box experiments using projects created and exported by the user in Alight Motion. The goal is a reliable parser/generator, not a full application clone.

## Boundaries
- Use user-created/exported samples.
- Keep original exports unchanged and work on copies.
- Do not bypass authentication, DRM, licensing, or access controls.
- Do not assume file extension, container, or XML schema before inspection.
- Do not decompile the app as the default discovery method.

## Step 1 — Baseline
Create and export:
1. Empty project.
2. Project with one image.
3. Project with one video.
4. Project with one audio track.
5. Project with two layers.

Record app version, device/OS, export method, extension, file size/hash, detected file/container format, and media embedding/reference behavior.

## Step 2 — One-variable experiments
Start from the same baseline and change one property at a time:
- Add one layer or rename a layer.
- Change position, scale, rotation, opacity.
- Add one keyframe to one property.
- Change easing/interpolation.
- Add one effect, then change one parameter.
- Add one transition.
- Add/remove one media asset.

Export after every change. Compare structurally, not only as text. Treat timestamps/random IDs as volatile only after repeated evidence.

## Step 3 — Effect catalogue
For each effect, record exact UI name, app version, minimal project, before/after exports, one-parameter-at-a-time changes, screenshots, observed defaults/ranges/units, layer compatibility, and effect stacking order.

## Step 4 — Keyframe/easing catalogue
Test one vs two keyframes, linear vs available easing, duration/frame rate, position/scale/rotation/opacity, and boundary behavior. Never infer units or interpolation encoding from one sample.

## Step 5 — Media dependencies
Determine whether media is embedded or external, how assets are referenced, whether paths are relative/absolute/app-managed, and what happens when media is missing. Never drop unknown asset references.

## Step 6 — Version profiles
Repeat representative fixtures after app updates. Maintain separate compatibility profiles if structure or behavior differs.

## Evidence record
Each finding needs: finding ID, app version/device, input/output hashes, steps, structural diff, screenshot/visual observation, interpretation, confidence, and limitations.

## Validation levels
- L0: file readable.
- L1: XML well-formed (if applicable).
- L2: parser round-trips known and unknown structures safely.
- L3: generated file passes structural invariants.
- L4: imports in target Alight Motion version.
- L5: expected visual result confirmed.

Never call L1/L3 output fully compatible.
