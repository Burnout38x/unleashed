extends RefCounted
## Tells how far the graphics driver's own shader queue has come.
##
## The engine hands finished shader code to the driver, which builds it later in a
## queue of its own that the engine cannot see. This sends a tiny new compute shader
## through the same queue from its own thread and device: when that one is usable,
## everything sent before it has been built.

const CODE := "#version 450\nlayout(local_size_x=1) in;\nlayout(set=0,binding=0,std430) restrict buffer B { float v[]; } b;\nvoid main() { b.v[0] = b.v[0] * %f + %f; }\n"

var sent := 0
var passed := 0            ## written by the thread, read by the main thread
var last_ms := 0
var broken := false        ## no device of its own: the caller goes on without it
var _thread := Thread.new()
var _wake := Semaphore.new()
var _quit := false


func start() -> void:
	_thread.start(_work)


## Sends one more marker.
func send() -> void:
	sent += 1
	_wake.post()


func waiting() -> int:
	return 0 if broken else sent - passed


func stop() -> void:
	_quit = true
	_wake.post()
	_thread.wait_to_finish()


func _work() -> void:
	var rd := RenderingServer.create_local_rendering_device()
	if rd == null:
		broken = true
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	while true:
		_wake.wait()
		if _quit:
			break
		var t0 := Time.get_ticks_msec()
		var src := RDShaderSource.new()
		src.source_compute = CODE % [rng.randf() * 9.0, rng.randf() * 9.0]
		var spirv := rd.shader_compile_spirv_from_source(src, false)
		if not spirv.compile_error_compute.is_empty():
			broken = true
			break
		var shader := rd.shader_create_from_spirv(spirv)
		if not shader.is_valid():
			broken = true
			break
		var pipe := rd.compute_pipeline_create(shader)
		if pipe.is_valid():
			rd.free_rid(pipe)
		rd.free_rid(shader)
		last_ms = Time.get_ticks_msec() - t0
		passed += 1
	rd.free()
