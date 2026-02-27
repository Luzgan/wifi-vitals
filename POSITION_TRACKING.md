# Position Tracking System

The heatmap feature uses **pedestrian dead reckoning (PDR)** to track the user's indoor position without GPS. The system fuses data from three phone sensors (accelerometer, gyroscope, compass) through multiple filtering stages to produce a position estimate.

## Architecture Overview

```
Accelerometer ──► Low-Pass Filter ──► Peak Detection ──► Step Validator ──┐
                                           ▲                              │
Gyroscope ──────► ┌─────────────────────┐  │ angular velocity             ├──► Position Update ──► Drift Estimator ──► (x, y)
                  │ Complementary Filter │──┤                              │
Compass ────────► └─────────────────────┘  └──► Fused Heading ───────────┘
                                                                          │
Barometer ──────► Floor Detection ─────────────────────────────────► floor number
```

**Files:**
- `lib/features/heatmap/data/services/position_tracking_service.dart` — Orchestrator
- `lib/features/heatmap/data/services/heading_filter.dart` — Complementary filter
- `lib/features/heatmap/data/services/step_validator.dart` — Speed/distance clamping
- `lib/features/heatmap/data/services/drift_estimator.dart` — Real-time drift estimation
- `lib/features/heatmap/data/services/drift_correction_service.dart` — Post-hoc loop closure
- `lib/features/heatmap/data/services/floor_detection_service.dart` — Barometric floor detection

---

## 1. Step Detection

**Source:** Gravity-compensated accelerometer via `sensors_plus` (`UserAccelerometerEvent`)

**Sampling rate:** `SensorInterval.uiInterval` (~60 Hz on most Android devices)

### Low-Pass Filter (State Tracking Only)

Raw accelerometer magnitude is smoothed with a single-pole IIR filter, used **only for rising/falling state detection** (not for threshold comparison):

```
filtered = alpha × raw + (1 - alpha) × prev_filtered
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_lpfAlpha` | 0.3 | At 60 Hz, gives ~3.4 Hz cutoff frequency. Walking produces 1-2 Hz acceleration peaks, while hand jitter is typically 5-20 Hz. The filter smooths jitter-induced state transitions so the rising/falling detector doesn't trigger false peaks. |

> **Design note:** The LPF is deliberately NOT used for threshold comparison. A typical step produces a sharp ~100ms acceleration spike of 2.0–2.5 m/s². With alpha=0.3, the IIR filter attenuates this peak to ~1.5 m/s² — below the 1.8 threshold. Instead, we track the **raw peak magnitude** during each rising phase and compare that against the threshold.

### Peak Detection (Dual-Signal Approach)

Steps are identified using two signals in parallel:

- **Filtered magnitude** → determines rising/falling state (smooth, jitter-resistant)
- **Raw peak magnitude** → compared against threshold (preserves sharp step spikes)

```
rawMag = sqrt(x² + y² + z²)          // raw accelerometer magnitude
filtered = LPF(rawMag)                // smooth for state tracking
rawPeak = max(rawPeak, rawMag)        // track peak during rising phase
```

A step is registered when:
1. Filtered magnitude was **rising** (increasing frame-to-frame)
2. Filtered magnitude is now **falling** (decreasing) — marks the peak
3. The **raw peak** during this rising phase exceeded `_stepThreshold`
4. At least `_stepCooldownMs` have elapsed since the last step
5. After detection, `rawPeak` resets to 0 for the next cycle

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_stepThreshold` | 1.8 m/s² | Minimum **raw** peak acceleration to count as a step. Empirically tuned — below this, stationary jitter triggers false positives; above it, slow careful steps get missed. |
| `_stepCooldownMs` | 350 ms | Minimum time between steps. Prevents double-counting from multi-peak step waveforms. Max cadence: ~2.9 steps/sec (fast walking). |

### Rotation Gating (Angular Velocity-Based Threshold Boost)

When the user turns in place, body sway and centripetal acceleration create accelerometer spikes that look like small steps. Because the heading changes continuously during rotation, each false step fires in a different direction, producing a characteristic **forward zigzag** pattern on the map.

The fix: dynamically increase the step threshold based on the gyroscope's angular velocity. Higher rotation speed → higher threshold required to register a step.

**Formula:**

```
rotationExcess = clamp(smoothedAngVel - rotationThreshold, 0, ∞)
effectiveThreshold = stepThreshold + clamp(rotationExcess × rotationGain, 0, maxRotationBoost)
```

The angular velocity is smoothed with an EMA (alpha=0.15 at ~60 Hz, ~110ms time constant) to avoid brief spikes from triggering or releasing the boost.

| Scenario | Angular velocity | Effective threshold |
|---|---|---|
| Walking straight | 0–0.3 rad/s | 1.8 (unchanged) |
| Walking + gentle turn | 0.3–0.5 rad/s | 1.8 (unchanged) |
| Standing turn, moderate (~57°/s) | 1.0 rad/s | 2.55 |
| Standing turn, fast (~115°/s) | 2.0 rad/s | 4.05 |
| Standing turn, very fast | 2.5+ rad/s | 4.80 (capped) |

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_rotationThresholdRadPerSec` | 0.5 rad/s | Below this angular velocity, no boost is applied. Walking turns are typically below 0.5 rad/s (~28°/s). |
| `_rotationGain` | 1.5 | Threshold boost per rad/s of angular velocity above the minimum. Tuned so moderate standing turns (1.0 rad/s) raise threshold to ~2.55, rejecting most sway artifacts. |
| `_maxRotationBoost` | 3.0 m/s² | Cap on the boost. Effective threshold maxes at 4.8 m/s². Prevents impossibly high thresholds during extreme rotation. |
| `_angVelEmaAlpha` | 0.15 | EMA smoothing factor. At ~60 Hz gyro sampling, gives ~110ms time constant. Responsive enough to detect the start of a turn within ~200ms, decays back to 0 within ~300ms after rotation stops. |

