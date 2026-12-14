shader_type spatial;
// Lackierung für das Material "livery" der Automodelle.
// Ohne Textur: Vertexfarben sind eine Maske (R = Primär, G = Sekundär, B = Akzent)
// und werden mit den Teamfarben aus data/teams.json eingefärbt.
// Mit Textur (Mod livery.png, 2048x2048 nach assets/templates/car_livery_template.png)
// kommt die Farbe direkt aus der Textur.

uniform vec4 primary : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 secondary : source_color = vec4(0.13, 0.13, 0.13, 1.0);
uniform vec4 accent : source_color = vec4(1.0);
uniform bool use_texture = false;
uniform sampler2D livery_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.3;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec3 m = COLOR.rgb;
	m /= max(m.r + m.g + m.b, 0.001);
	vec3 c = primary.rgb * m.r + secondary.rgb * m.g + accent.rgb * m.b;
	if (use_texture) {
		c = texture(livery_texture, UV).rgb;
	}
	ALBEDO = c;
	METALLIC = metallic_value;
	ROUGHNESS = roughness_value;
}
