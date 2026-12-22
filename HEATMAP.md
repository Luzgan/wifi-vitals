# How the heatmap works

A survey answers one question: how strong is the WiFi in each part of the home?

The rooms belong to a map, like "Home" or "Office". They are added once, and every survey uses them.

In a survey the user stands somewhere, taps that place on the plan and waits 6 seconds. The app measures the signal there. Colors spread from every measured place and fade out where nothing was measured nearby.

The app never guesses where the phone is. It uses no GPS, no compass, no step counting and no camera.

This document describes the code as it is. Change both together.

| Part | File in `lib/features/heatmap` |
|---|---|
| Maps, floors, rooms, surveys, readings | `data/models/`, stored by `data/heatmap_database.dart` |
| Walls and joined rooms | `data/services/floor_plan.dart` |
| Measuring one place | `data/services/spot_reading.dart`, `providers/survey_controller.dart` |
| Spreading the signal | `data/services/signal_map.dart` |
| What to do next | `data/services/survey_guide.dart` |
| Where another room fits | `data/services/free_places.dart` |
| Drawing it | `presentation/widgets/floor_painter.dart` |
| The list of maps, and one map with its surveys | `presentation/maps_tab.dart`, `presentation/map_screen.dart` |
| Zoom and floors | `presentation/plan_screen.dart`, shared by the next two |
| Changing the rooms | `presentation/rooms_screen.dart` |
| Measuring, with the panel below the plan | `presentation/survey_screen.dart` |

## 1. Maps and surveys

A map has a name, floors and rooms. A survey belongs to one map and has nothing but its date and its readings. So a map can be measured again after the router moved, and the surveys compared.

- A new map begins with adding rooms. One that is left without a room is not kept.
- "New survey" on a map starts a survey. One that is left without a reading is not kept.
- Every reading is stored right away. Going back before every room is measured asks first, because it ends the survey. It can still be continued later from its map.
- Changing the rooms changes them for all surveys of the map. The readings stay where they were taken. Deleting a floor also deletes everything that was measured on it.
- Deleting a map deletes its surveys. Deleting a survey leaves the map.

The small pictures show the floor closest to the ground floor that has something on it. In the picture of a survey, a room has the color of the average of its readings.

## 2. The plan

A room is a box. Its walls fall on whole half meters. The sizes do not have to be exact, because every tap is seen relative to the walls.

**Adding a room:** an empty floor has one big +, and after that there is a + at every free wall. The new room sits right at that wall, is as long as it and 3 m deep, or as deep as there is space. Then the user picks a name and drags the blue dots on its sides until the size fits. A wall of 7 m or more has several +, a wall that is partly taken has one for each free part of at least 1 m. The button "Add room" takes the first free place, beginning at the last room. A tap on a room opens it again to change, rename or delete it. The plan comes closer to a small room while it is open, so that its dots do not lie on top of each other.

**L-shaped rooms:** boxes that touch and have the same name are one room, without a wall in between. When a box touches a room, "Part of" that room is one of the names to pick.

**Floors:** a map begins with one floor. More can be added above or below. Each has its own rooms. A survey can measure on all of them. Readings on one floor say nothing about another.

One floor is on the screen at a time. The arrows next to its name go up and down, and so does a swipe over the name. A swipe over the plan does the same while the whole plan is visible. Two fingers zoom in and out, also further out than the whole plan to have space around it. Zoomed in, a finger moves the plan. While a room is open to be changed, it does not change the floor. A tap on the name opens the list of all floors. Floors can only be added, renamed and deleted while the rooms are changed, not in a survey.

## 3. Measuring a place

After the tap the app takes 6 seconds:

