# How the heatmap survey works

A survey answers one question: how strong is the WiFi in each part of the home?

The app has no floor plan, and GPS does not work indoors. So it does two things at once. It counts steps to estimate where the phone is, and once per second it stores the signal together with that position. At the end it colors the area around the stored readings.

Nothing moves the position except a step. There is no automatic correction while walking. The only correction runs once, at the end, when the user says they are back on the starting spot.

This document describes the code as it is. Change both together.

| Part | File in `lib/features/heatmap` |
|---|---|
| Steps and position | `data/services/position_tracking_service.dart` |
| Limits for steps | `data/services/step_validator.dart` |
| Turning speed seen from above | `data/services/yaw_rate.dart` |
| Direction | `data/services/heading_filter.dart` |
| Accuracy | `data/services/accuracy_estimator.dart` |
| Taking readings | `providers/heatmap_providers.dart` |
| Closing the path | `data/services/drift_correction_service.dart` |
| Colors | `data/services/idw_service.dart` |

## 1. Is this a step?

Source: the accelerometer with gravity removed, 50 readings per second.

Each reading becomes one number, how hard the phone is shaken:

```
shake = sqrt(x² + y² + z²)                       in m/s²
smooth = 0.3 × shake + 0.7 × previous smooth
```

A step shows up as a peak. When `smooth` stops rising and begins to fall, a peak is over. It counts as a step when both are true:

- the highest `shake` during the rise was above **1.8 m/s²**
- the last step was more than **350 ms** ago

The smooth signal decides when a peak is over, the raw signal decides how high it was. Smoothing alone would flatten real steps below the limit.

After a peak its height is forgotten, whether it counted or not.

**Turning on the spot** shakes the phone too. While the phone turns faster than 0.5 rad/s (29° per second), the limit goes up:

```
limit = 1.8 + 1.5 × (turning speed − 0.5)        at most 4.8 m/s²
```

The turning speed is smoothed (15% of each new reading), so the higher limit lasts for a fraction of a second after the turn.

**Limits for steps.** `StepValidator` has three more rules. With the rules above, only the last one can ever act:

- a step is never longer than 1 m (the calibration does not allow more anyway)
- two steps are at least 250 ms apart (the 350 ms above are stricter)
- the average speed over the last 5 steps stays at or below 2 m/s. This can only reject steps of people taller than about 1.69 m who walk faster than 2 m/s

## 2. How long is a step?

Every step has the same length, set before the first survey:

```
step length = 0.415 × body height                1.80 m gives 0.75 m
```

Or measured: walk 10 steps, enter the distance, the app divides by 10.

The factor is an average over many people. Single people differ by several percent, and steps get shorter when walking slowly. Measuring 10 steps at survey pace is better than the height.

A step length that is 10% too long makes the whole map 10% too big. The shape stays right.

## 3. Which way does the step go?

The direction is where the top of the phone points. The app cannot see the body. A phone held sideways records steps sideways.

Two sensors are combined.

**The gyroscope** measures how fast the phone turns, 50 times per second:

```
direction += turning speed × time since the last reading
```

It measures around the phone's own axes. A phone raised by 45° would show only 70% of a turn, so a 90° corner would become 64°. The app uses the gravity direction to work out the turn as seen from above, whatever the angle of the phone.

The gyroscope is quick and steady, but small errors add up over minutes, and it does not know where north is.

**The compass** knows north, but steel, wiring and appliances bend it. Every compass reading pulls the direction a little:

```
direction += 0.03 × (compass − direction)
```

The compass plugin sends at most 31 readings per second. At that rate the direction closes 63% of a gap in about 1 second and 95% in about 3. So the gyroscope evens out short jumps of the compass, but a compass that stays wrong for a few seconds, for example next to a fridge, does bend the path.

**Missing sensors**

- Without a compass the direction at the start counts as "up" on the map, and only the gyroscope follows the turns.
- Without a gyroscope the compass works alone. Turns arrive with a delay of 1 to 3 seconds.
- Without both the app cannot know the direction. The sensor chips say so.

On an Android phone without a magnetometer the compass plugin reports north all the time instead of an error. So the app checks the magnetometer itself and ignores the compass plugin when there is none.

After more than half a second without gyroscope readings, for example because the app was hidden, turns may be missing. Then the next compass reading is taken as it is.

If the first compass reading comes after the first step, it must not turn the map against the part already drawn. The difference at that moment is then kept for the whole survey.

## 4. Where is the phone now?

The survey starts at (0, 0). Every step adds:

```
x += step length × sin(direction)                to the east
y += step length × cos(direction)                to the north
```

