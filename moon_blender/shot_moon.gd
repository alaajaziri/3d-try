extends SceneTree
# Screenshots of the moon in the real stadium, at sunset and at night.
const DN := preload("res://day_night.gd")

func _initialize() -> void:
	_run()

func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await create_timer(1.0).timeout
	main._start_world()
	await create_timer(1.0).timeout
	var cam := Camera3D.new()
	cam.fov = 55.0
	root.add_child(cam)
	cam.position = Vector3(0, 6, 0)
	for night in [false, true]:
		DN.is_night = night
		var m := Vector3(-0.52, 0.48, 0.72) if night else Vector3(-0.66, 0.27, 0.72)
		cam.look_at(cam.position + m.normalized())
		cam.current = true
		await create_timer(2.5).timeout
		for c in main.find_children("*", "CanvasLayer", true, false):
			c.visible = false
		cam.current = true
		await create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.resize(960, int(960.0 * img.get_height() / img.get_width()))
		img.save_jpg("res://moon_blender/game_%s.jpg" % ("night" if night else "sunset"), 0.9)
	quit()
