// Lifts HDR shadows for a room that isn't dark. Light reflecting off the
// screen sets an effective black level; BT.2390 lifts shadows above such a
// black, and the room supplies the black itself, so the panel shows only the
// difference. Black stays black. For BT.2020 PQ sources, whose shadows reach
// the screen unchanged.

//!PARAM black
//!DESC Effective black level in nits, where 100 is SDR white
//!TYPE float
//!MINIMUM 0.0
//!MAXIMUM 1.0
0.1

//!HOOK MAIN
//!BIND HOOKED
//!DESC Shadow lift

// The lift tapers off to nothing at 100 nits. Luminance is at least 0.678
// green, so green above 147 nits already rules a pixel out.
const float top = 100.0, top_pq = 0.508078, green_pq = 0.547568;

const float m1 = 0.1593017578125, m2 = 78.84375;
const float c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;

vec3 pq_to_nits(vec3 e) {
    vec3 p = pow(max(e, 0.0), vec3(1.0 / m2));
    return 10000.0 * pow(max(p - c1, 0.0) / (c2 - c3 * p), vec3(1.0 / m1));
}

vec3 nits_to_pq(vec3 l) {
    vec3 y = pow(max(l, 0.0) / 10000.0, vec3(m1));
    return pow((c1 + c2 * y) / (1.0 + c3 * y), vec3(m2));
}

float pq_to_nits(float e) { return pq_to_nits(vec3(e)).x; }
float nits_to_pq(float l) { return nits_to_pq(vec3(l)).x; }

vec4 hook() {
    vec4 color = HOOKED_texOff(0);
    if (black <= 0.0 || color.g >= green_pq)
        return color;
    vec3 rgb = pq_to_nits(color.rgb);
    float y = dot(rgb, vec3(0.2627, 0.6780, 0.0593));
    if (y <= 0.0 || y >= top)
        return color;

    float e = nits_to_pq(y);
    float fade = 1.0 - e / top_pq;
    fade *= fade;
    fade *= fade;
    float lifted = pq_to_nits(e + nits_to_pq(black) * fade) - black * fade;
    color.rgb = nits_to_pq(rgb * (lifted / y));
    return color;
}