This is called dead reckoning. Every error stays in the sum, so the position gets less certain with distance. A wrong length or direction does more harm on a straight line than on a walk that comes back, because it cancels out on the way back.

## 5. Taking a reading

Once per second:

1. ask Android for the WiFi connection
2. take the position at that moment
3. store both

Without a WiFi connection the place is stored as a dead zone, with -100 dBm and its own mark. A WiFi without internet still counts as connected.

No pings are sent during a survey.

**Android refreshes the signal value only about every 3 seconds** while the screen is on (`config_wifiPollRssiIntervalMilliseconds` is 3000 in Android's source, phone makers can change it). The app reads every second, so several readings in a row can carry the same value, and a value can be up to 3 seconds old. At 1.2 m/s that is 3.6 m. Walking slowly, or stopping for 3 seconds at places that matter, is the only remedy.

**Pause** stops counting steps and taking readings, but keeps following turns. **Resume** goes on from the same position, so the walk has to go on from the same spot. A hidden app gets no sensor readings, so the survey pauses by itself when the app leaves the screen.

## 6. How far off can it be?

The circle around the position and the ± number:

```
accuracy = 0.5 m + 15% of the distance from the start + 2% of the distance walked
```

It is an estimate and does not change any position. The first percentage stands for errors that grow with the distance from the start and cancel out on the way back (step length, direction). The second stands for errors that pile up (missed steps, magnetic spots).

The percentages come from a simulation, not from phones. Assumed errors: step length 8%, direction 5° all the time, magnetic spots 10°, 2% of steps missed, each as one standard deviation. The real error stayed within the circle in 74 to 93% of all moments, depending on the walk. With errors twice as large for magnetic spots and half as large again for the rest it was 39 to 68%.

## 7. Closing the path

When the survey is stopped close to its start (within 2.5 m, or 5% of the distance walked if that is more), the app asks whether the user stands on the starting spot.

If yes, the end of the path should be at (0, 0). The gap is spread over the path by distance walked:

```
new position = old position − gap × (distance walked up to here / total distance)
```

The start stays, a point halfway moves by half the gap, the end moves by all of it. The stored positions are replaced.

This is right when the error grew evenly. If it came from one spot, the path is still better at the end, but a part in the middle can get worse. If the user is not on the starting spot, the correction bends a correct path, so the app asks and never decides by itself.

## 8. Coloring the map

The area is split into squares of 0.5 m. Each square gets the weighted average of the readings within 3 m:

```
weight = (1 / distance − 1 / 3 m)²
value  = sum(weight × signal) / sum(weight)
```

A reading 0.5 m away weighs 100 times as much as one 2 m away. At 3 m the weight is zero. Readings closer than 0.1 m count as 0.1 m, so several readings on one spot are averaged. A square with no reading within 3 m stays empty.

This is an average, not a model of radio waves. It does not know walls, not even the ones drawn on the map. Two readings on either side of a wall are blended across it.

Colors go from red (-90 dBm) over orange (-60) to green (-30). Places below -80 dBm or without a connection are marked as dead zones.

## 9. What the map cannot tell

- **Which access point.** The value belongs to the access point the phone is connected to. With several, phones often stay with a far one although a closer one exists.
- **Other phones.** Antennas differ, so another phone can read several dBm more or less on the same spot.
- **The body.** It shields the signal, so facing away from the router reads weaker.
- **Speed.** A strong signal does not promise a fast connection.

Compare places within one survey. Do not compare surveys from different phones.

## 10. Where the numbers come from

| Number | Value | Origin |
|---|---|---|
| Limit for a step | 1.8 m/s² | set by trying, on one phone |
| Shortest time between steps | 350 ms | fast walking has about 400 ms |
| Smoothing of the shake signal | 0.3 | chosen, checked in simulation at 15 to 100 readings per second |
| Higher limit while turning | 0.5, 1.5, 3.0 | set by trying |
| Step length factor | 0.415 | common pedometer rule |
| Pull of the compass | 0.03 | chosen, never measured |
| Accuracy | 0.5 m, 15%, 2% | simulation |
| Question about the start | 2.5 m, 5% | chosen, 5% from simulation |
| Reach of a reading | 3 m | chosen, about half a large room |
| Size of a square | 0.5 m | chosen |
| Red and green | -90, -30 dBm | usual range of WiFi signals |

## 11. Tests

`test/heatmap/walk_test.dart` walks a fake phone through the real sensor plugins: rows, squares, pauses, missing sensors, a raised phone. `recording_test.dart` records into a real database. They prove that the calculation does what is written here. They do not prove that it fits real phones and real homes. For that, walk a measured square of 10 m and compare.