> **Graceful degradation:** On phones without a gyroscope, the smoothed angular velocity stays at 0 (its default), so the effective threshold remains at the base 1.8 m/s². These phones don't get the rotation gating benefit but are otherwise unaffected.

---

## 2. Step Validation (`StepValidator`)

After peak detection, each candidate step passes through a three-stage validator that rejects physically impossible movements.

### Stage 1: Absolute Step Length Clamp

Any step longer than `maxStepLength` is clamped down. This prevents the calibrated step length from being unreasonably large.

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `maxStepLength` | 1.0 m | A very tall person (2m height × 0.415 factor = 0.83m step) rarely exceeds 1.0m per step even while jogging. |

### Stage 2: Minimum Interval Check

Steps arriving faster than `minStepIntervalMs` after the previous step are rejected entirely.

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `minStepIntervalMs` | 250 ms | Allows up to 4 steps/sec (brisk running). This is more permissive than the peak detector's 350ms cooldown, so in practice the peak detector catches most timing violations. The validator catches edge cases. |

### Stage 3: Rolling Speed Check

Maintains a sliding window of the last N step timestamps. If the average speed over this window exceeds `maxSpeed`, the step is rejected.

```
speed = (stepsInWindow × stepLength) / windowDuration
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `maxSpeed` | 2.0 m/s | Normal walking: 1.2-1.5 m/s. 2.0 m/s accommodates brisk walking while rejecting noise bursts that would imply sprinting. |
| `speedWindowSize` | 5 steps | Balances responsiveness with noise tolerance. A 5-step window covers ~2-3 seconds of walking. |

### Return Value

- Returns the validated (possibly clamped) step length if accepted
- Returns `null` if the step should be rejected entirely (position not updated)

---

## 3. Heading Estimation (`HeadingFilter`)

The heading (direction the user is facing) is the most critical input for dead reckoning accuracy. A 5° heading error after 20 steps of 0.7m produces a 1.2m lateral displacement.

### Complementary Filter

Fuses two complementary sensor signals:

- **Gyroscope** — Accurate for short-term angular changes (turns), but drifts over time due to integration of small biases
- **Compass (magnetometer)** — Provides absolute heading reference, but noisy in the short term (5-10° jitter from electromagnetic interference)

The filter applies gyro integration for rapid updates while slowly correcting toward compass truth:

```
On gyroscope event:
  heading += yaw_rate × dt          // integrate angular velocity

On compass event:
  diff = circularDiff(compass, heading)
  heading += (1 - alpha) × diff     // small correction toward compass
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `alpha` | 0.97 | Trusts gyro 97%, compass 3% per update. At 60 Hz, compass corrections accumulate a time constant of ~0.55 seconds — enough to prevent gyro drift while avoiding compass-induced zigzag. |
| Max gap | 500 ms | Gyro updates with dt > 500ms are skipped (e.g., after pause/resume) to prevent large integration jumps from stale timestamps. |

### Circular Arithmetic

Heading wraps around at 0°/360°. The filter uses `circularDiff(a, b)` which returns the shortest-arc signed difference in (-π, π], preventing issues like averaging 359° and 1° to get 180° instead of 0°.

### Coordinate System

- 0° = North (+Y direction)
- 90° = East (+X direction)
- Heading stored internally in radians [0, 2π)