1. For the first 3 seconds it only waits. Android refreshes the signal about every 3 seconds (`config_wifiPollRssiIntervalMilliseconds` is 3000 in Android's source, phone makers can change it), so right after the tap it can still report the value of the place before.
2. In the 3 seconds after that it reads the signal every half second, 7 times, and stores the average.

If the phone has no WiFi in more than half of these readings, the place is stored as one without WiFi, with -100 dBm and its own mark.

A tap somewhere else starts over there. A hidden app stops measuring.

## 4. From room to room

The panel below the plan always says what to do next.

1. It names a room and marks it on the plan. The first one is the first without a reading, in the order the rooms were added.
2. After a reading the user stays in the room and can measure as many places as they like. The app says when the room is covered: at least 85% of it is no further than 2.7 m from a reading, walls counted as in section 5.
3. Only the button goes on. It leads to the next room without a reading, then to the next floor (the ones above first, floors without rooms are passed over), and at the end to the result. Without a reading in the room, it skips the room.

A tap in any other room measures there, and the panel follows. "Undo" takes back the last reading, and a tap on an older one offers to delete it.

The result names the place with the weakest signal and the rooms that were skipped. A finished survey opens with it, and "Go on measuring" continues it.

**Names on the plan:** a name that does not fit into its room, or would cover a reading, is left out until the plan is zoomed in.

## 5. Spreading the signal

The area is split into squares of 0.25 m. For every square and every reading:

```
distance = straight way to the reading + 2 m for every wall in between
weight   = (1 / distance - 1 / 5 m)²          0 from 5 m
```

**The color** is the average of all readings by weight:

```
signal = sum(weight × reading) / sum(weight)
```

Red is -90 dBm, orange -60, green -30.

**The opacity** says how much is known. It depends only on the closest reading:

```
up to 1.5 m    full
1.5 to 5 m     fading evenly
from 5 m       nothing
```

Readings closer than 0.5 m count as 0.5 m, so a single reading does not make a sharp spot.

**Walls** make a reading say less about the other side. The 2 meters are not physics. A thin wall blocks almost nothing and concrete a lot, and the app does not know which one it is. They only say: behind a wall we know less, so measure there. Doors are not drawn, so they are not considered.

Colors end at the outer walls. When something was measured outside of all rooms, for example on a balcony, they are shown there too.

## 6. What the map cannot tell

- **Which access point.** The value belongs to the access point the phone is connected to. With several, phones often stay with a far one although a closer one exists.
- **Other phones.** Antennas differ, so another phone can read several dBm more or less on the same spot.
- **The body.** It shields the signal, so facing away from the router reads weaker.
- **Speed.** A strong signal does not promise a fast connection.
- **iPhones.** Apple gives apps no signal strength.

## 7. Where the numbers come from

| Number | Value | Origin |
|---|---|---|
| Waiting before measuring | 3 s | Android's refresh interval |
| Measuring | 3 s, every 0.5 s | chosen, at least one fresh value |
| Reach of a reading | 5 m | chosen, about the size of a large room |
| Fully known | 1.5 m | chosen |
| A wall | 2 m | chosen, not physics |
| A room is covered | 85% within 2.7 m | chosen, where the colors are still clear |
| Square | 0.25 m | chosen, fine enough to look smooth |
| Red and green | -90, -30 dBm | usual range of WiFi signals |

## 8. Older surveys

Before version 1.1 there were no maps. Every survey from then became a map of its own with the same name, and with one survey if anything was measured.

Positions came from counted steps, and walls and names were drawn by hand. These surveys still open, on one floor. Their walls and names are shown, and the walls count as walls. Without rooms there is nothing to lead through, so a tap anywhere measures.

## 9. Tests

`test/heatmap/plan_and_signal_test.dart` covers the calculation, `survey_guide_test.dart` what comes next, `survey_storage_test.dart` a real database including older versions, `free_places_test.dart` where another room fits, `survey_screen_test.dart` adds rooms and measures with fingers on the real screen, and `maps_test.dart` goes from the first map to a finished survey. Both store pictures of the screens. `test/extremes_test.dart` shows every screen of the app with too much of everything: 40 maps, 30 surveys, 9 floors, 30 rooms, 80 m, very long names, the smallest phone, text at 200% and a phone on its side.
