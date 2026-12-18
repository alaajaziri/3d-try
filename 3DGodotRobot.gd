extends CharacterBody3D
@export var speed = 10
@export var accel = 10
@export var gravity = 50
@export var jump = 15
@export var sensitivity = 0.2
@export var max_angle = 90
@export var min_angle = -80
@onready var head = $Head
var look_rot = Vector3.ZERO
var move_dir = Vector3.ZERO

func _ready():
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta):
	Global.player_pos=-$Head/Camera3D.get_global_transform().basis.z
	head.rotation_degrees.x = look_rot.x
	rotation_degrees.y = look_rot.y
	if not move_dir==Vector3(0,0,0):
		
		$Head/AnimationPlayer.play("camera_shake")
	else:
		$Head/AnimationPlayer.stop(false)
	if not is_on_floor():
		velocity.y -= gravity * delta
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump
	
	move_dir = Vector3(
		Input.get_axis("q", "d"),
		0,
		Input.get_axis("z", "s")
	).normalized().rotated(Vector3.UP, rotation.y)
	if Input.is_action_just_pressed("sprint"):
		speed=speed+10
	if Input.is_action_just_released("sprint"):
		speed=speed-10
	velocity.x = lerp(velocity.x, move_dir.x * speed, accel * delta)
	velocity.z = lerp(velocity.z, move_dir.z * speed, accel * delta)
	
	set_velocity(velocity)
	set_up_direction(Vector3.UP)
	move_and_slide()
	velocity = velocity
	

func _input(event):
	if event is InputEventMouseMotion:
		look_rot.y -= (event.relative.x * sensitivity)
		look_rot.x -= (event.relative.y * sensitivity)
		look_rot.x = clamp(look_rot.x, min_angle, max_angle)


# Declare member variables here. Examples:
# var a = 2
# var b = "text"


# Called when the node enters the scene tree for the first time.


# Called every frame. 'delta' is the elapsed time since the previous frame.
#func _process(delta):
#	pass