---

## 4. Position Update (Dead Reckoning)

When a step passes validation, position is updated:

```
x += stepLength × sin(heading)    // east component
y += stepLength × cos(heading)    // north component
```

Starting position is always (0, 0). All coordinates are in meters relative to the starting point.

### Step Length Calibration

Step length is user-calibrated before the first recording via a height-based formula:

```
stepLength = heightCm × 0.415 / 100
```

| Height | Step Length |
|--------|------------|
| 160 cm | 0.66 m |
| 170 cm | 0.71 m |
| 180 cm | 0.75 m |
| 190 cm | 0.79 m |

The 0.415 factor comes from standard pedometer research (step length ≈ 41.5% of body height).

An "Advanced" mode also allows manual calibration by walking 10 steps over a measured distance.

**File:** `lib/features/heatmap/presentation/step_calibration_sheet.dart`

---

## 5. Drift Estimation (`DriftEstimator`)

Dead reckoning error accumulates with distance. The drift estimator provides two functions:

### Confidence Radius

A growing circle indicating how far the true position might be from the estimated position:

```
confidenceRadius = baseError + errorPerMeter × totalDistanceWalked
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_baseError` | 0.5 m | Initial uncertainty from first few steps, sensor initialization, and step length calibration error. |
| `_errorPerMeter` | 0.02 | 2% of distance walked. Conservative estimate for filtered PDR. Typical unfiltered PDR error is 5-10%; with our sensor fusion and validation, 2% is realistic. |

**Example:** After walking 50 meters, confidence radius = 0.5 + 0.02 × 50 = **1.5 m**.

### Revisit Detection & Correction

When the user walks near a previously visited location, the discrepancy between current and historical positions reveals accumulated drift. The estimator applies a partial correction:

1. Positions are sampled every 5 steps (memory-efficient for long surveys)
2. On each step, current position is compared against all visited positions that are at least `minStepGap` steps old
3. If the distance to a visited point is less than `revisitThresholdMeters`, a correction is applied

```
correction = -(currentPos - visitedPos) × correctionFraction
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `revisitThresholdMeters` | 2.0 m | Maximum distance to consider a revisit. Must be large enough to catch drift but small enough to avoid false matches in adjacent corridors. |
| `correctionFraction` | 0.5 | Apply 50% of detected error. Less than 100% avoids over-correction from noise or misidentified revisits. |
| `minStepGap` | 20 steps | Minimum steps between current and visited position. Prevents adjacent points on the same path segment from triggering false revisits. |

After a revisit correction, `totalDistance` is halved — shrinking the confidence radius since we've just reduced known drift.

### UI Visualization

- **Path canvas:** Translucent blue circle drawn around current position, sized to confidence radius
- **Text indicator:** "±X.Xm" displayed below the map, color-coded:
  - Green: < 2m (good accuracy)
  - Orange: 2-5m (moderate)
  - Red: > 5m (significant drift)

---

## 6. Post-Recording Loop Closure (`DriftCorrectionService`)

After stopping a recording, if the user ends within 2.5m of their starting point, a loop closure correction is offered. This assumes the path forms a closed loop (start = end).

### Algorithm

Linear interpolation of positional error across all points:

```
error = finalPosition        // should be (0,0) for perfect loop
corrected[i] = original[i] - error × (i / (N-1))
```

- Point 0 (start): 0% correction
- Point N/2 (middle): 50% correction
- Point N-1 (end): 100% correction — placed exactly at origin

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `loopClosureThreshold` | 2.5 m | Maximum distance from origin to offer loop closure. Must be close enough that the user actually returned near the start. |

### Limitation

Linear correction assumes error accumulates uniformly. Real dead reckoning error is nonlinear (heading errors compound exponentially). However, with the complementary filter reducing heading noise, the linear model is a reasonable approximation for typical survey durations (5-15 minutes).

---

## 7. Floor Detection (`FloorDetectionService`)

Detects floor changes via barometric pressure sensor.

**Physical basis:** Atmospheric pressure decreases ~0.36 hPa per floor (~3 meters altitude).

### Pressure EMA Smoothing

Raw barometric readings are smoothed with an Exponential Moving Average (EMA) before floor estimation. This prevents noise-induced oscillation from resetting the debounce timer during stair transitions.

```
smoothed = alpha × raw + (1 - alpha) × prev_smoothed
```

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_pressureEmaAlpha` | 0.3 | At 2 Hz sampling, gives a time constant of ~1.2 seconds. Fast enough to respond to real floor changes (which take 3-5 seconds on stairs) while filtering ±0.05–0.1 hPa barometric noise that would otherwise cause the estimated floor to oscillate between values. |

