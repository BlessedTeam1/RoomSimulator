shader_type spatial;

uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec4 deep_color : source_color = vec4(0.2, 0.0, 0.0, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.6, 0.03, 0.02, 1.0);

uniform float scale_a = 0.03;
uniform float scale_b = 0.07;
uniform vec2 speed_a = vec2(0.012, 0.006);
uniform vec2 speed_b = vec2(-0.009, 0.014);
uniform float normal_strength : hint_range(0.0, 2.0) = 0.8;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.12;

varying vec3 world_pos;

void vertex() {
	// мировая позиция точки: от неё считаем узор, масштаб квада не мешает
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_a = world_pos.xz * scale_a + TIME * speed_a;
	vec2 uv_b = world_pos.xz * scale_b + TIME * speed_b;

	// два слоя нормалей бегут в разные стороны
	vec3 n = (texture(normal_a, uv_a).rgb + texture(normal_b, uv_b).rgb) * 0.5;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = normal_strength;

	// под углом (к горизонту) вода светлее, прямо вниз тёмная
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep_color.rgb, shallow_color.rgb, fresnel);
	EMISSION = deep_color.rgb * 0.2;  // чтобы не уходила в абсолютный чёрный

	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}