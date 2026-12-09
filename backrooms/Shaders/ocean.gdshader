shader_type spatial;

// Две текстуры шума: крупные тёмные пятна и пятна поменьше
uniform sampler2D blotch_a : filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_b : filter_linear_mipmap, repeat_enable;

uniform vec4 base_color : source_color = vec4(0.38, 0.0, 0.0, 1.0);  // основной красный
uniform vec4 dark_color : source_color = vec4(0.07, 0.0, 0.0, 1.0);  // тёмные пятна

uniform float scale_a = 0.008;                  // меньше = крупнее пятна
uniform float scale_b = 0.02;
uniform vec2 speed_a = vec2(0.004, 0.002);      // пятна медленно дрейфуют
uniform vec2 speed_b = vec2(-0.003, 0.005);

uniform float swell_strength : hint_range(0.0, 2.0) = 1.0;
uniform float edge_low : hint_range(0.0, 1.0) = 0.35;   // границы пятен: ближе друг к другу = резче
uniform float edge_high : hint_range(0.0, 1.0) = 0.65;
uniform float glow : hint_range(0.0, 1.5) = 0.8;        // самосвечение: вода видна без света
uniform float ripple_strength : hint_range(0.0, 2.0) = 0.35;  // мелкая рябь
uniform float ripple_fade_distance = 60.0; 

varying vec3 world_pos;

void vertex() {
	// узор считаем по мировым координатам, масштаб квада не мешает
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 na = texture(blotch_a, world_pos.xz * scale_a + TIME * speed_a).xy * 2.0 - 1.0;
	vec2 nb = texture(blotch_b, world_pos.xz * scale_b + TIME * speed_b).xy * 2.0 - 1.0;

	float a = texture(blotch_a, world_pos.xz * scale_a + TIME * speed_a).r;
	float b = texture(blotch_b, world_pos.xz * scale_b + TIME * speed_b).r;
	// рябь видна только вблизи: вдали она даёт шум и блики-песок
	float dist = length(VERTEX);
	float ripple_fade = 1.0 - clamp(dist / ripple_fade_distance, 0.0, 1.0);

	vec2 n = na * swell_strength + nb * ripple_strength * ripple_fade;
	NORMAL_MAP = vec3(clamp(n, vec2(-0.95), vec2(0.95)) * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.0;
	float pattern = smoothstep(edge_low, edge_high, a * 0.65 + b * 0.35);
	vec3 col = mix(dark_color.rgb, base_color.rgb, pattern);

	ALBEDO = col;
	EMISSION = col * glow;   // вода светится сама, поэтому видна везде
	ROUGHNESS = 0.13;         // полностью матовая: никаких бликов-песка
	METALLIC = 0.0;
	SPECULAR = 0.4;
}