class_name Layout
extends RefCounted
## Where things sit on the 1920x1080 (16:9) big screen.

const W := 1920.0
const H := 1080.0

const TOP_BAR_H := 128.0      # join code + placements
const HORIZON_Y := 340.0      # where the grass starts
const TRACK_TOP := 360.0      # running track surface
const TRACK_BOTTOM := 880.0
const LANE_TOP := 430.0       # feet of the runner in the first lane
const LANE_BOTTOM := 845.0    # feet of the runner in the last lane
const AUDIENCE_TOP := 885.0   # cheering crowd along the bottom

const LOBBY_X := 170.0        # players wait here, left of the start line
const START_X := 320.0
const FINISH_X := 1560.0
const JESUS_X := 1745.0
const REST_X := 1625.0        # where runners stand after their hug


static func lane_ys(count: int) -> Array[float]:
	var ys: Array[float] = []
	if count <= 0:
		return ys
	if count == 1:
		ys.append((LANE_TOP + LANE_BOTTOM) * 0.5)
		return ys
	for i in count:
		ys.append(lerpf(LANE_TOP, LANE_BOTTOM, float(i) / float(count - 1)))
	return ys


## Runner height in pixels, smaller when many people are racing.
static func runner_height(count: int) -> float:
	if count <= 1:
		return 200.0
	var spacing := (LANE_BOTTOM - LANE_TOP) / float(count - 1)
	return clampf(spacing * 1.7, 86.0, 200.0)
