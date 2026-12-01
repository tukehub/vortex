// World-space triplanar detail for meshes without UVs (vertex-coloured
// procedural geometry). The detail photograph is divided by its own mean
// colour, so it adds grain and relief while the vertex colour keeps the hue
// and brightness the mesh was tuned with.
//
// Include after declaring, in the including shader:
//   varying vec3 tp_pos;  varying vec3 tp_nrm;   (world position / normal)
// and set them in vertex():
//   tp_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
//   tp_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

// Planes under TP_SKIP of the blend are not fetched: with the 4th-power
// weights most pixels face one plane and pay one fetch instead of three.
// The cut-off is subtracted and the rest renormalised, so the blend stays
// continuous where a plane drops out. Samples take explicit gradients, so a
// fetch skipped by a neighbouring pixel never upsets this one's mip level.
const float TP_SKIP = 0.02;

vec3 tp_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	w = max(w - TP_SKIP, vec3(0.0));
	return w / (w.x + w.y + w.z);
}

vec4 tp_fetch(sampler2D tex, vec3 p, vec3 w, float scale) {
	vec3 q = p * scale;
	vec3 qx = dFdx(q);
	vec3 qy = dFdy(q);
	vec4 c = vec4(0.0);
	if (w.x > 0.0) c += textureGrad(tex, q.zy, qx.zy, qy.zy) * w.x;
	if (w.y > 0.0) c += textureGrad(tex, q.xz, qx.xz, qy.xz) * w.y;
	if (w.z > 0.0) c += textureGrad(tex, q.xy, qx.xy, qy.xy) * w.z;
	return c;
}

// Mean-normalised detail colour (about 1.0 on average), linear.
vec3 tp_albedo(sampler2D tex, vec3 p, vec3 w, float scale, vec3 tex_mean) {
	return tp_fetch(tex, p, w, scale).rgb / tex_mean;
}

// World normal perturbed by an OpenGL (+Y) normal map, whiteout blend per axis.
vec3 tp_normal(sampler2D tex, vec3 p, vec3 n, vec3 w, float scale, float strength) {
	vec3 q = p * scale;
	vec3 qx = dFdx(q);
	vec3 qy = dFdy(q);
	vec3 none = vec3(0.0, 0.0, 1.0);
	vec3 tx = w.x > 0.0 ? textureGrad(tex, q.zy, qx.zy, qy.zy).rgb * 2.0 - 1.0 : none;
	vec3 ty = w.y > 0.0 ? textureGrad(tex, q.xz, qx.xz, qy.xz).rgb * 2.0 - 1.0 : none;
	vec3 tz = w.z > 0.0 ? textureGrad(tex, q.xy, qx.xy, qy.xy).rgb * 2.0 - 1.0 : none;
	tx.xy *= strength; ty.xy *= strength; tz.xy *= strength;
	// Swizzle each tangent-space sample into world space for its plane.
	vec3 nx = vec3(n.x, tx.y + n.y, tx.x + n.z);
	vec3 ny = vec3(ty.x + n.x, n.y, ty.y + n.z);
	vec3 nz = vec3(tz.x + n.x, tz.y + n.y, n.z);
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

// Roughness from an ARM map's green channel.
float tp_rough(sampler2D arm, vec3 p, vec3 w, float scale) {
	return tp_fetch(arm, p, w, scale).g;
}