> **Why EMA is needed:** Without smoothing, walking down stairs produces gradually changing raw pressure readings that oscillate around the floor threshold boundary. Each oscillation resets the 2-second debounce timer, preventing the floor change from ever being confirmed. The EMA produces a clean, monotonic transition that lets the debounce complete reliably.

The baseline pressure is also captured from the smoothed value (not the first raw reading), improving baseline accuracy.

### Floor Estimation Algorithm

1. Smooth each pressure reading with EMA
2. Record baseline from first smoothed pressure
3. On each reading, compute delta from baseline
4. Estimate floor: `round(delta / threshold)`
5. If estimated floor differs from pending, start a new timer
6. If new floor is sustained for `_sustainedMs`, confirm floor change

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `_floorThresholdHpa` | 0.3 hPa | Pressure change per floor. Slightly below actual (~0.36 hPa) to detect partial floor changes reliably. |
| `_sustainedMs` | 2000 ms | Debounce: floor must be sustained for 2 seconds. Prevents false changes from door openings, HVAC pressure changes, or residual sensor noise after EMA. |
| Sampling period | 500 ms | Barometer polling rate. Floor changes are slow events; 2 Hz sampling is more than sufficient. |

---

## 8. Data Collection Pipeline

The position tracking system feeds into a 1-second tick loop that collects WiFi measurements:

```
Every 1 second:
  1. Read current position (x, y) from PositionTrackingService
  2. Read current floor from FloorDetectionService
  3. Collect WiFi info (RSSI, SSID, BSSID, frequency) via platform channel
  4. Run 2-packet ICMP ping (latency, jitter, packet loss)
  5. Create HeatmapPoint with all data
  6. Save to SQLite database
```

**File:** `lib/features/heatmap/providers/heatmap_providers.dart`

Position updates are event-driven (emitted on each step), while measurements are time-driven (every 1 second). This means multiple steps may occur between measurement ticks, or zero steps if the user is stationary.

### Recording Map Viewport

During recording, the map is always centered on the user's current position. Zoom level adapts automatically to keep all recorded points visible:

```
maxDist = max(2.0, max distance from current position to any point)
margin = max(2.0, maxDist × 0.15)    // proportional margins
visibleRange = maxDist + margin
scale = min(canvasWidth, canvasHeight) / 2 / visibleRange
```

The 15% proportional margin ensures distant points don't sit at the very edge of the canvas. The 2m minimum range prevents over-zooming when stationary or with few nearby points.

**File:** `lib/features/heatmap/presentation/widgets/path_painter.dart`

---

## 9. All Parameters Reference

| Component | Parameter | Value | Unit |
|-----------|-----------|-------|------|
| **Accelerometer LPF** | `_lpfAlpha` | 0.3 | — |
| **Peak Detection** | `_stepThreshold` | 1.8 | m/s² |
| **Peak Detection** | `_stepCooldownMs` | 350 | ms |
| **Rotation Gating** | `_rotationThresholdRadPerSec` | 0.5 | rad/s |
| **Rotation Gating** | `_rotationGain` | 1.5 | m/s² per rad/s |
| **Rotation Gating** | `_maxRotationBoost` | 3.0 | m/s² |
| **Rotation Gating** | `_angVelEmaAlpha` | 0.15 | — |
| **Step Validator** | `maxStepLength` | 1.0 | m |
| **Step Validator** | `minStepIntervalMs` | 250 | ms |
| **Step Validator** | `maxSpeed` | 2.0 | m/s |
| **Step Validator** | `speedWindowSize` | 5 | steps |
| **Heading Filter** | `alpha` | 0.97 | — |
| **Heading Filter** | max gap | 500 | ms |
| **Step Calibration** | height factor | 0.415 | — |
| **Drift Estimator** | `_baseError` | 0.5 | m |
| **Drift Estimator** | `_errorPerMeter` | 0.02 | m/m |
| **Drift Estimator** | `revisitThresholdMeters` | 2.0 | m |
| **Drift Estimator** | `correctionFraction` | 0.5 | — |
| **Drift Estimator** | `minStepGap` | 20 | steps |
| **Drift Estimator** | sample interval | 5 | steps |
| **Loop Closure** | `loopClosureThreshold` | 2.5 | m |
| **Floor Detection** | `_floorThresholdHpa` | 0.3 | hPa |
| **Floor Detection** | `_pressureEmaAlpha` | 0.3 | — |
| **Floor Detection** | `_sustainedMs` | 2000 | ms |
| **Floor Detection** | sampling period | 500 | ms |
| **Tick Loop** | interval | 1 | s |
