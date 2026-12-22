extends RefCounted
## Camera maths shared by the chase camera and the pre race sequence. Static
## functions only:
##
##   const RigMath := preload("res://games/unleashed/camera/rig_math.gd")
##   var xv := RigMath.spring(x, v, target_before, target_now, omega, delta)   # Vector2(x, v)
##   var basis := RigMath.frame_basis(eye, point, Vector2(0.0, -0.333), fov, aspect)
##
## The spring is critically damped and exact for a target that moves in a
## straight line over the step, so the same motion sampled at 30, 60 or 120
## frames a second lands on the same values (the frame rate test checks it).


## One step of a critically damped spring (no overshoot). x and v: value and
## its rate; t0 and t1: the target at the start and end of the step; omega:
## stiffness (1/s; the spring closes about 90% of a still gap in 4/omega
## seconds). Returns Vector2(x, v) at the end of the step.
static func spring(x: float, v: float, t0: float, t1: float, omega: float, dt: float) -> Vector2:
	if dt <= 0.0:
		return Vector2(x, v)
	# Split into the steady chase of a target moving at b (it trails by 2b/omega)
	# and the decaying error about it, solved exactly.
	var b := (t1 - t0) / dt
	var lag := 2.0 * b / omega
	var e := x - (t0 - lag)
	var ev := v - b
	var ex := exp(-omega * dt)
	var k := (ev + omega * e) * dt
	return Vector2(t1 - lag + (e + k) * ex, (ev - omega * k) * ex + b)


## The same spring for a Vector3. Returns [x, v].
static func spring3(x: Vector3, v: Vector3, t0: Vector3, t1: Vector3, omega: float, dt: float) -> Array:
	var sx := spring(x.x, v.x, t0.x, t1.x, omega, dt)
	var sy := spring(x.y, v.y, t0.y, t1.y, omega, dt)
	var sz := spring(x.z, v.z, t0.z, t1.z, omega, dt)
	return [Vector3(sx.x, sy.x, sz.x), Vector3(sx.y, sy.y, sz.y)]


## An angle target moved next to a reference (no jump across ±PI).
static func unwrap_near(angle: float, near: float) -> float:
	return near + wrapf(angle - near, -PI, PI)


## Yaw of a flat direction (radians about +Y; 0 = facing +Z, +PI/2 = +X).
static func yaw_of(dir: Vector3) -> float:
	return atan2(dir.x, dir.z)


static func dir_of(yaw: float) -> Vector3:
	return Vector3(sin(yaw), 0.0, cos(yaw))


## The camera basis at `eye` that puts `point` at the screen place `ndc`
## (x right, y up, -1 to 1) for a vertical field of view `fov` (degrees) and
## width over height `aspect`, level (no roll) unless `roll` (radians) is given.
static func frame_basis(eye: Vector3, point: Vector3, ndc: Vector2, fov: float, aspect: float, roll: float = 0.0) -> Basis:
	var d := point - eye
	if d.length() < 0.001:
		return Basis()
	d = d.normalized()
	var tv := tan(deg_to_rad(fov) * 0.5)
	var a := ndc.x * tv * aspect
	var b := ndc.y * tv
	var n := sqrt(a * a + b * b + 1.0)
	var r := sqrt(1.0 + b * b)
	var pitch := asin(clampf(d.y * n / r, -1.0, 1.0)) - atan(b)
	var z1 := b * sin(pitch) - cos(pitch)
	var yaw := atan2(d.x, d.z) - atan2(a, z1)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	if absf(roll) > 0.00001:
		basis = basis * Basis(Vector3.BACK, roll)
	return basis.orthonormalized()


## Where a world point lands on screen (x right, y up, -1 to 1 inside), and
## its depth in front of the camera (z of the result; negative = behind).
static func project(xf: Transform3D, fov: float, aspect: float, point: Vector3) -> Vector3:
	var local := xf.affine_inverse() * point
	var depth := -local.z
	if depth <= 0.0001:
		return Vector3(0.0, 0.0, depth)
	var tv := tan(deg_to_rad(fov) * 0.5)
	return Vector3(local.x / (depth * tv * aspect), local.y / (depth * tv), depth)


## Smooth 0 to 1 easing by name: "linear", "in", "out", "inout" (cubic), "gentle" (quintic, eased both ends).
static func ease_by(t: float, kind: String) -> float:
	t = clampf(t, 0.0, 1.0)
	match kind:
		"linear":
			return t
		"in":
			return t * t * t
		"out":
			var u := 1.0 - t
			return 1.0 - u * u * u
		"gentle":
			return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
		_:
			return 4.0 * t * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 3.0) * 0.5


## Smooth noise in -1 to 1 from time: sums of incommensurate sines, so it is the
## same at any frame rate and never repeats visibly. seed picks the channel.
static func wobble(time: float, seed: float) -> float:
	return (sin(time * 1.13 + seed * 7.1) * 0.5 + sin(time * 2.31 + seed * 3.7) * 0.3 + sin(time * 4.07 + seed * 1.9) * 0.2)


## Faster noise for shake (about 8 to 23 Hz).
static func jitter(time: float, seed: float) -> float:
	return (sin(time * 51.0 + seed * 5.3) * 0.45 + sin(time * 33.7 + seed * 2.9) * 0.35 + sin(time * 23.3 + seed * 8.1) * 0.2)


## A point on a Catmull Rom curve through `points` at u (0 to 1 over the whole curve).
static func curve_point(points: PackedVector3Array, u: float) -> Vector3:
	var n := points.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return points[0]
	var f := clampf(u, 0.0, 1.0) * (n - 1)
	var i := mini(int(floor(f)), n - 2)
	var t := f - i
	var p0 := points[maxi(i - 1, 0)]
	var p1 := points[i]
	var p2 := points[i + 1]
	var p3 := points[mini(i + 2, n - 1)]
	return p1.cubic_interpolate(p2, p0, p3, t)
