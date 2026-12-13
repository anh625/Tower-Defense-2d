shader_type canvas_item;

uniform float radius : hint_range(0.0, 0.5) = 0.14; // Độ bo góc (0.14 khớp với ~9-10px trên nút 72x72)

void fragment() {
	vec2 pos = abs(UV - vec2(0.5)) - (vec2(0.5) - vec2(radius));
	float dist = length(max(pos, 0.0)) - radius;
	if (dist > 0.0) {
		discard;
	}
}