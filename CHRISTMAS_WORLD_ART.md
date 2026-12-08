# Christmas world artwork

Created with the built-in image-generation tool for the existing Focus Mission student theme. These are 3D-style rendered sprite atlases, animated by Flutter; no 3D runtime, AI calls or remote image service runs in the student app.

Saved project assets:

- `assets/images/christmas/santa-poses.png`: sixteen expressions, greetings, gait and working poses.
- `assets/images/christmas/santa-activities.png`: sixteen grounded activity poses including actual sitting, cocoa, list, ornaments, carrots, lifting, carrying and shovelling.
- `assets/images/christmas/friends-poses.png`: twelve elf poses and four bunny poses.

Generation prompts (production specifications):

1. A square transparent 4-by-4 equal-cell sprite atlas of one consistent warm, rounded, 3D clay-style Santa in crimson velvet with a luminous white beard and black boots. Full body in every cell, consistent scale and boot baseline, transparent gutters, no text or backdrop. Row-major poses: happy idle, blink, high wave, mid wave; friendly busy, surprised, puzzled, tired; mildly annoyed, playfully grumpy folded arms, relaxed, left-foot walk; right-foot walk, shovel down, shovel lift, carry red gift with gold ribbon. No frightening expressions, floating heads or cropped boots.
2. A matching transparent 4-by-4 equal-cell atlas: first twelve cells one green-clothed 3D elf, last four cells one white fluffy bunny with a red scarf and festive hat. Elf poses: idle, blink, wave, shy, mischievous, busy, surprised, worried, left/right walking, left/right walking with the same red-gold gift. Bunny poses: alert sitting, crouching, hopping, sleeping. Fixed scale, full silhouettes, transparent gutters, no background, floor, shadows, text or grid.
3. A companion transparent 4-by-4 equal-cell activity atlas preserving the reference Santa's identity, material, camera and boot baseline. Poses: seated on a wooden stool with knees bent, seated holding cocoa, seated sipping cocoa, checking list, looking up from list, reaching with ornament, lowering ornament, crouching with carrot, extending carrot, talking gesture, lifting large red-gold box, left/right walk carrying that same box, shovelling down/up, thumbs up. Physically plausible props and full grounded bodies, no text, floors or background.
4. Transparency correction of the first atlas: remove every pale studio rectangle and haze outside the Santa/prop silhouettes, preserve all sixteen poses and exact equal-cell positions, leave actual alpha transparency including between sprites, retain clean beard edges, no shadows, backdrop or checkerboard.

The Flutter scene reserves its own snowy ledge and draws contact shadows under the boots. Staff choose the animation ceiling; local settings may reduce it. Artwork and decorative presents never change student rewards or learning progression.
