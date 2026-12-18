extends RigidBody3D
var player_in=false

func _physics_process(delta):
	
	if player_in==true and Input.is_action_just_pressed("lmb")and Global.touches<=1:
		Global.player_pos.y=0
		linear_velocity=Global.player_pos*50
		Global.touches=Global.touches+1
	if player_in==true and Input.is_action_just_pressed("rmb")and Global.touches<=1:
		Global.player_pos.y=Global.player_pos.y+0.5
		linear_velocity=Global.player_pos*35
		
		Global.touches=Global.touches+1
	
	if player_in==true and Input.is_action_just_pressed("scroll_up")and Global.touches<=1:
		linear_velocity.y=10
		Global.touches=Global.touches+1
		
	if global_position.y<1 and global_position.y>-1:
		Global.onground=true
		Global.touches=0
	else:
		Global.onground=false
	
func _on_Area_body_entered(body) :
	if body.name=="player" :
		player_in=true
		


func _on_Area_body_exited(body):
	if body.name=="player" :
		player_in=false
