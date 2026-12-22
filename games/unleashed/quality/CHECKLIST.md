# Unleashed review checklist (DESIGN.md section 7A)

Answer every question **yes** or **no** from the screenshots alone (`build/review/contact_sheet_*.png` and the single captures beside it; the style reference is `build/style/showcase_*`). Any **no** is a failed check: write the screenshot file name and what you see. "Not shown" is allowed only when no screenshot covers the question; list it so the builder adds the capture.

Make the captures with `quality/capture.gd` (see its header) on both renderers. Shapes: wide 16:9 (1600 x 900), phone landscape (844 x 390 dp at 2x), phone portrait (390 x 844 dp at 2x). Add tablet and 21:9 captures before release.

## A. Every screen (menus, HUD, results, garage, dialogs)

Answer per screen and per shape.

1. Is every word set in Inter or Barlow Condensed (no other typeface, no engine default face)?
2. Is every text size one of 12, 14, 17, 22, 30 or 44 at 1x, in only two weights per face?
3. Are titles in capitals only where the style sets them (display roles and overlines), and is all other text in sentence case?
4. Is every string real and final: no lorem, TODO, "test", debug values, placeholder names or "coming soon" (except the Online tile)?
5. Are numbers that change (times, speeds, places, money) in tabular figures, so they do not shift sideways?
6. Are the only interface colours white, near-black (and its three surface steps), ember, teal and the five level colours, with level colours only on badges, cards and the garage?
7. Is every icon from the game's set (2 point strokes, square ends), white on dark or near-black on white, with no emoji or font symbols?
8. Do edges line up on the 8 point grid, with gaps that repeat (no near-misses of 1 to 3 points)?
9. Are corners either 8 (panels) or fully round (pills), and nothing else?
10. Is everything inside the safe area (24 dp on phones, 48 dp on desktop), with nothing under a notch or rounded corner?
11. Is every touch target at least 48 x 48 dp with at least 8 dp between targets on phone shapes?
12. Is there exactly one primary (ember) action per screen, and is it the obvious next step?
13. Is the focused item clearly marked (white ring) when the screen is driven by keys or a pad?
14. Does every text fit: no overflow, no cut words, no ellipsis on a key word, no overlap, with room for the longest expected string?
15. Is every state designed where it can occur (empty, loading, error, locked, new), with locked items saying how to unlock them?
16. Are pictures and car renders sharp and at their own aspect ratio (no stretching, no soft upscaling, no jagged edges)?
17. Does the screen look finished at 100% and still read at 50% size (hierarchy clear from a thumbnail)?
18. Does it look like the same game as the style reference and the already approved screens, side by side?

Motion (answer from a screen recording when one is attached, else "not shown"):

19. Does every press answer within 50 ms, and every screen change take 180 to 280 ms on the one easing curve?
20. Does nothing pop in without a transition?

## B. Race views (HUD over the track)

21. Is information flat and unlit, in ember (Charge), teal (boost) and white only?
22. Is the HUD readable over both the brightest and darkest parts of the track at phone size?
23. Do position, lap and time hold still as digits change (tabular figures)?
24. Are touch controls at least 64 dp (Unleash 72 dp), inside the safe area, and clear of the HUD?

## C. Every track (three camera points per sector, both lights, Low and the top tier)

25. Is every prop on the ground (none floating or sunk)?
26. Is there no clipping, z-fighting, seams in road or terrain, light leaks in corners or flickering shadows?
27. Is every sign and decal readable, real, correctly spelt and set in the game's fonts, with invented brands only?
28. Is texture detail even (no stretched, smeared or low-resolution surfaces; texel density looks consistent)?
29. Is there no repeated tiling visible from the race line?
30. Does the lighting match the place's named light (golden hour, night rain and so on)?
31. Is scale believable (doors about 2.1 m, kerbs about 0.15 m against the car)?
32. Does the signature feature read within the first view of the sector?
33. Does each sector have at least one memorable detail (a prop group, a light event)?
34. Are the hover lane and the wheeled sector readable at speed?
35. Is there no generic stock look (default sky, the engine's grey default material, untouched marketplace props)?
36. Is only one art style visible in the view?
37. Does nothing resemble a real car maker's part or logo?

## D. Sign-off

- Builder: ticks A to D line by line in the slice report, with the screenshot names.
- Critic: scores with `quality/CRITIC.md` without the builder's notes.
- Side by side: one approved asset next to the new one in the same view.
- Owner: judges the "Only the owner judges" column on his phone and desktop.
