extends CharacterBody3D

func _physics_process(delta):
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	velocity.y=lerp(velocity.z, -90, 0.1)
	velocity.x=0
	velocity.z=0
	if Input.is_action_pressed("ui_down"):
		velocity.z=10
	elif Input.is_action_pressed("ui_up"):
		velocity.z=-10
	else:
		velocity.x = lerp(velocity.z, 0, 0.1)
	if Input.is_action_pressed("ui_right"):
		velocity.x=10
	elif Input.is_action_pressed("ui_left"):
		velocity.x=-10
	else:
		velocity.x = lerp(velocity.x, 0, 0.1)
	
	set_velocity(velocity)
	move_and_slide()
	velocity=velocity
