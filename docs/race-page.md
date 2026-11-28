# The race page and the loading screen

![The free-race page in Gjirokastër: the city panel, the car on its podium and the car picker](images/race-page-gjirokaster.webp)

## Choosing the car where the city is chosen

The free-race page (**Garë e lirë**) has a car picker in its bottom-right corner, under the car. The arrows step through every car. All of them are open from the start, so a tap chooses and keeps the car, the same choice as **Garazhi → Makina**. The card shows:

- the car's name,
- its top speed and place in the list,
- four bars: speed, acceleration, grip and armour.

The paint, rims and livery stay as they are.

## The city behind the car

On this page the garage gives way to a photograph of the chosen city, and the car turns on a dark podium with a lit cyan rim instead of the endless garage floor. Stepping to another city cross-fades to its photograph. The photographer and licence show in the top-right corner.

How it works (`menu.gd`):

- The photographs sit on a canvas layer below the 3D garage (`CityBackdrop`, layer -1). The garage's environment switches to `BG_CANVAS` on this page and back to its HDRI sky everywhere else. The paint still reflects the HDRI.
- Two gradients darken the panel's side and the foot of the frame, so the panel and the car card read over any photograph.
- On this page the car rides 0.35 m higher and 0.5 m further right. The landmark stays visible above it, and the car stays clear of its card.

The photographs come from Wikimedia Commons. They are listed in `Data.BACKDROPS`, credited under `backdrop.<city>` in `strings_sq.gd` and in `godot/assets/CREDITS.txt`. `tools/build_city_backdrops.py` crops each to 16:9 with the landmark where the car stands, grades it lightly and saves it at 1920 x 1080. They import as lossy textures without mipmaps (`tools/texture_budget.py`), about 0.3 MB each in the APK. Tetovë's photograph stays out of the APK with the rest of its data.

## A loading screen that keeps moving

Before this change, the race scene built the whole city inside `_ready`. The main thread was busy for seconds and the loading ring stood still at 85 % until the race appeared. Now:

- **The race builds a step a frame.** `Game.goto` marks the race scene (and the points arena) `staged` before it enters the tree. `RaceScene._build_world` then yields a frame after each step and reports its progress through `Game.report_build`. The steps are terrain, road, signs, side streets, buildings, river, old quarters, boulevard, props and landmarks, and the race. The cover lifts after the scene's `built` signal and three more frames, so the first shader compiles happen behind it. Built directly (tests, tools), the scene still builds in one go.
- **The ring creeps between real steps.** It eases toward the real progress, then keeps creeping toward the next step, up to 35 % of what is left. It slows the longer the wait and never runs backwards. It moves on every frame the screen draws.
- **A percentage and a bar.** The percentage reads beside the ring, and a slim cyan bar along the screen's foot fills with it.

`tests/online_flow.gd` checks the ring, the bar and the creep; `tests/flow_test.gd` and `tests/ui_motion.gd` go through the staged load. `tests/menu_backdrop_visual.tscn` renders the race page for every city.
